#if TINY_SNAPSHOTS
import Foundation
import TinyEngine

/// The popovers over the app history (D372), all from fixture slots through the app's own rules: `board-cpu-moment`: the busiest moment of the
/// hour picked on CPU's chart. `board-memory-growth`: Memory's chart and what grew since its lowest. `board-battery-unplugged`: the charge and
/// the apps since the charger was pulled. Their switch is off in a release.
extension BoardFixture {
    private static let xcode = AppHistoryApp(id: "xcode", name: "Xcode", bundle: "/Applications/Xcode.app")
    private static let safari = AppHistoryApp(id: "safari", name: "Safari", bundle: "/Applications/Safari.app")
    private static let mail = AppHistoryApp(id: "mail", name: "Mail", bundle: "/System/Applications/Mail.app")
    private static let music = AppHistoryApp(id: "music", name: "Music", bundle: "/System/Applications/Music.app")
    private static let spotlight = AppHistoryApp(id: "mds", name: "mds_stores")
    private static let agent = AppHistoryApp(id: "s1", name: "Claude Code · tinysift", toolID: AgentTool.claudeCode.rawValue)
    private static let historyRunning: Set<String> = [xcode.id, safari.id, mail.id, music.id]

    private static func history(minutes: Int, _ slot: (Int) -> AppHistorySlot) -> AppHistoryRecord {
        AppHistoryRecord(minutes: (0...minutes).map(slot))
    }

    private static func historyDate(_ minute: Int, of minutes: Int) -> Date { now.addingTimeInterval(Double(minute - minutes) * 60) }

    static func cpuMomentPopover() -> BoardContent {
        var content = cpuPopover()
        var model = BoardCPUPopover(usage: popoverUsage(), sampling: false, line: hour, span: 3600, rows: [], waiting: nil)
        model.ranges = AppHistoryRanges(.hour, machine: 8 * 3600, week: 3 * AppHistoryRecord.day)
        let record = history(minutes: 60) { minute in
            AppHistorySlot(at: historyDate(minute, of: 60), span: 60, uses: [
                AppHistoryUse(app: xcode, cpu: 47.2), AppHistoryUse(app: agent, cpu: 14.6), AppHistoryUse(app: spotlight, cpu: 7.9),
                AppHistoryUse(app: safari, cpu: 3.1), AppHistoryUse(app: mail, cpu: 0.8),
            ])
        }
        if let peak = hour.highest {
            model.moment = AppHistoryMoment(peak, on: hour, range: .hour, record: record, current: 22, running: historyRunning, now: now)
        }
        content.shown = BoardShownPopover(tile: "cpu", content: .cpu(model), pointedRow: safari.id)
        return content
    }

    static func memoryGrowthPopover() -> BoardContent {
        var content = memoryPopover()
        let gib = Double(1 << 30), minutes = 420
        func grown(_ minute: Int) -> Double { Double(max(minute - 60, 0)) / Double(minutes - 60) }
        func bytes(_ gigabytes: Double) -> UInt64 { UInt64(gigabytes * gib) }
        let record = history(minutes: minutes) { minute in
            let part = grown(minute), dip = Double(max(60 - minute, 0)) / 60
            return AppHistorySlot(at: historyDate(minute, of: minutes), span: 60, memory: bytes(9.1 + 1.2 * dip + 4.1 * part), uses: [
                AppHistoryUse(app: safari, memory: bytes(1.4 + 3.1 * part)), AppHistoryUse(app: agent, memory: bytes(0.5 + 0.6 * part)),
                AppHistoryUse(app: xcode, memory: bytes(2.2 + 0.3 * part)), AppHistoryUse(app: mail, memory: bytes(0.4 + 0.05 * part)),
            ])
        }
        let samples = record.minutes.compactMap { slot in slot.memory.map { (at: slot.at, value: Double($0)) } }
        let span = Double(minutes) * 60
        var model = BoardMemoryPopover(usage: popoverUsage(), sampling: false, rows: [], waiting: nil)
        model.chart = BoardMemoryPopover.Chart(line: LookLine(runs: [samples], span: span, newest: now, ceiling: 18 * gib),
                                               axis: AppHistoryWords.axis(span: span, empty: false),
                                               ranges: AppHistoryRanges(.day, machine: span, week: span))
        model.growth = AppHistoryGrowth(record, range: .day, running: historyRunning, now: now)
        content.shown = BoardShownPopover(tile: "memory", content: .memory(model), pointedRow: safari.id)
        return content
    }

    static func batteryUnpluggedPopover() -> BoardContent {
        let minutes = 200
        let record = history(minutes: minutes) { minute in
            AppHistorySlot(at: historyDate(minute, of: minutes), span: 60, battery: 100 - Double(minute) * 0.11, onBattery: minute > 0, energy: 100, uses: [
                AppHistoryUse(app: xcode, energy: 41), AppHistoryUse(app: safari, energy: 22), AppHistoryUse(app: agent, energy: 14),
                AppHistoryUse(app: music, energy: 6), AppHistoryUse(app: spotlight, energy: 3),
            ])
        }
        let charge = AppHistoryCharge(record, percent: 78, running: historyRunning, now: now)
        var board = busy()
        board.shown = BoardShownPopover(tile: BoardMonitor.batteryID, content: .battery(BoardBatteryDetail(
            .reading(BatteryReading(percent: 78, state: .onBattery, minutes: 212)), drain: 11, line: charge?.line ?? .empty, span: Double(minutes) * 60,
            health: BatteryHealth(percent: 91, cycles: 412), apps: .collecting, charge: charge)), pointedRow: safari.id)
        return board
    }
}
#endif
