import Foundation
import TinyEngine

/// Updates from any source (spec 2026-12-13-widget-board, D322; `AppReleases`, `AppReleasesState`): what counts as newer, what a Sparkle
/// feed, the App Store's lookup and Homebrew's list say, which source an app is looked for in, and the Applications sheet's review and run
/// over them. Files, network and updates are fakes: nothing is fetched or replaced.
@MainActor enum AppReleasesTests {
    static func run() async throws {
        try onlyPlainNumbersCompare()
        try aFeedGivesItsNewestReleaseForThisMac()
        try onlyAnHTTPSFeedIsRead()
        try theBundleSaysWhereItsUpdatesComeFrom()
        try theAppStoreAnswersForMacAppsAlone()
        try anAppIsKnownByNameAndIdentifier()
        try await eachAppIsLookedForInOnePlace()
        try electronVersionsAreOrdered()
        try onlyAPublicElectronSourceIsRead()
        try await anElectronAppIsReadAsItsOwnUpdaterReadsIt()
        try await anElectronAppFallsBackToHomebrewsList()
        try await theReviewTicksWhatCanBeReplacedNow()
        try await aRunReplacesOneAppAfterAnotherAndSaysHowItEnded()
        try await stopLeavesTheRest()
        try await homebrewGoesFirstAndARefusalKeepsTheReview()
        try await stopDuringHomebrewStartsNothingElse()
        try await aLateAnswerKeepsWhatIsTrueNow()
        try await aMacWithoutHomebrewStillUpdates()
        print("PASS: 18 app release checks (versions compared as numbers alone, a feed's newest release for this Mac with betas and installers left out, https feeds only, a bundle's own facts, the App Store's Mac apps, an app matched by name and identifier, one source for each app, an Electron app's versions, source, channel and fallback, the review's ticks, a run app by app with its result, Stop, Homebrew first with a refusal keeping the review, Stop during Homebrew's part said in the result, a late answer, no Homebrew)")
    }

    // MARK: Sources

    private static func onlyPlainNumbersCompare() throws {
        for (new, old) in [("1.10", "1.9"), ("2", "1.99.9"), ("1.0.1", "1.0"), ("151.0.2", "151.0.1")] {
            try check(AppVersion.isNewer(new, than: old) && !AppVersion.isNewer(old, than: new), "\(new) is newer than \(old)")
        }
        for (a, b) in [("1.0", "1"), ("2.0b1", "1.0"), ("latest", "1"), ("", "1"), ("1..2", "1"), ("-1", "0"), ("99999999999999999999", "1")] {
            try check(!AppVersion.isNewer(a, than: b), "\(a) is not called newer than \(b)")
        }
        try check(AppVersion.runs(minimum: nil, on: "15.1") && AppVersion.runs(minimum: "15.1", on: "15.1.0") && !AppVersion.runs(minimum: "16", on: "15.9"),
                  "the least macOS an update needs")
        try check(!AppVersion.runs(minimum: "Sonoma", on: "15.1"), "an unreadable minimum is not met")
    }

    private static func item(_ inner: String, _ enclosure: String = "") -> String {
        "<item>\(inner)<enclosure url=\"https://a.example/x.zip\" \(enclosure)/></item>"
    }

    private static func feed(_ items: String...) -> Data {
        Data("""
        <?xml version="1.0"?><rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><title>App</title>
        \(items.joined())</channel></rss>
        """.utf8)
    }

