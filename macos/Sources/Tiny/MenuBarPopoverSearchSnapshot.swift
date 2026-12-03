#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes of the popover's search (A1), in the whole frame on the mock's sample data: text that
/// finds several apps, one app, none, worst-case names and figures, no sample yet, an app that cannot quit, figures not measured on a
/// Mac whose totals are not known, the picked app gone, and a short screen. Nothing reads the Mac and nothing quits.
extension Main {
    static let popoverSearchScenes: Set<SnapshotScene> = [
        .popoverSearchTyping, .popoverSearchOne, .popoverSearchNone, .popoverSearchWorst, .popoverSearchWaiting, .popoverSearchRefused,
        .popoverSearchUnmeasured, .popoverSearchLeft, .popoverSearchShort
    ]

    @MainActor static func renderPopoverSearch(_ scene: SnapshotScene, to url: URL) async throws {
        for source in PopoverSearchFixture.iconSources + PopoverPageFixture.iconSources {
            for side in [PopoverMetrics.logo, PopoverSearchLayout.logo] {
                _ = await ItemIconLoader.shared.load(source, points: CGSize(width: side, height: side), scale: 2)
            }
        }
        let margin = Theme.Space.s4
        let height = PopoverFrameSize.height(visible: scene == .popoverSearchShort ? PopoverSearchFixture.shortScreen : nil)
        try await render(PopoverSearchScene(scene: scene, height: height).padding(margin).frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Theme.Look.page),
                         size: NSSize(width: PopoverFrameSize.width + 2 * margin, height: height + 2 * margin), to: url)
    }
}

/// The mock's data set (`mock/index.html`, `APPS` and `LONG`): one source for every search scene.
enum PopoverSearchFixture {
    private static let gibibyte = LookOverviewModel.gibibyte
    /// A 1024 × 640 screen's visible frame, as the frame's short scene.
    static let shortScreen: CGFloat = 556

    /// Name, CPU in % of one core, memory in GB, processes; a name without an app bundle is a lone process.
    private static let apps: [(String, Double, Double, Int)] = [
        ("Xcode", 182, 3.8, 38), ("Docker", 96, 2.6, 14), ("Safari", 41, 1.9, 22), ("node", 24, 0.42, 3), ("Slack", 18, 0.9, 7),
        ("WindowServer", 14, 1.1, 1), ("Visual Studio Code", 12, 1.4, 19), ("Figma", 9, 0.8, 9), ("mds_stores", 7.2, 0.31, 1),
        ("Spotify", 6, 0.5, 5), ("Google Chrome", 3, 0.3, 12), ("Finder", 2.6, 0.12, 1), ("Discord", 2.1, 0.28, 6), ("Telegram", 1.4, 0.22, 2),
        ("Notion", 1.2, 0.6, 8), ("Raycast", 1.1, 0.09, 3), ("Obsidian", 0.8, 0.19, 5), ("Cursor", 0.5, 0.07, 6)
    ]
    private static let processes: Set<String> = ["node", "WindowServer", "mds_stores"]
    /// What the app-row Quit would not quit: a protected app, and every lone process (`AppQuit.resolve`: not an app bundle).
    static let refused: Set<String> = processes.union(["Finder"])

    private static func icon(_ name: String) -> ItemIconSource? {
        guard !processes.contains(name) else { return nil }
        let path = switch name {
        case "Finder": "/System/Library/CoreServices/Finder.app"
        default: "/Applications/\(name).app"
        }
        return .app(URL(fileURLWithPath: path))
    }

    static var iconSources: [ItemIconSource] { apps.compactMap { icon($0.0) } }

    private static func found(_ name: String, icon: ItemIconSource?, cpu: Double?, gigabytes: Double?, processes: Int, pid: Int) -> PopoverSearchApp {
        PopoverSearchApp(id: name, name: name, icon: icon, processes: processes, cpuPercent: cpu, memoryBytes: gigabytes.map { UInt64($0 * gibibyte) },
                         key: PopoverProcessKey(pid: UInt32(500 + pid), startTime: 1))
    }

    static let list: [PopoverSearchApp] = apps.enumerated().map { index, app in
        found(app.0, icon: icon(app.0), cpu: app.1, gigabytes: app.2, processes: app.3, pid: index)
    }

    /// The mock's worst case: names that never end, more cores than one bar, a process that takes nothing, on a 24-core, 128 GB Mac.
    static let worst: [PopoverSearchApp] = {
        let head = [
            found("Google Chrome Helper (Renderer) for a window whose title never seems to end", icon: icon("Google Chrome"), cpu: 2380,
                  gigabytes: 112.4, processes: 1204, pid: 100),
            found("Visual Studio Code - Insiders (Extension Development Host Helper) [tinysift-workspace]", icon: icon("Visual Studio Code"),
                  cpu: 1240, gigabytes: 31.2, processes: 312, pid: 101),
            found("com.apple.WebKit.WebContent.Development.CaptivePortal.Helper", icon: nil, cpu: 99.9, gigabytes: 9.8, processes: 88, pid: 102),
            found("idle-helper", icon: nil, cpu: 0, gigabytes: 0.004, processes: 1, pid: 103)
        ]
        return head + apps.dropFirst().prefix(13).enumerated().map { index, app in
            found("\(app.0) (\(app.0) Helper, GPU and Networking Service)", icon: icon(app.0), cpu: app.1 / 100, gigabytes: app.2 / 50, processes: app.3,
                  pid: 110 + index)
        }
    }()

