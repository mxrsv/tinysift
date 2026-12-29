import Foundation

/// An Electron app replaced by TinySift (spec 2026-12-13-widget-board, D355; `ElectronFeed.download`, `ElectronAppUpdate`): which file is
/// taken, and that the installed app stays as it is until a checked one is ready. The bundles are made in a temporary folder; the network,
/// the unpacking and the signature check are fakes.
@MainActor enum ElectronAppUpdateTests {
    static func run() async throws {
        try theZipForThisMacIsTaken()
        try aFileThatCannotBeHeldToItsHashIsNotTaken()
        try await theSourceSaysWhoInstalls()
        try await aCheckedAppTakesTheOldOnesPlace()
        try await anythingOffLeavesTheAppAlone()
        try await stopLeavesTheAppAlone()
        try await anAppOpenedMeanwhileKeepsItsOldFiles()
        print("PASS: 7 Electron update checks (the zip for this Mac, only with its hash, who installs, a checked app moved in, every refusal, failed move and Stop leaving the app or saying where it is, an app opened meanwhile)")
    }

    // MARK: The file

    nonisolated private static let hash = Data(repeating: 7, count: 64), other = Data(repeating: 8, count: 64)
    private static let folder = URL(string: "https://github.com/a/b/releases/latest/download/")!

    private static func list(_ files: (String, Data)...) -> String {
        "version: 1.1.0\nfiles:\n" + files.map { "  - url: \($0.0)\n    sha512: \($0.1.base64EncodedString())\n    size: 42\n" }.joined()
            + "path: old.zip\nsha512: x\nreleaseDate: '2026-12-01T00:00:00.000Z'\n"
    }

    private static func theZipForThisMacIsTaken() throws {
        let both = list(("App-1.1.0-arm64.dmg", other), ("App-1.1.0-mac.zip", other), ("App-1.1.0-arm64-mac.zip", hash))
        let arm = ElectronFeed.download(in: both, beside: folder, appleSilicon: true)
        try check(arm == ElectronDownload(url: folder.appendingPathComponent("App-1.1.0-arm64-mac.zip"), sha512: hash, size: 42), "Apple silicon's own: \(String(describing: arm))")
        try check(ElectronFeed.download(in: both, beside: folder, appleSilicon: false)?.url.lastPathComponent == "App-1.1.0-mac.zip", "Intel's")
        try check(ElectronFeed.download(in: list(("App.zip", hash)), beside: folder, appleSilicon: true)?.sha512 == hash, "one zip for both")
        try check(ElectronFeed.download(in: list(("App-arm64.dmg", hash), ("App.zip", hash)), beside: folder, appleSilicon: true) == nil, "as the app's updater, no Intel zip where there is an arm64 file")
        let flat = "version: 1.1.0\npath: App.zip\nsha512: \(hash.base64EncodedString())\n"
        try check(ElectronFeed.download(in: flat, beside: folder, appleSilicon: true) == ElectronDownload(url: folder.appendingPathComponent("App.zip"), sha512: hash), "an older file's form")
        let level = "version: 1.1.0\nfiles:\n- url: App.zip\n  sha512: \(hash.base64EncodedString())\nvendor:\n  url: evil.zip\n"
        try check(ElectronFeed.files(level) == [["url": "App.zip", "sha512": hash.base64EncodedString()]], "a list with no indent, and nothing of the next key")
        try check(ElectronFeed.download(in: list(("'My App.zip'", hash)), beside: folder, appleSilicon: true)?.url.lastPathComponent == "My-App.zip", "GitHub's name for a file with a space")
        let own = URL(string: "https://a.example/up/")!
        try check(ElectronFeed.download(in: list(("My App.zip", hash)), beside: own, appleSilicon: true)?.url.absoluteString == "https://a.example/up/My%20App.zip", "a folder keeps the space")
        try check(ElectronFeed.download(in: list(("https://cdn.example/App.zip", hash)), beside: own, appleSilicon: true)?.url.host == "cdn.example", "a whole address")
    }

    private static func aFileThatCannotBeHeldToItsHashIsNotTaken() throws {
        let good = hash.base64EncodedString()
        for (what, url, sum) in [("no hash", "App.zip", ""), ("a short hash", "App.zip", "AAAA"), ("not base64", "App.zip", "?"), ("a disk image", "App.dmg", good),
                                 ("another host", "https://a.example/App.zip", good), ("a step up", "../App.zip", good), ("a path", "x/App.zip", good), ("plain http", "http://a.example/App.zip", good),
                                 ("a login", "https://me:secret@a.example/App.zip", good), ("a question", "App?x=.zip", good)] {
            let text = "version: 1.1.0\nfiles:\n  - url: \(url)\n    sha512: \(sum)\n"
            try check(ElectronFeed.download(in: text, beside: folder, appleSilicon: true) == nil, "\(what) is not taken")
        }
    }

