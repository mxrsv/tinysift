#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The website's `landing-*` scenes: the whole 1440 x 900 window (the landing MacBook's 16:10 screen) over fixed
/// data, so every render shows the same Mac and nothing from the machine that renders it. Overview's history is made
/// up (30 samples, 2 s apart), which is why these scenes carry the landing's name and are never used to judge live
/// behaviour. Clean, Storage and Apps reuse their display engines. App icons come from the bundles the fixtures
/// name; a Mac without one of them draws the generic icon in that row.
extension Main {
    static let landingScenes: Set<SnapshotScene> = [.landingOverview, .landingStorage, .landingApps]
    @MainActor private static var landingSize: NSSize { NSSize(width: ProcessesView.defaultWidth, height: 900) }

    @MainActor static func renderLanding(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let state = AppState(cleanEngine: DisplayCleanEngine(data: .showcase), storageEngine: DisplayStorageEngine(),
                             uninstallEngine: DisplayUninstallEngine(), markerDirectory: markers)
        switch scene {
        case .landingOverview:
            LandingFixture.fill(state)
            await state.storage.refreshCapacity().value
        case .landingStorage:
            state.screen = .storage
            await state.storage.refreshCapacity().value
            await state.storage.scan(DisplayStorageEngine.home)?.value
        case .landingApps:
            state.screen = .apps
            state.apply(DisplayUninstallEngine.runningSnapshot())
            await state.uninstall.list()?.value
        default:
            throw NSError(domain: "Tiny", code: 12, userInfo: [NSLocalizedDescriptionKey: "\(scene.rawValue) is not a landing scene"])
        }
        let window = ProcessesView(state: state, startsPolling: false).environment(\.reviewHome, ReviewFixture.home)
        try await render(window, size: landingSize, to: url)
        print("Rendered \(scene.rawValue) to \(url.path)")
    }
}

/// Fixed sample data for the landing scenes: a developer's Mac after a build, with a dev server and a database
/// listening, and a Clean scan with the Safe categories plus two Review picks ticked. Sizes and names are invented;
/// risks and groups follow the engine's real categories.
enum LandingFixture {
    static let user = "you"
    private static let sampleCount = 30
    private static let memoryTotal = gib(24)
    /// Whole-machine CPU per sample, oldest first: a build finishing, then the machine settling.
    private static let systemCPU: [Float] = [24, 26, 25, 29, 33, 31, 36, 42, 40, 45, 51, 48, 46, 52, 58, 61, 57, 54, 50, 47,
                                             44, 46, 43, 40, 38, 41, 39, 37, 38, 38]

    private struct Template {
        let pid: UInt32
        let name: String
        let path: String?
        /// Per-core percentage at the newest sample; earlier samples move around it.
        let cpu: Float
        let memory: UInt64
        var parent: UInt32? = nil
        var user = LandingFixture.user
        var current = true
        var startedHoursAgo: Double = 3
    }

    private static let chrome = "/Applications/Google Chrome.app"
    private static let chromeHelpers = "\(chrome)/Contents/Frameworks/Google Chrome Framework.framework/Versions/Current/Helpers"
    private static let code = "/Applications/Visual Studio Code.app"