    /// Visual Studio Code's CPU and all of Discord not measured yet.
    static let unmeasured: [PopoverSearchApp] = list.map { app in
        switch app.name {
        case "Visual Studio Code": found(app.name, icon: app.icon, cpu: nil, gigabytes: 1.4, processes: app.processes, pid: 200)
        case "Discord": found(app.name, icon: app.icon, cpu: nil, gigabytes: nil, processes: app.processes, pid: 201)
        default: app
        }
    }

    /// Whether a found name is an app (it has an icon of its own) in whichever list holds it.
    static func hasIcon(_ name: String) -> Bool { (list + worst).first { $0.name == name }?.icon != nil }

    /// `popover-search-left`: Xcode was picked and has quit, so nothing is picked (UG-PO6); every other scene starts fresh.
    static func hold(_ scene: Main.SnapshotScene, readings: PopoverReadings) -> PopoverSearchHold {
        guard scene == .popoverSearchLeft, let now = readings.searchList else { return PopoverSearchHold() }
        let text = query(scene), before = PopoverSearch.matches(list, query: text)
        guard let xcode = before.first(where: { $0.name == "Xcode" }) else { return PopoverSearchHold() }
        return PopoverSearchHold().updated(query: text, matches: before).picking(xcode)
            .updated(query: text, matches: PopoverSearch.matches(now, query: text))
    }

    static func query(_ scene: Main.SnapshotScene) -> String {
        switch scene {
        case .popoverSearchOne: "xcode"
        case .popoverSearchNone: "zoomm"
        case .popoverSearchWorst: "helper"
        case .popoverSearchRefused: "finder"
        default: "co"
        }
    }

    /// The frame scenes' state (memory pressure amber, the disk almost full, news on the rail) with what the search reads: the list,
    /// twelve cores and 24 GB; the worst case's Mac has 24 cores and 128 GB, the unmeasured one's totals are not known.
    @MainActor static func readings(_ scene: Main.SnapshotScene) -> PopoverReadings {
        var readings = PopoverPageFixture.lists(PopoverFixture.readings(low: true))
        readings.pressure = .warning
        readings.appUpdates = 3
        readings.worktreesToGo = 3
        readings.worktreesToGoBytes = 4_100_000_000
        readings.logicalCores = 12
        readings.memoryTotal = UInt64(24 * gibibyte)
        switch scene {
        case .popoverSearchWaiting:
            readings.searchList = nil
        case .popoverSearchWorst:
            readings.searchList = worst
            readings.logicalCores = 24
            readings.memoryTotal = UInt64(128 * gibibyte)
        case .popoverSearchUnmeasured:
            readings.searchList = unmeasured
            readings.logicalCores = nil
            readings.memoryTotal = nil
        case .popoverSearchLeft:
            readings.searchList = list.filter { $0.name != "Xcode" }
        default:
            readings.searchList = list
        }
        return readings
    }
}

private struct PopoverSearchScene: View {
    let scene: Main.SnapshotScene
    let height: CGFloat

    private static let launch = Date(timeIntervalSince1970: 1_000)

    /// The window's own answers: a protected app and a lone process have no Quit; every other app may quit.
    private func model(_ pick: PopoverPick?) -> PopoverActionRowModel? {
        guard let pick else { return nil }
        let refused = PopoverSearchFixture.refused.contains(pick.name) || !PopoverSearchFixture.hasIcon(pick.name)
        let resolution: AppQuit.Resolution = refused ? .unavailable(ActionCopy.refusal(.protected(name: pick.name)))
            : .ready(AppQuitTarget(name: pick.name, bundlePath: "/Applications/\(pick.name).app", pid: 500, launchDate: Self.launch))
        return PopoverActionRowModel(pick: pick, resolution: resolution, blocker: nil)
    }

    var body: some View {
        let readings = PopoverSearchFixture.readings(scene), query = PopoverSearchFixture.query(scene)
        PopoverTabbedFrame(readings: readings, page: .constant(.cpu), search: .constant(query), actions: PopoverActions(), height: height) {
            PopoverPageContent(page: $0, readings: readings, record: ResourceFixture.record(), actions: PopoverPageActions())
        } results: {
            PopoverSearchPage(query: query, readings: readings, hold: PopoverSearchFixture.hold(scene, readings: readings)) { pick in
                PopoverPickActions(model: model(pick), details: {}, quit: { _ in })
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Look.border))
    }
}
#endif
