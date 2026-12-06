import AppKit
import Foundation
import TinyEngine

/// What the popover shows, as a function of the readings it is given (spec 2026-12-05-visual-axis-fixes, P1): unavailable stays
/// unavailable, the disk warns orange only on a reading, a process's CPU is a share of the whole Mac, and a row opens its app.
@MainActor enum MenuBarPopoverTests {
    static func run() async throws {
        try readingsStayUnavailableUntilRead()
        try processesAreAShareOfTheWholeMac()
        try theDiskWarnsOnlyOnAReadingAndNeverRed()
        try cleanFigureIsOnlyAKeptScan()
        try agentsBarIsTheTightestLimitUsed()
        try await aPopoverRowOpensItsAppInTheWindow()
        try await openingThePopoverReadsNoEnergy()
        try theStatusItemGlyphDrawsAMark()
        try closeNoticeIsClaimedOnce()
        try theRightClickMenuListsItsItemsInOrder()
        print("PASS: 10 popover checks (unread readings, processes on the whole Mac, disk warning, clean figure, Agents bar, row opens app, no energy read on open, glyph, close notice once, right-click menu)")
    }

    private static func closeNoticeIsClaimedOnce() throws {
        let suite = "tinysift-close-notice-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try check(MenuBarCloseNotice.claim(defaults), "the first close shows the line")
        try check(!MenuBarCloseNotice.claim(defaults), "the next close does not")
        try check(!MenuBarCloseNotice.claim(UserDefaults(suiteName: suite)!), "a relaunch keeps it shown")
    }

    private static let gibibyte: UInt64 = 1_073_741_824