    private static let apps: [Template] = [
        Template(pid: 2410, name: "Google Chrome", path: "\(chrome)/Contents/MacOS/Google Chrome", cpu: 21, memory: mib(1180)),
        Template(pid: 2431, name: "Google Chrome Helper (Renderer)",
                 path: "\(chromeHelpers)/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)",
                 cpu: 18, memory: mib(760), parent: 2410),
        Template(pid: 2438, name: "Google Chrome Helper (GPU)",
                 path: "\(chromeHelpers)/Google Chrome Helper (GPU).app/Contents/MacOS/Google Chrome Helper (GPU)",
                 cpu: 9, memory: mib(420), parent: 2410),
        Template(pid: 3120, name: "Code", path: "\(code)/Contents/MacOS/Electron", cpu: 19, memory: mib(640)),
        Template(pid: 3131, name: "Code Helper (Renderer)",
                 path: "\(code)/Contents/Frameworks/Code Helper (Renderer).app/Contents/MacOS/Code Helper (Renderer)",
                 cpu: 12, memory: mib(480), parent: 3120),
        Template(pid: 2890, name: "Spotify", path: "/Applications/Spotify.app/Contents/MacOS/Spotify", cpu: 12, memory: mib(430)),
        Template(pid: 2704, name: "Discord", path: "/Applications/Discord.app/Contents/MacOS/Discord", cpu: 8.5, memory: mib(780)),
        Template(pid: 1988, name: "Safari", path: "/Applications/Safari.app/Contents/MacOS/Safari", cpu: 6.2, memory: mib(960)),
        Template(pid: 3302, name: "Obsidian", path: "/Applications/Obsidian.app/Contents/MacOS/Obsidian", cpu: 3.8, memory: mib(310)),
        Template(pid: 1120, name: "Finder", path: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder", cpu: 1.9, memory: mib(160),
                 startedHoursAgo: 26),
        Template(pid: 1744, name: "Mail", path: "/System/Applications/Mail.app/Contents/MacOS/Mail", cpu: 1.1, memory: mib(240), startedHoursAgo: 26),
        Template(pid: 2066, name: "Terminal", path: "/System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal", cpu: 0.6, memory: mib(48),
                 startedHoursAgo: 5),
        Template(pid: 3410, name: "Notes", path: "/System/Applications/Notes.app/Contents/MacOS/Notes", cpu: 0.3, memory: mib(120)),
        Template(pid: 1810, name: "Music", path: "/System/Applications/Music.app/Contents/MacOS/Music", cpu: 0.2, memory: mib(180), startedHoursAgo: 26),
    ]

    private static let background: [Template] = [
        Template(pid: 4112, name: "node", path: "/opt/homebrew/bin/node", cpu: 14, memory: mib(520), startedHoursAgo: 1),
        Template(pid: 4188, name: "node", path: "/opt/homebrew/bin/node", cpu: 4.2, memory: mib(310), startedHoursAgo: 1),
        Template(pid: 812, name: "postgres", path: "/opt/homebrew/opt/postgresql@17/bin/postgres", cpu: 1.8, memory: mib(210), startedHoursAgo: 26),
        Template(pid: 268, name: "WindowServer", path: "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/Resources/WindowServer",
                 cpu: 8.4, memory: mib(680), user: "_windowserver", current: false, startedHoursAgo: 26),
        Template(pid: 0, name: "kernel_task", path: nil, cpu: 5.1, memory: gib(1.9), user: "root", current: false, startedHoursAgo: 26),
        Template(pid: 402, name: "mds_stores",
                 path: "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Versions/A/Support/mds_stores",
                 cpu: 2.6, memory: mib(140), user: "root", current: false, startedHoursAgo: 26),
        Template(pid: 531, name: "cloudd", path: "/System/Library/PrivateFrameworks/CloudDocsDaemon.framework/Versions/A/Support/cloudd",
                 cpu: 0.4, memory: mib(62), startedHoursAgo: 26),
        Template(pid: 610, name: "bluetoothd", path: "/usr/sbin/bluetoothd", cpu: 0.1, memory: mib(18), user: "root", current: false,
                 startedHoursAgo: 26),
    ]

    /// Listening ports at the newest sample: the dev server, its preview and the database.
    private static let ports: [(port: UInt16, pid: UInt32)] = [(3000, 4112), (5173, 4188), (5432, 812)]

    // MARK: Overview