    private struct Source: ReleaseFetching {
        let text: String
        func fetch(_ url: URL) async throws -> Data {
            guard url.host == "github.com" else { throw URLError(.notConnectedToInternet) }
            return Data(text.utf8)
        }
    }

    private static func theSourceSaysWhoInstalls() async throws {
        func way(_ text: String, replaceable: Bool) async -> AppRelease? {
            let app = AppBundleFacts(path: "/Applications/A.app", name: "A", identifier: "a", version: "1.0.0", build: "1",
                                     electron: ElectronFeed("provider: github\nowner: a\nrepo: b"), replaceable: replaceable)
            return await AppReleaseCheck.run([app], with: Source(text: text), country: "US", system: "15.1").releases.first
        }
        let file = list(("App.zip", hash))
        let here = await way(file, replaceable: true), locked = await way(file, replaceable: false), bare = await way("version: 1.1.0", replaceable: true)
        try check(here?.way == .here && here?.download?.url == folder.appendingPathComponent("App.zip"), "TinySift, with the file beside the list: \(String(describing: here))")
        try check(locked?.way == .itself, "the app, when replacing it takes a password")
        try check(bare?.way == .itself, "the app, when no file is named")
    }

    // MARK: The moves

    @MainActor private final class World {
        let root: URL, app: URL
        var open: [Bool] = []
        var stages: [CaskStage] = []
        var shown: [String] = []
        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-electron-update-\(UUID().uuidString)")
            app = root.appendingPathComponent("Applications/A.app")
            try Self.bundle(app, "1.0.0")
        }
        /// What each look says in turn; closed after that.
        func isOpen() -> Bool { open.isEmpty ? false : open.removeFirst() }
        var version: String? { AppBundleFacts.read(path: app.path, name: "A")?.version }
        /// What is left of the update's own folders.
        var left: [String] { (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("work").path)) ?? [] }
        nonisolated static func bundle(_ app: URL, _ version: String, identifier: String = "com.example.a") throws {
            let contents = app.appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            // One build number for every version, as some apps have.
            let info = ["CFBundleIdentifier": identifier, "CFBundleShortVersionString": version, "CFBundleVersion": "1"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        }
    }

    private static func services(_ world: World) -> ElectronAppUpdate.Services {
        let work = world.root.appendingPathComponent("work")
        return ElectronAppUpdate.Services(isOpen: { _ in world.isOpen() }, facts: { AppBundleFacts.read(path: $0, name: $1) }, folder: { _ in
            let folder = work.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        }, space: { _ in 1_000 }, download: { _, file in try Data("zip".utf8).write(to: file) }, sha512: { _ in hash },
        unpack: { _, folder in try World.bundle(folder.appendingPathComponent("Other Name.app"), "1.1.0") }, isSigned: { _ in true }, refusal: { _, _ in nil }, show: { world.shown.append($0.path) }, settle: { _ in })
    }

    private static func update(_ world: World, _ services: ElectronAppUpdate.Services, size: Int64? = 42) -> ElectronAppUpdate {
        let release = AppRelease(path: world.app.path, name: "A", from: "1.0.0", to: "1.1.0", build: "1",
                                 download: ElectronDownload(url: folder.appendingPathComponent("App.zip"), sha512: hash, size: size), way: .here)
        return ElectronAppUpdate(release: release, services: services) { world.stages.append($0) }
    }

    private static func aCheckedAppTakesTheOldOnesPlace() async throws {
        let world = try World()
        defer { try? FileManager.default.removeItem(at: world.root) }
        let outcome = await update(world, services(world)).run()
        try check(outcome == .replaced && world.version == "1.1.0", "the new version, under the name the app is installed by: \(outcome)")
        try check(world.stages == [.downloading, .installing] && world.left.isEmpty, "nothing of the update is left: \(world.left)")
    }

    private static func anythingOffLeavesTheAppAlone() async throws {
        typealias Change = (inout ElectronAppUpdate.Services, World) -> Void
        let gone: Change = { services, _ in services.download = { _, _ in throw ElectronAppUpdate.Gone() } }
        let unpacked: (@escaping @Sendable (URL) throws -> Void) -> Change = { make in { services, _ in services.unpack = { _, folder in try make(folder) } } }
        let cases: [(String, AppReplaceOutcome, Change)] = [
            ("the file is gone", .failed(AppReleasesCopy.anotherVersion), gone),
            ("another file", .failed(AppReleasesCopy.notTheFile), { services, _ in services.sha512 = { _ in other } }),
            ("no room", .failed(AppReleasesCopy.noRoom), { services, _ in services.space = { _ in 100 } }),
            ("another developer", .failed(AppReleasesCopy.otherSigner), { services, _ in services.refusal = { _, _ in AppReleasesCopy.otherSigner } }),
            ("another app", .failed(AppReleasesCopy.notTheApp), unpacked { try World.bundle($0.appendingPathComponent("A.app"), "1.1.0", identifier: "com.example.b") }),
            ("another version", .failed(AppReleasesCopy.notTheApp), unpacked { try World.bundle($0.appendingPathComponent("A.app"), "1.0.9") }),
            ("two apps", .failed(AppReleasesCopy.notTheApp), unpacked {
                try World.bundle($0.appendingPathComponent("A.app"), "1.1.0")
                try World.bundle($0.appendingPathComponent("B.app"), "1.1.0")
            }),
            ("a link to an app", .failed(AppReleasesCopy.notTheApp), unpacked {
                try World.bundle($0.appendingPathComponent("x/A.app"), "1.1.0")
                try FileManager.default.createSymbolicLink(at: $0.appendingPathComponent("A.app"), withDestinationURL: $0.appendingPathComponent("x/A.app"))
            }),
            ("open", .open, { _, world in world.open = [true] }),
            ("opened during the download", .open, { _, world in world.open = [false, true] }),
            ("no one's signature", .failed(AppReleasesCopy.unsigned), { services, _ in services.isSigned = { _ in false } }),
            ("a zip that does not unpack", .failed(AppReleasesCopy.notUnpacked), unpacked { _ in throw POSIXError(.ENOSPC) }),
            ("macOS refuses to move the app", .failed(AppReleasesCopy.notAllowed("A")), { services, _ in services.move = { _, _ in throw POSIXError(.EPERM) } }),
            ("the new app cannot go in", .failed(AppReleasesCopy.notAllowed("A")), { services, _ in
                services.move = { from, to in
                    if from.path.contains("/unpacked/") { throw POSIXError(.EPERM) }
                    try ElectronAppUpdate.rename(from, to)
                }
            }),
        ]
        for (what, expected, change) in cases {
            let world = try World()
            defer { try? FileManager.default.removeItem(at: world.root) }
            var services = services(world)
            change(&services, world)
            let outcome = await update(world, services).run()
            try check(outcome == expected && world.version == "1.0.0" && world.left.isEmpty, "\(what): \(outcome), \(world.version ?? "nil"), \(world.left)")
        }
        // The app updated itself while the download ran.
        let world = try World(), app = world.app
        defer { try? FileManager.default.removeItem(at: world.root) }
        var services = services(world)
        services.refusal = { _, _ in try? World.bundle(app, "1.2.0"); return nil }
        let outcome = await update(world, services).run()
        try check(outcome == .failed(AppReleasesCopy.changed) && world.version == "1.2.0", "a newer app is not put back: \(outcome)")
        // Another app took the place between the two moves: nothing is written over, and the old bundle is kept.
        try World.bundle(app, "1.0.0")
        var taken = Self.services(world)
        taken.move = { from, to in
            try ElectronAppUpdate.rename(from, to)
            if from.path == app.path { try World.bundle(app, "7.0.0") }
        }
        let kept = await update(world, taken).run()
        guard case .failed(let why) = kept, let old = why.components(separatedBy: " is at ").last else { throw CheckFailure(message: "\(kept)") }
        try check(world.version == "7.0.0" && AppBundleFacts.read(path: old, name: "A")?.version == "1.0.0" && world.shown == [old], "the old app is where the result says, and Finder shows it: \(why)")
        try FileManager.default.removeItem(at: app)
        var unsaid = Self.services(world)
        unsaid.space = { _ in 0 }
        try World.bundle(app, "1.0.0")
        let went = await update(world, unsaid).run()
        try check(went == .replaced, "a disk that does not say its free space is tried: \(went)")
    }

    private static func stopLeavesTheAppAlone() async throws {
        let world = try World()
        defer { try? FileManager.default.removeItem(at: world.root) }
        var services = services(world)
        services.download = { _, _ in try await Task.sleep(for: .seconds(60)) }
        let update = update(world, services), run = Task { await update.run() }
        for _ in 0..<400 where world.stages.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        run.cancel()
        let outcome = await run.value
        try check(outcome == .stopped && world.version == "1.0.0" && world.left.isEmpty, "Stop during the download: \(outcome)")
    }

    private static func anAppOpenedMeanwhileKeepsItsOldFiles() async throws {
        let world = try World()
        defer { try? FileManager.default.removeItem(at: world.root) }
        world.open = [false, false, true]
        let outcome = await update(world, services(world)).run()
        try check(outcome == .replaced && world.version == "1.1.0" && world.left.count == 1, "the old bundle stays until macOS clears its folder")
    }
}