    private static func usage(cpu: Float? = 38, warming: Bool = false, cores: [Float?] = [], logical: UInt32? = nil,
                              used: UInt64? = nil, total: UInt64? = nil, pressure: FfiMemoryPressure? = .normal, swap: UInt64? = nil,
                              network: FfiNetworkThroughput? = nil, networkWarming: Bool = false) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: warming, memoryUsedBytes: used, memoryTotalBytes: total, memoryAppsBytes: nil,
                       memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: cores, cpuBrand: nil, logicalCores: logical,
                       loadAverage: nil, swapUsedBytes: swap, swapTotalBytes: nil, memoryPressure: pressure, network: network,
                       networkWarmingUp: networkWarming)
    }

    private static func disk(free: UInt64, total: UInt64 = 500_000_000_000) -> FfiDiskCapacity {
        FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: total, availableBytes: free)
    }

    private static func readings(usage: FfiSystemUsage? = nil, groups: [AppGroup]? = nil, sessions: [AgentSession]? = nil,
                                 disk: FfiDiskCapacity? = nil, almostFull: Bool = false, scan: CleanLastScan? = nil) -> PopoverReadings {
        PopoverReadings(usage: usage, groups: groups, sessions: sessions, disk: disk, diskAlmostFull: almostFull, lastScan: scan)
    }

    private static func row(_ pid: UInt32, _ name: String, cpu: Float? = 10, memory: UInt64? = 100, app: Bool = false,
                            parent: UInt32? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu,
                       cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: app ? "/Applications/\(name).app/Contents/MacOS/\(name)" : nil,
                       refusal: nil)
    }

    private static func readingsStayUnavailableUntilRead() throws {
        let none = readings()
        try check(none.cpu == nil && none.memoryFigure == nil && none.sessions == nil && none.processes == nil && none.diskFreeLine == nil
                  && none.storage == nil && none.diskSeverity == .normal, "nothing read draws dashes, never zeros, and warns nothing")
        try check(readings(usage: usage(warming: true)).cpu == nil, "CPU while warming up is unavailable")
        let read = readings(usage: usage(logical: 12, used: 6 * gibibyte, total: 24 * gibibyte), sessions: [], disk: disk(free: 188_000_000_000, total: 494_000_000_000))
        try check(read.cpu == 38 && read.sessions == 0 && read.memoryShare == 0.25 && read.memoryFigure == LookOverviewModel.gigabytes(Double(6 * gibibyte)),
                  "read values show, no agents is a count of zero, and the memory bar is the share of the Mac")
        try check(read.diskFreeLine == "188 GB free of 494 GB" && read.storage?.parts == nil, "free of total as Finder counts; used and free until Apps and System are read")
        try check(readings(usage: usage(used: 6 * gibibyte)).memoryShare == nil, "an unread total draws no memory bar")
    }

    private static func processesAreAShareOfTheWholeMac() throws {
        func app(_ name: String, cpu: Float?, memory: UInt64?, pid: UInt32) -> AppGroup {
            AppGroup(id: name, name: name, bundlePath: "/Applications/\(name).app", members: [row(pid, name, cpu: cpu, memory: memory)])
        }
        let groups = [app("Xcode", cpu: 182.4, memory: 3 * gibibyte, pid: 1), app("Chrome", cpu: 96, memory: 5 * gibibyte, pid: 2),
                      AppGroup(id: "daemon", name: "WindowServer", bundlePath: nil, members: [row(3, "WindowServer", cpu: 40.8, memory: 600)]),
                      app("Idle", cpu: nil, memory: 100, pid: 4)]
        let shown = readings(usage: usage(logical: 12), groups: groups)
        guard let rows = shown.processes else { throw CheckFailure(message: "a current sample lists processes") }
        try check(rows.map(\.name) == ["Xcode", "Chrome", "WindowServer", "Idle"], "apps and lone processes, busiest first; an unmeasured one last")
        try check(rows[0].cpu == PopoverProcessRow.cpuFigure(15.2) && rows[1].cpu == PopoverProcessRow.cpuFigure(8) && rows[3].cpu == PopoverReadings.unavailable,
                  "CPU is a share of the whole Mac (182% of one core on 12 cores is 15.2%), never zero when unmeasured")
        try check(rows[0].share == 1 && abs((rows[1].share ?? 0) - 96 / 182.4) < 0.0001 && rows[3].share == nil, "bars run against the busiest row")
        try check(PopoverProcessRow.cpuFigure(8) == ResourceFormat.decimal(8, digits: 0) + "%"
                  && PopoverProcessRow.cpuFigure(0.3) == ResourceFormat.decimal(0.3, digits: 1) + "%", "one decimal at most, none when it is zero")
        let noCores = readings(usage: usage(logical: nil), groups: groups).processes
        try check(noCores?.first?.cpu == PopoverReadings.unavailable && noCores?.first?.share == nil, "without the Mac's cores no share is invented")
        try check(readings(groups: nil).processes == nil, "no current sample, no rows")

        let editor = "/Applications/Editor.app/Contents/MacOS/Editor"
        let members = [FfiProcessInfo(pid: 3, name: "Editor", user: "me", isCurrentUser: true, parentPid: nil, startTime: 3, cpuPercent: 12, cpuMeasured: true,
                                      memoryBytes: 100, executablePath: editor, refusal: nil),
                       row(4, "claude", cpu: 300, memory: 900, parent: 3)]
        let inside = AppGroup(id: "editor", name: "Editor", bundlePath: "/Applications/Editor.app", members: members)
        let sessions = AgentSessions.make(members, workingDirectories: [4: "/Users/me/dev/a"])
        let split = readings(usage: usage(logical: 12), groups: [inside], sessions: sessions)
        try check(split.processes?.first?.cpu == PopoverProcessRow.cpuFigure(1) && split.sessions == 1,
                  "an agent in an editor's terminal counts under Agents, so the editor's row is the editor's own")
    }

    private static func theDiskWarnsOnlyOnAReadingAndNeverRed() throws {
        let full = readings(disk: disk(free: 18_000_000_000, total: 494_000_000_000), almostFull: true)
        try check(full.diskSeverity == .warning && full.diskFullWords == ResourceFormat.percent(476.0 / 494 * 100) + " full"
                  && full.alerts().all.map(\.condition) == [.disk] && full.alerts().worst == .warning,
                  "a nearly full disk is the warning tone (orange), never red, and is the popover's one warning")
        try check(readings(disk: disk(free: 40_000_000_000)).diskSeverity == .warning, "past the warning cut-off it warns before it is almost full")
        try check(readings(disk: disk(free: 400_000_000_000)).diskSeverity == .normal && readings(disk: disk(free: 400_000_000_000)).diskFullWords == nil,
                  "a disk with room warns nothing")
        try check(readings(disk: nil, almostFull: true).diskSeverity == .normal, "a missing reading is never a warning")
        try check(full.diskUsed == 476_000_000_000 && readings().diskUsed == nil, "used is total minus free, and unknown without a reading")
        let split = PopoverReadings(usage: nil, groups: nil, sessions: nil, disk: disk(free: 18_000_000_000, total: 494_000_000_000),
                                    diskAlmostFull: true, lastScan: nil, apps: 22_000_000_000, system: 28_000_000_000)
        try check(split.storage?.parts?.map(\.kind) == [.apps, .system, .files, .free], "once Apps and System are read the bar is Overview's four parts")
    }

    private static func cleanFigureIsOnlyAKeptScan() throws {
        let now = Date(timeIntervalSince1970: 0)
        try check(readings(scan: CleanLastScan(bytes: 24_000_000_000, isLowerBound: false, finishedAt: now)).cleanFigure == CleanCopy.bytes(24_000_000_000),
                  "a kept scan names its total")
        try check(readings(scan: CleanLastScan(bytes: 24_000_000_000, isLowerBound: true, finishedAt: now)).cleanFigure == CleanSizeMark.atLeast.write(CleanCopy.bytes(24_000_000_000)),
                  "a floor says so")
        try check(readings(scan: CleanLastScan(bytes: 0, isLowerBound: false, finishedAt: now)).cleanFigure == nil && readings().cleanFigure == nil,
                  "no scan, or nothing found, shows no figure")
    }

    private static func agentsBarIsTheTightestLimitUsed() throws {
        func window(_ label: String, _ left: Double) -> AgentLimitWindow { AgentLimitWindow(label: label, percentLeft: left, resetsIn: "2h") }
        let calm = PopoverReadings(usage: nil, groups: nil, sessions: [], disk: nil, diskAlmostFull: false, lastScan: nil,
                                   limits: [AgentLimitTile(tool: .claudeCode, windows: [window("5-hour", 64), window("Weekly", 28)])])
        try check(calm.tightestLimit?.window == "Weekly" && calm.lowLimit == nil && calm.severity(.agents) == .normal,
                  "the bar is the window with the least left; a limit with room warns nothing")
        let low = PopoverReadings(usage: nil, groups: nil, sessions: [], disk: nil, diskAlmostFull: false, lastScan: nil,
                                  limits: [AgentLimitTile(tool: .claudeCode, windows: [window("5-hour", 6), window("Weekly", 41)])])
        try check(low.lowLimit?.window == "5-hour" && low.severity(.agents) == .warning && low.diskSeverity == .normal,
                  "a window at 10% or less warns on Agents")
        try check(PopoverFrameModel(low).stripFirst && !PopoverFrameModel(calm).stripFirst,
                  "a warning outside the disk moves the strip above the Disk card; a calm Mac keeps the Disk card first")
        try check(readings().tightestLimit == nil, "no limits, an empty Agents bar")
    }

    private static func aPopoverRowOpensItsAppInTheWindow() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        state.apply(ResourceHistoryTests.snapshot(10, [row(1, "Safari", app: true), row(2, "daemon")], cpu: 10, used: 100))
        state.query = "zzz"
        guard let daemon = state.groups.first(where: { $0.name == "daemon" }) else { throw CheckFailure(message: "the daemon group") }
        state.openFromPopover(daemon.id)
        try check(state.screen == .cpu && state.query.isEmpty && state.listTab == .background && state.selectedGroup?.id == daemon.id,
                  "the row opens CPU on its tab, the search is cleared and the group is chosen")
        state.screen = .overview
        state.openFromPopover("gone")
        try check(state.screen == .cpu, "an app that left still opens CPU")
        try check(PopoverPage.allCases.map(\.screen) == [.cpu, .memory, .agents, .storage], "each card opens its page; Disk opens Storage")
        state.stop()
    }

    /// The popover no longer has a Battery page: opening it reads no process energy counter.
    private static func openingThePopoverReadsNoEnergy() async throws {
        let reads = EnergyReads()
        let state = AppState(processEngine: ScriptedProcessEngine())
        state.readEnergy = { reads.read() }
        let recorder = MachineRecorder(engine: QuietMachineEngine(),
                                       battery: { .reading(BatteryReading(percent: 60, state: .onBattery, minutes: 120)) })
        await recorder.sampleOnce()
        state.machine = recorder
        state.popoverOpen = true
        for _ in 0..<3 { _ = PopoverReadings(state: state, recorder: recorder) }
        try check(reads.count == 0, "opening and drawing the popover reads no energy")
        state.popoverOpen = false
        state.stop()
    }

    /// Menu bar v2 RC2: the seven items, their order, the two groups and the two command keys.
    private static func theRightClickMenuListsItsItemsInOrder() throws {
        try check(MenuBarMenuItem.allCases.map(\.title) == ["Open TinySift", "Smart Clean…", "Settings…", "Open at Login", "Check for Updates…",
                                                            "Report a Problem…", "Quit TinySift"], "the menu's items in order")
        try check(MenuBarMenuItem.allCases.filter(\.startsGroup) == [.settings, .quit], "separators before Settings… and Quit")
        try check(MenuBarMenuItem.settings.keyEquivalent == "," && MenuBarMenuItem.quit.keyEquivalent == "q"
                  && MenuBarMenuItem.allCases.filter { !$0.keyEquivalent.isEmpty }.count == 2, "⌘, and ⌘Q only")
    }

    private final class QuietMachineEngine: MachineEngine, @unchecked Sendable {
        func machineUsage() async -> FfiSystemUsage {
            FfiSystemUsage(cpuPercent: 10, cpuWarmingUp: false, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil,
                           memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil,
                           swapTotalBytes: nil, memoryPressure: nil)
        }
        func diskCapacity() async -> FfiDiskCapacity? { nil }
    }

    /// Counts the reads of the process energy counters, which only an open popover may cause.
    @MainActor private final class EnergyReads {
        var count = 0
        func read() -> EnergySnapshot {
            count += 1
            return EnergySnapshot(uptime: Double(count) * 100, wall: 2_000, readings: [:], unreadable: 0)
        }
    }

    /// Without a warning the glyph is a template image; with one it is drawn in colour (MB1). A mark placed outside its frame leaves a
    /// plain tile (or, before the tile, an empty item that still takes room), and a mark that does not cut out leaves nothing to tell it
    /// from a square.
    private static func theStatusItemGlyphDrawsAMark() throws {
        for warning in [false, true] {
            let image = MenuBarGlyph.image(warning: warning)
            let scale = 4
            let width = Int(image.size.width) * scale, height = Int(image.size.height) * scale
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                let context = NSGraphicsContext(bitmapImageRep: rep)
            else { throw CheckFailure(message: "no bitmap to draw the glyph in") }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
            NSGraphicsContext.restoreGraphicsState()
            var covered = 0
            for y in 0..<height { for x in 0..<width where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 { covered += 1 } }
            let share = Double(covered) / Double(width * height)
            let tile = warning ? 0.30 ... 0.60 : 0.50 ... 0.90
            try check(tile.contains(share), "the glyph (warning \(warning)) is a tile with the mark cut out, not blank or solid: \(share)")
            try check(image.isTemplate == !warning, "only the glyph without a warning is a template image (warning \(warning))")
        }
        // The warning glyph: an orange triangle beside a logo in the menu bar's colour for the appearance, light and dark.
        for (name, expectLight) in [(NSAppearance.Name.aqua, false), (.darkAqua, true)] {
            guard let appearance = NSAppearance(named: name) else { throw CheckFailure(message: "no \(name) appearance") }
            let image = MenuBarGlyph.image(warning: true, appearance: appearance)
            let scale = 4
            let width = Int(image.size.width) * scale, height = Int(image.size.height) * scale
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                let context = NSGraphicsContext(bitmapImageRep: rep)
            else { throw CheckFailure(message: "no bitmap to draw the warning glyph in") }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
            NSGraphicsContext.restoreGraphicsState()
            // A pixel of the tile left of its mark; a pixel of the triangle left of its exclamation mark, which is a hole.
            guard let logo = rep.colorAt(x: 2 * scale, y: height / 2)?.usingColorSpace(.sRGB),
                let triangle = rep.colorAt(x: (16 + 3 + 3) * scale, y: Int(Double(height) * 0.72))?.usingColorSpace(.sRGB)
            else { throw CheckFailure(message: "no pixel to read in the warning glyph") }
            let luminance = 0.2126 * logo.redComponent + 0.7152 * logo.greenComponent + 0.0722 * logo.blueComponent
            try check((luminance > 0.5) == expectLight, "the logo is drawn in the menu bar's text colour under \(name.rawValue): \(luminance)")
            try check(triangle.redComponent > 0.8 && triangle.blueComponent < 0.35 && triangle.redComponent > triangle.greenComponent,
                      "the triangle is system Orange under \(name.rawValue): \(triangle)")
        }
    }
}