    /// How far a display scene pushes the sample: CPU points added to every sample (clamped at 100) and the pressure
    /// macOS reports. The default is the landing Mac, untouched.
    struct Profile {
        var cpuOffset: Float = 0
        var pressure: FfiMemoryPressure = .normal
        static let landing = Profile()
        /// Whole-machine CPU ends at 78%, memory pressure Warning.
        static let warning = Profile(cpuOffset: 40, pressure: .warning)
        /// Whole-machine CPU ends at 96%, memory pressure Critical.
        static let critical = Profile(cpuOffset: 58, pressure: .critical)
    }

    /// Feeds `sampleCount` samples through the real `apply`, so groups, history and the chart come from the same code
    /// as a live run, then the listeners.
    @MainActor static func fill(_ state: AppState, profile: Profile = .landing) {
        let end = Date()
        for index in 0..<sampleCount {
            let at = end.addingTimeInterval(-Double(sampleCount - 1 - index) * ResourceSeries.sampleInterval)
            state.apply(snapshot(at: index, date: at, start: end, profile: profile))
        }
        state.applyListeners(listeners(at: end))
    }

    private static func snapshot(at index: Int, date: Date, start: Date, profile: Profile) -> FfiProcessSnapshot {
        let processes = (apps + background).map { process($0, at: index, start: start) }
        let usage = FfiSystemUsage(cpuPercent: min(100, systemCPU[index] + profile.cpuOffset), cpuWarmingUp: false, memoryUsedBytes: memoryUsed(at: index),
                                   memoryTotalBytes: memoryTotal, memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: cores(at: index), cpuBrand: "Apple M4 Pro", logicalCores: 12,
                                   loadAverage: FfiLoadAverage(one: 3.4, five: 2.9, fifteen: 2.6), swapUsedBytes: 0, swapTotalBytes: 0,
                                   memoryPressure: profile.pressure)
        return FfiProcessSnapshot(processes: processes, sampledAt: UInt64(date.timeIntervalSince1970), cpuMeasured: true, systemUsage: usage)
    }

    /// Each process drifts around its own figure and lands on it at the newest sample.
    private static func process(_ template: Template, at index: Int, start: Date) -> FfiProcessInfo {
        let phase = Double(index - (sampleCount - 1)) * 0.55 + Double(template.pid % 7)
        let drift = index == sampleCount - 1 ? 0 : 0.25 * sin(phase)
        return FfiProcessInfo(pid: template.pid, name: template.name, user: template.user, isCurrentUser: template.current,
                              parentPid: template.parent, startTime: UInt64(start.timeIntervalSince1970 - template.startedHoursAgo * 3600),
                              cpuPercent: Float(Double(template.cpu) * (1 + drift)), cpuMeasured: true, memoryBytes: template.memory,
                              executablePath: template.path, refusal: nil)
    }

    /// 15.4 to 15.8 GB, ending on 15.6 GB.
    private static func memoryUsed(at index: Int) -> UInt64 {
        gib(15.6 + 0.2 * sin(Double(index) * 0.4))
    }

    private static func cores(at index: Int) -> [Float?] {
        (0..<12).map { core in systemCPU[index] + Float(core % 3) * 6 - 6 }
    }

    private static func listeners(at date: Date) -> FfiListeners {
        let owners = Dictionary(background.map { ($0.pid, process($0, at: sampleCount - 1, start: date)) }, uniquingKeysWith: { first, _ in first })
        let rows = ports.map { port, pid in
            FfiListener(port: port, address: "127.0.0.1", pid: pid, process: owners[pid], refusal: nil, actionable: true)
        }
        return FfiListeners(listeners: rows, visibilityCaveat: "Only this user's listeners are visible.",
                            sampledAt: UInt64(date.timeIntervalSince1970))
    }

    // MARK: Clean

    /// Every Safe item (ticked by the app) plus two Review picks the user made.
    static let cleanSelection: Set<String> = ["derived-a", "derived-b", "derived-c", "crash-a", "crash-b", "crash-c", "logs-a", "logs-b",
                                               "font-a", "font-b", "node-a", "node-b", "sim-a"]