    private static func aFeedGivesItsNewestReleaseForThisMac() throws {
        let old = item("<sparkle:version>90</sparkle:version><sparkle:shortVersionString>1.9</sparkle:shortVersionString>")
        let new = item("", "sparkle:version=\"100\" sparkle:shortVersionString=\"2.0\"")
        func newest(_ items: String...) -> String? { AppcastReader.newest(in: feed(items.joined()), system: "15.1", installed: "80")?.item.version }
        try check(newest(old, new) == "2.0" && newest(new, old) == "2.0", "elements and attributes, in either order")
        let left: [(String, String)] = [
            ("a beta channel", item("<sparkle:version>200</sparkle:version><sparkle:channel>beta</sparkle:channel>")),
            ("a newer macOS", item("<sparkle:version>200</sparkle:version><sparkle:minimumSystemVersion>16.0</sparkle:minimumSystemVersion>")),
            ("an older macOS", item("<sparkle:version>200</sparkle:version><sparkle:maximumSystemVersion>14.9</sparkle:maximumSystemVersion>")),
            ("a page to read", item("<sparkle:version>200</sparkle:version><sparkle:informationalUpdate/>")),
            ("an installer package", item("<sparkle:version>200</sparkle:version>", "sparkle:installationType=\"package\"")),
            ("another system", item("<sparkle:version>200</sparkle:version>", "sparkle:os=\"windows\"")),
            ("no version", item("<title>200</title>")),
            ("a package by its name", "<item><sparkle:version>200</sparkle:version><enclosure url=\"https://a.example/x.PKG\"/></item>"),
            ("nothing to download", "<item><sparkle:version>200</sparkle:version><link>https://a.example</link></item>"),
            ("an older build it cannot update", item("<sparkle:version>200</sparkle:version><sparkle:minimumUpdateVersion>85</sparkle:minimumUpdateVersion>")),
        ]
        for (what, item) in left { try check(newest(old, item) == "1.9", "\(what) is left out") }
        try check(AppcastReader.newest(in: Data("<html>".utf8), system: "15.1", installed: "1") == nil, "a page that is no feed says nothing")
        let delta = "<item><sparkle:version>95</sparkle:version><enclosure url=\"https://a.example/x.zip\"/><sparkle:deltas>"
            + "<enclosure url=\"https://a.example/x.delta\" sparkle:version=\"300\" sparkle:deltaFrom=\"80\"/></sparkle:deltas></item>"
        try check(AppcastReader.newest(in: feed(delta), system: "15.1", installed: "80")?.item.build == "95", "a delta says nothing of the version")
        let major = item("<sparkle:version>200</sparkle:version><sparkle:shortVersionString>3.0</sparkle:shortVersionString>"
            + "<sparkle:minimumAutoupdateVersion>150</sparkle:minimumAutoupdateVersion>")
        let step = AppcastReader.newest(in: feed(old, major), system: "15.1", installed: "80")
        try check(step?.item.version == "1.9" && step?.asks == false, "the step that needs no question comes first")
        let paid = AppcastReader.newest(in: feed(old, major), system: "15.1", installed: "90")
        try check(paid?.item.version == "3.0" && paid?.asks == true, "then the new major version, which the app must ask about")

        let app = AppBundleFacts(path: "/Applications/A.app", name: "A", identifier: "a", version: "1.9", build: "90", replaceable: false)
        let release = AppReleaseCheck.release(of: app, in: feed(old, new), system: "15.1")
        try check(release?.way == .itself && release?.to == "2.0", "an app TinySift may not replace updates itself")
        let owned = AppBundleFacts(path: "/Applications/A.app", name: "A", identifier: "a", version: "1.9", build: "90",
                                   feed: URL(string: "https://a.example/a.xml"))
        let here = AppReleaseCheck.release(of: owned, in: feed(old, new), system: "15.1")
        try check(here?.way == .here && here?.offered == "100" && here?.feed == owned.feed, "Sparkle is held to this version from this feed")
        try check(AppReleaseCheck.release(of: owned, in: feed(old, major), system: "15.1")?.way == .itself, "a new major version is the app's to ask about")
        let current = AppBundleFacts(path: "/Applications/A.app", name: "A", identifier: "a", version: "2.0", build: "100")
        try check(AppReleaseCheck.release(of: current, in: feed(old, new), system: "15.1") == nil, "the newest is installed")
    }

    private static func onlyAnHTTPSFeedIsRead() throws {
        try check(AppBundleFacts.feed(" https://a.example/appcast.xml\n")?.host == "a.example", "spaces are dropped")
        for text in [nil, "", "http://a.example/appcast.xml", "file:///etc/passwd", "https://me:secret@a.example/a.xml", "https://"] as [String?] {
            try check(AppBundleFacts.feed(text) == nil, "\(text ?? "nil") is not read")
        }
    }