    static func cleanCategories() -> [FfiCleanCategory] {
        let home = ReviewFixture.home
        let library = "\(home)/Library", dev = "\(home)/Developer", downloads = "\(home)/Downloads"
        let derived = "\(library)/Developer/Xcode/DerivedData", caches = "\(library)/Caches"
        let recent: [FfiEvidence] = [.modified(at: day(2026, 9, 28))]
        let idle: [FfiEvidence] = [.manifestModified(file: "package.json", at: day(2026, 6, 14)), .lastCommit(at: day(2026, 6, 16)), .workTreeClean]
        return [
            category("xcode-derived-data", "Xcode DerivedData", "Build output Xcode regenerates on the next build.", .safe, .appRecreates, [
                item("derived-a", "\(derived)/TinySift-gpvqxkzmhdbcwtfnsjyraeloiu", 2_600_000_000, .safe, recent),
                item("derived-b", "\(derived)/Ledger-aqwsderfgtyhujikolpzxcvbnm", 1_300_000_000, .safe, [.modified(at: day(2026, 8, 19))]),
                item("derived-c", "\(derived)/Weather-mnbvcxzlkjhgfdsapoiuytrewq", 420_000_000, .safe, [.modified(at: day(2026, 7, 2))])]),
            category("crash-reports", "Crash reports", "Crash and diagnostic reports kept only for troubleshooting.", .safe, .appRecreates, [
                item("crash-a", "\(library)/Logs/DiagnosticReports/Spotify-2026-09-02-101522.ips", 12_000_000, .safe, [.modified(at: day(2026, 9, 2))]),
                item("crash-b", "\(library)/Logs/DiagnosticReports/Code Helper-2026-08-21-184010.ips", 9_000_000, .safe, [.modified(at: day(2026, 8, 21))]),
                item("crash-c", "\(library)/Logs/DiagnosticReports/Discord-2026-07-30-092248.ips", 15_000_000, .safe, [.modified(at: day(2026, 7, 30))])]),
            category("user-logs", "User logs", "App logs kept only for troubleshooting.", .safe, .appRecreates, [
                item("logs-a", "\(library)/Logs/JetBrains", 140_000_000, .safe, recent),
                item("logs-b", "\(library)/Logs/Docker Desktop", 70_000_000, .safe, recent)]),
            category("font-quicklook-caches", "Font and Quick Look caches", "Font and Quick Look thumbnail caches macOS rebuilds.", .safe,
                     .appRecreates, [
                        item("font-a", "\(caches)/com.apple.FontRegistry", 64_000_000, .safe, recent),
                        item("font-b", "\(caches)/com.apple.QuickLook.thumbnailcache", 32_000_000, .safe, recent)]),
            category("node-modules", "node_modules idle 30+ days", "Dependencies in projects with no edits or commits for 30 days.", .review,
                     .rebuild(command: "npm install"), [
                        item("node-a", "\(dev)/landing-v1/node_modules", 1_200_000_000, .review, idle),
                        item("node-b", "\(dev)/invoice-tool/node_modules", 710_000_000, .review,
                             [.manifestModified(file: "package.json", at: day(2026, 5, 3)), .notGitRepo])]),
            category("ios-simulator-caches", "iOS Simulator caches", "Simulator caches Xcode recreates when it needs them.", .review, .appRecreates, [
                item("sim-a", "\(library)/Developer/CoreSimulator/Caches/dyld", 2_100_000_000, .review, [.modified(at: day(2026, 8, 7))])]),
            category("browser-caches", "Browser caches", "Cache folders only, never cookies, logins or history.", .review, .appRecreates, [
                item("browser-safari", "\(caches)/com.apple.Safari", 540_000_000, .review, recent + [.owningApp(name: "Safari")]),
                item("browser-chrome", "\(caches)/Google/Chrome", 610_000_000, .review, recent + [.owningApp(name: "Google Chrome")]),
                item("browser-firefox", "\(caches)/Firefox", 160_000_000, .review, [.modified(at: day(2026, 9, 11)), .owningApp(name: "Firefox")])]),
            category("user-caches", "User caches", "Per-app caches in your Library that each app rebuilds.", .review, .appRecreates, [
                item("cache-spotify", "\(caches)/com.spotify.client", 410_000_000, .review, recent + [.owningApp(name: "Spotify")]),
                item("cache-discord", "\(caches)/com.hnc.Discord", 230_000_000, .review, recent + [.owningApp(name: "Discord")]),
                item("cache-figma", "\(caches)/com.figma.Desktop", 150_000_000, .review, [.modified(at: day(2026, 9, 20)), .owningApp(name: "Figma")]),
                item("cache-notion", "\(caches)/notion.id", 70_000_000, .review, recent + [.owningApp(name: "Notion")])]),
            category("npm-cache", "npm cache", "npm's package cache, downloaded again when needed.", .review, .redownload, [
                item("npm-a", "\(home)/.npm/_cacache", 640_000_000, .review, recent)]),
            category("downloads-old", "Old downloads", "Files directly in Downloads, not modified or opened for 30 days.", .review, .trashOnly, [
                item("dl-xcode", "\(downloads)/Xcode_26.xip", 3_200_000_000, .review, [.modified(at: day(2026, 6, 9)), .lastOpened(at: day(2026, 6, 10))]),
                item("dl-slides", "\(downloads)/conference-slides.pdf", 48_000_000, .review, [.modified(at: day(2026, 7, 22)), .lastOpened(at: day(2026, 7, 23))]),
                item("dl-font", "\(downloads)/Inter-4.1.zip", 9_400_000, .review, [.modified(at: day(2026, 8, 1))]),
                item("dl-recovery", "\(downloads)/recovery-codes.txt", 4_096, .review,
                     [.modified(at: day(2026, 6, 12)), .sensitive(reason: "recovery or backup codes")])]),
            category("mail-attachments", "Mail attachments", "Copies Mail saved when you opened attachments.", .review, .trashOnly, [
                item("mail-a", "\(library)/Containers/com.apple.mail/Data/Library/Mail Downloads/Q3-report.pdf", 280_000_000, .review,
                     [.modified(at: day(2026, 8, 28))]),
                item("mail-b", "\(library)/Containers/com.apple.mail/Data/Library/Mail Downloads/brand-assets.zip", 130_000_000, .review,
                     [.modified(at: day(2026, 7, 15))])]),
            category("docker", "Docker images and build cache", "Unused images and build cache, as Docker counts them.", .review, .redownload, [
                item("docker-a", "\(library)/Containers/com.docker.docker/Data/vms/0/data", 12_000_000_000, .review, recent)],
                     desktop: .reportOnly(reason: .notPerPathTrash)),
        ]
    }

    private static func mib(_ value: Double) -> UInt64 { UInt64(value * 1_048_576) }
    private static func gib(_ value: Double) -> UInt64 { UInt64(value * 1_073_741_824) }

    // The display engine's builders, named here so the list above reads as data.
    private static func day(_ year: Int, _ month: Int, _ day: Int) -> Int64 { DisplayCleanEngine.day(year, month, day) }
    private static func item(_ id: String, _ path: String, _ size: UInt64, _ risk: FfiRisk, _ evidence: [FfiEvidence]) -> FfiCleanCandidate {
        DisplayCleanEngine.item(id, path, size, risk, evidence)
    }
    private static func category(_ id: String, _ label: String, _ reason: String, _ risk: FfiRisk, _ comesBack: FfiComesBack,
                                 _ items: [FfiCleanCandidate], desktop: FfiDesktopAction = .moveToTrash) -> FfiCleanCategory {
        DisplayCleanEngine.category(id, label, reason, risk, comesBack, items, desktop: desktop)
    }
}
#endif