    private static func theBundleSaysWhereItsUpdatesComeFrom() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-releases-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let contents = folder.appendingPathComponent("A.app/Contents"), path = folder.appendingPathComponent("A.app").path
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("_MASReceipt"), withIntermediateDirectories: true)
        func write(_ version: String) throws {
            let info = ["CFBundleIdentifier": "com.example.a", "CFBundleShortVersionString": version, "CFBundleVersion": "7", "SUFeedURL": "https://a.example/a.xml"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .binary, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
        }
        try write("1.0")
        let facts = AppBundleFacts.read(path: path, name: "A")
        try check(facts?.identifier == "com.example.a" && facts?.version == "1.0" && facts?.build == "7" && facts?.feed != nil && facts?.replaceable == true,
                  "what Info.plist says")
        try check(facts?.fromAppStore == false, "a folder with no receipt in it is not the App Store's")
        try Data("x".utf8).write(to: contents.appendingPathComponent("_MASReceipt/receipt"))
        try write("1.1")
        let again = AppBundleFacts.read(path: path, name: "A")
        try check(again?.fromAppStore == true && again?.version == "1.1", "read from the file again, not kept from before the update")
        try check(AppBundleFacts.read(path: folder.path, name: "none") == nil, "no Info.plist, no facts")
        let link = folder.appendingPathComponent("B.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: URL(fileURLWithPath: path))
        let linked = AppBundleFacts.read(path: link.path, name: "B")
        try check(linked?.identifier == "com.example.a" && linked?.replaceable == false, "a link to an app is not replaced")
        try check(AppBundleFacts.mayGive(owner: getuid(), group: getgid()) && !AppBundleFacts.mayGive(owner: getuid() + 1, group: getgid())
            && !AppBundleFacts.mayGive(owner: getuid(), group: 54_321) && !AppBundleFacts.mayGive(owner: nil, group: nil), "another owner or group needs a password")
    }

    private static func theAppStoreAnswersForMacAppsAlone() throws {
        let answer = Data("""
        {"results":[
         {"kind":"mac-software","bundleId":"com.example.mac","version":"3.0","minimumOsVersion":"14.0","trackViewUrl":"https://apps.apple.com/us/app/x/id1?mt=12&uo=4"},
         {"kind":"software","bundleId":"com.example.pad","version":"9.0","trackViewUrl":"https://apps.apple.com/us/app/y/id2"},
         {"kind":"mac-software","bundleId":"com.example.odd","version":"9.0","trackViewUrl":"https://evil.example/id3"}]}
        """.utf8)
        let entries = AppStoreLookup.entries(in: answer)
        try check(entries.count == 1 && entries["com.example.mac"]?.page.absoluteString == "macappstore://apps.apple.com/us/app/x/id1",
                  "the Mac app's page, in the App Store app: \(entries)")
        let url = AppStoreLookup.url(["a.b", "c.d"], country: "VN")?.absoluteString ?? ""
        try check(url.contains("bundleId=a.b,c.d") && url.contains("country=VN") && url.contains("entity=desktopSoftware"), url)
    }

    private static let list = Data("""
    [{"token":"claude","version":"2.1,99","auto_updates":true,"depends_on":{"macos":{">=":["13"]}},
      "artifacts":[{"app":["Claude.app"]},{"zap":[{"trash":["~/Library/Caches/com.example.claude"]}]}]},
     {"token":"old","version":"5.0","auto_updates":null,"artifacts":[{"app":["Old.app"]},{"uninstall":[{"quit":"com.example.old"}]}]},
     {"token":"renamed","version":"4.0","auto_updates":true,"artifacts":[{"app":["Source.app",{"target":"Shown.app"}]},{"uninstall":[{"quit":"com.example.shown"}]}]},
     {"token":"split","version":"2.18","auto_updates":true,"artifacts":[{"app":["Split.app"]},{"uninstall":[{"quit":"com.example.split"}]}],
      "variations":{"arm64_sequoia":{"version":"1.104"},"sequoia":{"version":"1.104"}}},
     {"token":"rolling","version":"latest","auto_updates":true,"artifacts":[{"app":["Rolling.app"]},{"uninstall":[{"quit":"com.example.rolling"}]}]}]
    """.utf8)

    private static func plain(_ name: String, _ identifier: String, version: String = "1.0") -> AppBundleFacts {
        AppBundleFacts(path: "/Applications/\(name).app", name: name, identifier: identifier, version: version, build: version)
    }

    private static func anAppIsKnownByNameAndIdentifier() throws {
        let known = try SelfUpdatingApps(data: list, system: "15.1")
        try check(known.entry(for: plain("Claude", "com.example.claude"))?.version == "2.1", "the version before the comma")
        try check(known.entry(for: plain("Claude", "com.example.claude2")) == nil && known.entry(for: plain("Claude", "com.example.claud")) == nil
            && known.entry(for: plain("Claude", "example.claude")) == nil, "another developer's app of the same name is not it")
        try check(known.entry(for: plain("Old", "com.example.old")) == nil, "an app that does not update itself is not offered")
        try check(known.entry(for: plain("Shown", "com.example.shown"))?.version == "4.0", "by the name it is installed under")
        let split = plain("Split", "com.example.split"), newest = try SelfUpdatingApps(data: list, system: "26.1")
        try check(known.entry(for: split)?.version == "1.104" && newest.entry(for: split)?.version == "2.18", "each macOS has its own version")
        func app(_ version: String, _ build: String) -> AppBundleFacts {
            AppBundleFacts(path: "/Applications/A.app", name: "A", identifier: "a", version: version, build: build)
        }
        try check(!AppVersion.isNewer(listed: "2026.2.3.7", than: app("2026.2", "AI-262.1")) && !AppVersion.isNewer(listed: "142.0.6098.63", than: app("142.0", "142.0.6098.63")),
                  "more parts of the same version are no news")
        try check(AppVersion.isNewer(listed: "142.0.6098.63", than: app("142.0", "142.0.6000.1")) && AppVersion.isNewer(listed: "2026.3.1", than: app("2026.2", "x")),
                  "an older build or version is")
    }

    // MARK: One check

    /// Answers by host and counts what was asked.
    private actor Web: ReleaseFetching {
        var answers: [String: Data]
        private var holding = false
        private(set) var asked: [String] = []
        init(_ answers: [String: Data]) { self.answers = answers }
        func hold(_ on: Bool) { holding = on }
        func drop(_ host: String) { answers[host] = nil }
        func fetch(_ url: URL) async throws -> Data {
            asked.append(url.host ?? "")
            while holding { try await Task.sleep(for: .milliseconds(5)) }
            guard let data = answers[url.absoluteString] ?? answers[url.host ?? ""] else { throw URLError(.notConnectedToInternet) }
            return data
        }
    }

    private static let shop = Data("""
    {"results":[{"kind":"mac-software","bundleId":"com.apple.dt.Xcode","version":"27.2","trackViewUrl":"https://apps.apple.com/us/app/xcode/id497799835"}]}
    """.utf8)

    private static func newer(_ build: String, _ version: String) -> Data {
        feed(item("<sparkle:version>\(build)</sparkle:version><sparkle:shortVersionString>\(version)</sparkle:shortVersionString>"))
    }

    private static func eachAppIsLookedForInOnePlace() async throws {
        let xcode = AppBundleFacts(path: "/Applications/Xcode.app", name: "Xcode", identifier: "com.apple.dt.Xcode", version: "27.1", build: "1",
                                   feed: URL(string: "https://never.example/x"), fromAppStore: true)
        let fed = AppBundleFacts(path: "/Applications/Fed.app", name: "Fed", identifier: "com.example.fed", version: "1.0", build: "10",
                                 feed: URL(string: "https://fed.example/a.xml"))
        let apps = [xcode, fed, plain("Claude", "com.example.claude"), plain("Rolling", "com.example.rolling"), plain("Unknown", "com.example.unknown")]
        let web = Web(["itunes.apple.com": shop, "fed.example": newer("11", "1.1"), "formulae.brew.sh": list])
        let answer = await AppReleaseCheck.run(apps, with: web, country: "US", system: "15.1")
        try check(answer.releases.map(\.name) == ["Claude", "Fed", "Xcode"] && !answer.offline, "three newer versions, by name: \(answer)")
        try check(answer.releases.map(\.to) == ["2.1", "1.1", "27.2"], "their versions")
        try check(answer.releases[0].way == .itself && answer.releases[1].way == .here && answer.releases[2].way != .here, "who installs each")
        let asked = await web.asked
        try check(asked.sorted() == ["fed.example", "formulae.brew.sh", "itunes.apple.com"], "each source once, and no feed for a store app: \(asked)")
        let alone = await AppReleaseCheck.run([fed], with: Web(["fed.example": newer("10", "1.0")]), country: "US", system: "15.1")
        try check(alone == AppReleaseCheck.Answer(), "nothing newer is not a failure")
        let dead = await AppReleaseCheck.run(apps, with: Web([:]), country: "US", system: "15.1")
        try check(dead.offline && dead.incomplete && dead.releases.isEmpty && dead.unanswered.count == 5, "nobody answered")
        let part = await AppReleaseCheck.run(apps, with: Web(["fed.example": newer("11", "1.1"), "formulae.brew.sh": list]), country: "US", system: "15.1")
        try check(!part.offline && part.incomplete && part.unanswered == [xcode.path], "one source missing is not everything up to date")
        let other = AppBundleFacts(path: "/Applications/B.app", name: "B", identifier: "b", version: "1", build: "1", feed: URL(string: "https://dead.example/b.xml"))
        let dying = await AppReleaseCheck.run([fed, other], with: Web(["fed.example": newer("11", "1.1")]), country: "US", system: "15.1")
        try check(!dying.incomplete && dying.unanswered == [other.path], "one dead feed does not fail every check")
        let claude = plain("Claude", "com.example.claude")
        let silent = await AppReleaseCheck.run([fed, other, claude], with: Web(["formulae.brew.sh": list]), country: "US", system: "15.1")
        try check(silent.incomplete && !silent.offline, "no feed answered")
        let only = await AppReleaseCheck.run([other, claude], with: Web(["formulae.brew.sh": list]), country: "US", system: "15.1")
        try check(!only.incomplete && only.unanswered == [other.path], "nor when it is the only feed")
        let none = await AppReleaseCheck.run([], with: Web([:]), country: "US", system: "15.1")
        try check(!none.offline, "nothing to ask is not offline")
    }

    // MARK: Electron apps

    private static func electronVersionsAreOrdered() throws {
        let ordered = ["1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta", "1.0.0-beta.2", "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0", "1.0.1-nightly.9", "1.0.1", "1.10.0"]
        let versions = ordered.compactMap(SemanticVersion.init)
        try check(versions.count == ordered.count && zip(versions, versions.dropFirst()).allSatisfy { $0 < $1 }, "semver's order")
        try check(SemanticVersion("v1.2.3+7")?.numbers == [1, 2, 3] && SemanticVersion("v1.2.3+7")?.channel == nil, "a tag with a build number")
        for text in ["1.2", "1.2.3.4", "latest", "", "1.2.x", "1..3", "1.2.3-", "1.2.3-a..b", "1.2.-3", "1.02.3", "1.2.3-a.01", "9.0.0+ Call 555 now", "9.0.0+é",
                     "9.0.0-" + String(repeating: "a", count: 80)] {
            try check(SemanticVersion(text) == nil, "\(text) is no version")
        }
    }

    private static func onlyAPublicElectronSourceIsRead() throws {
        let hub = ElectronFeed("owner: some-one\nrepo: 'app.x' # ours\nprovider: github\nupdaterCacheDirName: app-updater\npublisherName:\n  - provider: s3\n")
        try check(hub?.place == .github(owner: "some-one", repo: "app.x") && hub?.channel == "latest", "a repository: \(String(describing: hub))")
        let folder = ElectronFeed("provider: generic\r\nurl: \"https://a.example/up\"\r\nchannel: beta\r\n")
        try check(folder?.place == .folder(URL(string: "https://a.example/up/")!) && folder?.channel == "beta", "a folder: \(String(describing: folder))")
        for (what, text) in [("a private repository", "provider: github\nowner: a\nrepo: b\nprivate: true"), ("a login", "provider: github\nowner: a\nrepo: b\ntoken: x"),
                             ("another host", "provider: github\nowner: a\nrepo: b\nhost: git.example"), ("a step up", "provider: github\nowner: ..\nrepo: b"),
                             ("a path in a name", "provider: github\nowner: a\nrepo: b/c"), ("a plain http folder", "provider: generic\nurl: http://a.example/"),
                             ("an address with a question", "provider: generic\nurl: https://a.example/?k=1"),
                             ("a path in a channel", "provider: generic\nurl: https://a.example/\nchannel: ../x"), ("another server", "provider: s3\nbucket: b"),
                             ("no provider", "owner: a\nrepo: b"), ("nothing", "")] {
            try check(ElectronFeed(text) == nil, "\(what) is not read")
        }
    }

    private static let releases = "https://github.com/a/b/releases"

    private static func atom(_ tags: String...) -> Data {
        let entries = tags.map { "<entry><link rel=\"alternate\" href=\"\(releases)/tag/\($0)\"/><content>&lt;a href=\"\(releases)/tag/v9.9.9\"&gt;</content></entry>" }
        return Data("<?xml version=\"1.0\"?><feed xmlns=\"http://www.w3.org/2005/Atom\"><link href=\"\(releases)/tag/v8.8.8\"/>\(entries.joined())</feed>".utf8)
    }

    private static func anElectronAppIsReadAsItsOwnUpdaterReadsIt() async throws {
        let hub = ElectronFeed("provider: github\nowner: a\nrepo: b")!, folder = ElectronFeed("provider: generic\nurl: https://a.example/up")!
        /// nil: not heard.
        func expect(_ expected: String?, _ feed: ElectronFeed, _ installed: String, _ answers: [String: String], list: Data? = nil, _ why: String) async throws {
            var data = answers.mapValues { Data($0.utf8) }
            data["\(releases).atom"] = list
            let found: String?
            do {
                found = switch try await feed.answer(for: SemanticVersion(installed)!, Web(data), darwin: "24.1.0") {
                case .newer(let version, _): version
                case .newest: "newest"
                case .useless: "useless"
                }
            } catch { found = nil }
            try check(found == expected, "\(why): \(found ?? "nil")")
        }
        let latest = "\(releases)/latest/download/latest-mac.yml", file = "version: 1.4.324\nfiles:\n  - url: a.zip\n    version: 9.0.0\nreleaseDate: '2026-12-01T00:00:00.000Z'\n"
        try await expect("1.4.324", hub, "1.4.284", [latest: file], "the newest release")
        try await expect("newest", hub, "1.4.324", [latest: file], "installed already")
        try await expect("1.1.0", folder, "1.0.0", ["https://a.example/up/latest-mac.yml": "version: '1.1.0'"], "from a folder")
        try await expect("newest", hub, "1.0.0", [latest: file + "stagingPercentage: 20"], "one still rolling out is the app's to offer")
        try await expect("1.4.324", hub, "1.0.0", [latest: file + "stagingPercentage: 100"], "one that has rolled out")
        try await expect("newest", hub, "1.0.0", [latest: file + "minimumSystemVersion: 25.0.0"], "one for a newer macOS")
        try await expect("1.4.324", hub, "1.0.0", [latest: file + "stagingPercentage: soon\nminimumSystemVersion: '>=12'"], "what cannot be read holds nothing back")
        try await expect("1.1.0", folder, "1.0.0", ["https://a.example/up/latest-mac.yml": "version: 1.1.0+77"], "a build number is not shown")
        try await expect("useless", hub, "1.5.0", [latest: file], "a source older than the app was left behind")
        try await expect("useless", hub, "1.0.0", [latest: "<html>"], "a page says nothing")
        try await expect(nil, hub, "1.0.0", [:], "silence")

        let list = atom("v0.4.0", "nightly", "v0.3.1-nightly.20", "v0.3.0-beta.2", "v0.3.1-nightly.19")
        let night = "\(releases)/download/v0.3.1-nightly.20/"
        try await expect("0.3.1-nightly.20", hub, "0.3.1-nightly.9", [night + "nightly-mac.yml": "version: 0.3.1-nightly.20"], list: list, "a nightly follows nightlies")
        try await expect("0.3.1-nightly.20", hub, "0.3.1-nightly.9", [night + "latest-mac.yml": "version: 0.3.1-nightly.20"], list: list, "under the usual name too")
        try await expect("0.4.0", hub, "0.3.0-beta.1", ["\(releases)/download/v0.4.0/latest-mac.yml": "version: 0.4.0"], list: list, "a beta takes the release")
        let beta = ElectronFeed("provider: github\nowner: a\nrepo: b\nchannel: beta")!
        try await expect("0.4.0", beta, "0.3.0-beta.1", ["\(releases)/download/v0.4.0/latest-mac.yml": "version: 0.4.0"], list: list, "a release with the usual file alone")
        try await expect("useless", hub, "0.3.0-canary.1", [:], list: list, "a channel with no release")
        try check(ElectronFeed.tag(in: ["v2.0.0-alpha.1", "v1.9.0-beta.1"], following: "beta") == "v1.9.0-beta.1"
            && ElectronFeed.tag(in: ["v2.0.0-beta.1"], following: "alpha") == "v2.0.0-beta.1", "a beta never goes back to an alpha")
        try check(!ElectronFeed.darwin.isEmpty && ElectronFeed.darwin.first?.isNumber == true, "the kernel's version: \(ElectronFeed.darwin)")
    }

    private static func anElectronAppFallsBackToHomebrewsList() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-electron-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Resources"), withIntermediateDirectories: true)
        try Data("provider: github\nowner: a\nrepo: b\n".utf8).write(to: folder.appendingPathComponent("Resources/app-update.yml"))
        let source = ElectronFeed.read(contents: folder)
        try check(source?.place == .github(owner: "a", repo: "b"), "read from the bundle")
        let app = AppBundleFacts(path: "/Applications/Claude.app", name: "Claude", identifier: "com.example.claude", version: "1.0.0", build: "1.0.0", electron: source)
        func answer(_ answers: [String: Data]) async -> AppReleaseCheck.Answer {
            await AppReleaseCheck.run([app], with: Web(answers), country: "US", system: "15.1")
        }
        let own = Data("version: 1.5.0".utf8), current = Data("version: 1.0.0".utf8)
        let both = await answer(["github.com": own, "formulae.brew.sh": list])
        try check(both.releases.map(\.to) == ["1.5.0"] && both.releases[0].way == .itself, "its own source comes first, and with no file named the app updates itself: \(both)")
        let newest = await answer(["github.com": current, "formulae.brew.sh": list]), silent = await answer(["formulae.brew.sh": list])
        try check(newest.releases.isEmpty, "and is believed when it has nothing newer")
        try check(silent.releases.map(\.to) == ["2.1"], "Homebrew's list answers when it is silent")
        let unlisted = await answer(["github.com": own])
        try check(unlisted.releases.count == 1 && !unlisted.incomplete && unlisted.unanswered.isEmpty, "a silent list is no matter to an app that was heard")
        let left = await answer(["github.com": Data("version: 0.9.0".utf8), "formulae.brew.sh": list])
        try check(left.releases.map(\.to) == ["2.1"] && left.unanswered.isEmpty, "a source left behind does not silence Homebrew's list")
        let unknown = await answer(["formulae.brew.sh": Data("[]".utf8)])
        try check(unknown.releases.isEmpty && unknown.unanswered == [app.path] && !unknown.incomplete, "silent and not listed: what was known stands")
        let listed = AppBundleFacts(path: app.path, name: app.name, identifier: app.identifier, version: "2.1.0", build: "2.1.0", electron: source)
        let latest = await AppReleaseCheck.run([listed], with: Web(["formulae.brew.sh": list]), country: "US", system: "15.1")
        try check(latest.releases.isEmpty && latest.unanswered.isEmpty, "silent, and Homebrew's list knows it is current: nothing is kept")
        let pulled = await answer(["github.com": Data("version: 0.9.0".utf8), "formulae.brew.sh": Data("[]".utf8)])
        try check(pulled.releases.isEmpty && pulled.unanswered.isEmpty && !pulled.incomplete, "a source that went back keeps no old offer")
        let other = AppBundleFacts(path: "/Applications/B.app", name: "B", identifier: "b", version: "1.0.0", build: "1", electron: source)
        let all = await AppReleaseCheck.run([app, other], with: Web(["formulae.brew.sh": list]), country: "US", system: "15.1")
        try check(all.incomplete && !all.offline && all.releases.count == 1 && all.unanswered == [other.path], "every one of several silent is asked again soon")
        let dead = await answer([:])
        try check(dead.offline && dead.unanswered == [app.path], "nobody answered")
        let odd = AppBundleFacts(path: "/Applications/B.app", name: "B", identifier: "b", version: "1.2", build: "1", electron: source)
        let unasked = await AppReleaseCheck.run([odd], with: Web([:]), country: "US", system: "15.1")
        try check(unasked.offline && unasked.incomplete, "an app whose source is not asked does not make the Mac online")
    }

    // MARK: The sheet

    /// The apps on a pretend Mac, and what its updates did.
    private final class Disk: @unchecked Sendable {
        private let lock = NSLock()
        private var builds: [String: String] = ["Fed": "10", "Two": "10", "Three": "10"]
        func build(_ name: String) -> String? { lock.withLock { builds[name] } }
        func set(_ name: String, _ build: String) { lock.withLock { builds[name] = build } }
    }

    @MainActor private final class World {
        let disk = Disk()
        var open: Set<String> = []
        var outcomes: [String: AppReplaceOutcome] = [:]
        var replaced: [String] = []
        var time = Date()
        /// Held until Stop.
        var held: String?
    }

    private struct Rig {
        let sheet: BoardApplicationsSheet, releases: AppReleasesState, cask: FakeCaskEngine, world: World, actions: ActionState, web: Web
        let cleanup: () -> Void
    }

    private static func make(homebrew: HomebrewStatus = .present) async -> Rig {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-any-updates-\(UUID().uuidString)")
        let marker = InFlightMarker(directory: directory)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: marker)
        let engine = FakeUninstallEngine(marker: marker), caskEngine = FakeCaskEngine(marker: marker), world = World(), disk = world.disk
        await caskEngine.useStatus(homebrew)
        await engine.useApps(["Fed", "Two", "Three", "Claude", "Brewed"].map {
            FfiInstalledApp(appId: $0, name: $0, bundleId: nil, path: "/Applications/\($0).app", sizeBytes: 1, lastUsedDays: nil,
                            blockedReason: $0 == "Brewed" ? "managed by Homebrew" : nil)
        })
        let web = Web(["fed.example": newer("11", "1.1"), "formulae.brew.sh": list])
        let services = AppReleasesState.Services(fetcher: web, facts: { path, name in
            if let build = disk.build(name) {
                return AppBundleFacts(path: path, name: name, identifier: "com.example.\(name)", version: build == "10" ? "1.0" : "1.1", build: build,
                                      feed: URL(string: "https://fed.example/\(name).xml"))
            }
            return AppBundleFacts(path: path, name: name, identifier: "com.example.\(name.lowercased())", version: "1.0", build: "1")
        }, isOpen: { world.open.contains($0) }, replace: { release, _ in
            let name = ((release.path as NSString).lastPathComponent as NSString).deletingPathExtension
            world.replaced.append(name)
            if world.held == name {
                while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
                return .stopped
            }
            let outcome = world.outcomes[name] ?? .replaced
            if outcome == .replaced, world.outcomes[name] == nil { disk.set(name, "11") }
            return outcome
        }, country: "US", system: "15.1", own: "com.mxrsv.tinysift")
        let releases = AppReleasesState(services: services, actions: actions, now: { world.time })
        let uninstall = UninstallState(engine: engine, actions: actions), cask = CaskState(engine: caskEngine, actions: actions)
        let sheet = BoardApplicationsSheet(uninstall: uninstall, cask: cask, actions: actions, releases: releases, measuring: { false },
                                           isLive: { _ in false }, resolveQuit: { _, _ in .unavailable("") })
        sheet.finishRun = { cask.close() }
        await uninstall.list()?.value
        await cask.loadOutdated()?.value
        await releases.checkIfNeeded(uninstall.apps)?.value
        return Rig(sheet: sheet, releases: releases, cask: caskEngine, world: world, actions: actions, web: web,
                   cleanup: { try? FileManager.default.removeItem(at: directory) })
    }

    private static func theReviewTicksWhatCanBeReplacedNow() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let sheet = rig.sheet
        try check(sheet.newer.map(\.name) == ["Claude", "Fed", "Three", "Two"], "four newer versions, none for Homebrew's app: \(sheet.newer.map(\.name))")
        let again = rig.releases.checkIfNeeded(sheet.uninstall.apps)
        try check(again == nil, "a fresh check is not repeated")
        try check(sheet.updateCount == sheet.updates.count + 4 && sheet.updateAllControl.enabled, "Update All counts both")
        try check(sheet.rows(running: []).first { $0.app.name == "Fed" }?.release?.to == "1.1", "the row carries its newer version")
        rig.world.open = ["/Applications/Two.app"]
        await sheet.updateAllPressed()?.value
        try check(sheet.face == .updates && !sheet.updateAllControl.enabled && sheet.uninstallBusy, "the review holds the sheet's other writes")
        try check(rig.releases.selection == ["/Applications/Fed.app", "/Applications/Three.app"], "an open app and one that updates itself are not ticked")
        rig.releases.toggle("/Applications/Claude.app")
        try check(rig.releases.selection.count == 2, "what TinySift cannot replace cannot be ticked")
        try check(rig.releases.chosen(running: ["/Applications/Fed.app"]).map(\.name) == ["Three"], "an app opened since is left out")
        sheet.back()
        try check(sheet.face == .list && rig.releases.reviewing == nil && rig.world.replaced.isEmpty, "Back replaces nothing")
        guard let claude = sheet.newer.first else { throw CheckFailure(message: "Claude") }
        sheet.updatePressed(claude)
        try check(sheet.face == .updates && rig.releases.reviewed == [claude] && !sheet.canUpdate(running: []), "one row's own review, with nothing to replace")
        try check(sheet.close() && rig.releases.reviewing == nil, "Close drops it")
    }

    private static func aRunReplacesOneAppAfterAnotherAndSaysHowItEnded() async throws {
        let rig = await make(homebrew: .missing)
        defer { rig.cleanup() }
        let sheet = rig.sheet
        // Two says it was replaced and is still the old build; Three was opened meanwhile.
        rig.world.outcomes = ["Two": .replaced, "Three": .open]
        var relisted = 0
        rig.releases.onUpdated = { relisted += 1 }
        await sheet.updateAllPressed()?.value
        await sheet.updateChosen(running: [])?.value
        try check(rig.world.replaced == ["Fed", "Three", "Two"] && relisted == 1, "one after the other: \(rig.world.replaced)")
        try check(rig.releases.report?.updated.map(\.name) == ["Fed"] && rig.releases.report?.failed.map(\.name) == ["Three", "Two"],
                  "the bundle's own version decides: \(String(describing: rig.releases.report))")
        try check(sheet.line?.title == "2 updates failed" && sheet.line?.detail?.contains("Quit it") == true && sheet.line?.action == .done, "the line says why")
        try check(sheet.newer.map(\.name) == ["Claude", "Three", "Two"], "the updated app is off the list")
        try check(rig.actions.running == nil && sheet.updateAllControl.enabled, "nothing is held after the run")
        sheet.finishUpdates()
        try check(sheet.line == nil && rig.releases.report == nil, "Done clears it")
    }

    private static func until(_ what: String, _ condition: @MainActor () -> Bool) async throws {
        for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
        try check(condition(), "timed out waiting for \(what)")
    }

    private static func stopLeavesTheRest() async throws {
        let rig = await make(homebrew: .missing)
        defer { rig.cleanup() }
        rig.world.held = "Fed"
        await rig.sheet.updateAllPressed()?.value
        let run = rig.sheet.updateChosen(running: [])
        try await until("Fed") { rig.releases.current?.name == "Fed" }
        try check(rig.sheet.line?.title == "Updating Fed…" && rig.sheet.line?.detail == "1 of 3" && rig.actions.running != nil, "the line follows the run")
        try check(rig.sheet.close(), "the sheet may close: the run goes on")
        rig.sheet.stopUpdates()
        await run?.value
        try check(rig.world.replaced == ["Fed"] && rig.releases.report?.failed.count == 3 && rig.releases.report?.updated.isEmpty == true, "nothing after it starts")
    }

    private static func homebrewGoesFirstAndARefusalKeepsTheReview() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        let sheet = rig.sheet
        await sheet.updateAllPressed()?.value
        let brewed = sheet.cask.selection.count
        try check(brewed > 0 && sheet.chosenUpdates(running: []) == brewed + 3, "Homebrew's ticks and the others' together")
        await rig.cask.failExecute(with: CaskEngineError.busy)
        await sheet.updateChosen(running: [])?.value
        try check(sheet.face == .updates && rig.releases.selection.count == 3 && rig.world.replaced.isEmpty, "refused before anything ran: the review is back")
        await rig.cask.failExecute(with: nil)
        await rig.cask.useReport(CaskRunReport(done: Array(sheet.cask.selection), failed: [], skipped: []))
        await sheet.updateChosen(running: [])?.value
        try check(rig.world.replaced == ["Fed", "Three", "Two"] && sheet.line?.updated == brewed + 3 && rig.releases.before == brewed, "one result for both")
        sheet.finishUpdates()
        try check(sheet.line == nil && !sheet.cask.isOpen, "Done clears both")
    }

    private static func stopDuringHomebrewStartsNothingElse() async throws {
        let rig = await make()
        defer { rig.cleanup() }
        await rig.sheet.updateAllPressed()?.value
        await rig.cask.holdExecute()
        let run = rig.sheet.updateChosen(running: [])
        for _ in 0..<400 { if await rig.cask.heldCount == 1 { break }; try await Task.sleep(for: .milliseconds(5)) }
        try check(rig.releases.waiting.count == 3 && rig.releases.isRunning, "the others wait for Homebrew")
        let brewed = rig.sheet.cask.selection.count
        // Homebrew's run ends as cancelled; a report released here would race with that.
        rig.sheet.stopUpdates()
        await run?.value
        try check(rig.world.replaced.isEmpty && !rig.releases.isRunning, "Stop started none of them")
        try check(rig.releases.report?.failed.count == 3 && rig.sheet.line?.title == "\(3 + brewed) updates failed", "and the result names them: \(String(describing: rig.sheet.line))")
    }

    /// An app updated while a check was still waiting for answers is not put back by it, and a source that stops answering takes nothing away.
    private static func aLateAnswerKeepsWhatIsTrueNow() async throws {
        let rig = await make(homebrew: .missing)
        defer { rig.cleanup() }
        await rig.web.hold(true)
        let late = rig.releases.check(rig.sheet.uninstall.apps)
        for _ in 0..<400 { if await rig.web.asked.count >= 5 { break }; try await Task.sleep(for: .milliseconds(5)) }
        guard let fed = rig.sheet.newer.first(where: { $0.name == "Fed" }) else { throw CheckFailure(message: "Fed is listed") }
        rig.sheet.updatePressed(fed)
        await rig.sheet.updateChosen(running: [])?.value
        await rig.web.drop("formulae.brew.sh")
        await rig.web.hold(false)
        await late?.value
        try check(rig.sheet.newer.map(\.name) == ["Claude", "Three", "Two"], "\(rig.sheet.newer.map(\.name))")
        try check(rig.releases.incomplete && !rig.releases.offline, "one source is missing")
        try check(rig.releases.checkIfNeeded(rig.sheet.uninstall.apps) == nil, "not asked again at once")
        rig.world.time += AppReleasesState.retry + 1
        try check(rig.releases.checkIfNeeded(rig.sheet.uninstall.apps) != nil, "but long before six hours")
        try check(rig.releases.offered(in: rig.sheet.uninstall.apps.filter { $0.name != "Two" }).count == 2, "an app that is gone does not count")
        let cask = CaskUpdate(id: "two-app", name: "Two", from: "1.0", to: "1.1", isRunning: false, appPath: "/Applications/Two.app")
        try check(rig.releases.offered(in: rig.sheet.uninstall.apps, besides: [cask]).map(\.name) == ["Claude", "Three"], "Homebrew's update is not offered twice")
        try check(rig.releases.found(in: rig.sheet.uninstall.apps, besides: [cask]) == 2 && rig.releases.found(in: [], besides: [cask]) == 2,
                  "the board's count stands while the list is read again")
    }

    private static func aMacWithoutHomebrewStillUpdates() async throws {
        let rig = await make(homebrew: .missing)
        defer { rig.cleanup() }
        try check(rig.sheet.updateAllControl.enabled && AppsTableCopy.updateAll(rig.sheet.updateCount) == "Update All (4)…", "no Homebrew needed")
        let offline = AppReleasesState(services: .init(fetcher: Web([:]), facts: { path, name in
            AppBundleFacts(path: path, name: name, identifier: "x", version: "1", build: "1")
        }, isOpen: { _ in false }, replace: { _, _ in .replaced }, country: "US", system: "15.1", own: ""), actions: rig.actions)
        try check(offline.found(in: rig.sheet.uninstall.apps, besides: []) == nil, "no count before the first check")
        await offline.check(rig.sheet.uninstall.apps)?.value
        try check(offline.offline && offline.releases.isEmpty, "a check that reached nobody says so")
        let retried = offline.checkIfNeeded(rig.sheet.uninstall.apps)
        try check(retried != nil, "and the next visit tries again")
        await retried?.value
    }
}
