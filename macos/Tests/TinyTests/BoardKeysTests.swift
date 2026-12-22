import AppKit
import Foundation
import TinyEngine

/// Arrow keys between the board's tiles and Pressure's swap line (spec 2026-12-13-widget-board, D129).
@MainActor enum BoardKeysTests {
    static func run() async throws {
        try leftAndRightStayOnTheLine()
        try upAndDownTakeTheNearestLine()
        try aWrappedRowIsItsOwnLine()
        try noFocusStartsAtTheFirstTile()
        try aClickLeavesNoTintWhenFocusComesBack()
        try aKeyBringsTheTintBack()
        try theEventSaysWhatMovedFocus()
        try theLineNeedsTwoReadings()
        try theLineSpansFromTheFirstReading()
        try onlyPressureWithAWordDrawsTheLine()
        try await swapIsRecordedWithTheBoardAlone()
        print("PASS: 11 board key and swap line checks (left and right, up and down, a wrapped row, first focus, no tint after a click, the tint after a key, what moved focus, two readings, the line's span, the tile's graphic, swap recorded only with the board or RAM)")
    }

    /// Three lines as the board draws them: SYSTEM, TOOLS with APPS beside it or wrapped below it, AGENTS.
    private static func frames(wrapped: Bool) -> [String: CGRect] {
        func tile(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 100) -> CGRect { CGRect(x: x, y: y, width: width, height: 100) }
        let agents: CGFloat = wrapped ? 450 : 320
        return ["cpu": tile(100, 0), "memory": tile(210, 0), "pressure": tile(320, 0, 210), "disk": tile(540, 0, 430),
                "large": tile(60, 160), "projects": tile(170, 160, 210),
                "applications": wrapped ? tile(200, 290, 210) : tile(440, 160, 210),
                "claude": tile(150, agents, 210), "codex": tile(370, agents, 210)]
    }

    private static func move(_ from: String?, _ direction: BoardFocusMove.Direction, wrapped: Bool = false) -> String? {
        BoardFocusMove.target(from: from, direction, frames: frames(wrapped: wrapped))
    }

    private static func leftAndRightStayOnTheLine() throws {
        try check(move("cpu", .right) == "memory" && move("memory", .right) == "pressure", "right goes to the next tile")
        try check(move("disk", .left) == "pressure", "left goes to the one before")
        try check(move("projects", .right) == "applications" && move("applications", .left) == "projects", "TOOLS runs into APPS on one line")
        try check(move("cpu", .left) == nil && move("disk", .right) == nil, "a line's end goes nowhere")
    }

    private static func upAndDownTakeTheNearestLine() throws {
        try check(move("cpu", .down) == "large", "down takes the tile nearest sideways on the next line")
        try check(move("disk", .down) == "applications", "from the right end too")
        try check(move("large", .up) == "cpu" && move("codex", .up) == "applications", "up the same way")
        try check(move("projects", .down) == "claude", "and never skips a line")
        try check(move("memory", .up) == nil && move("claude", .down) == nil, "nothing above the first line or below the last")
    }

    private static func aWrappedRowIsItsOwnLine() throws {
        try check(move("projects", .right, wrapped: true) == nil, "APPS wrapped below is not on TOOLS' line")
        try check(move("projects", .down, wrapped: true) == "applications", "it is the line below")
        try check(move("applications", .down, wrapped: true) == "claude", "and AGENTS the one after")
    }

    private static func noFocusStartsAtTheFirstTile() throws {
        try check(move(nil, .down) == "cpu" && move("board-strips", .left) == "cpu", "the first tile of the first line")
        try check(move("a tile that left", .right) == "cpu", "a focused tile that is gone starts over")
        try check(BoardFocusMove.target(from: nil, .down, frames: [:]) == nil, "no tiles, nowhere")
    }

    private static func aClickLeavesNoTintWhenFocusComesBack() throws {
        var tile = ClickFocus()
        tile.clicked()
        tile.focusGained(by: .other)
        try check(tile.fromClick, "a click opened the popover, Esc or the window coming back returns the focus: no tint")
        var opened = ClickFocus()
        opened.keyPressed()
        opened.focusGained(by: .pointer)
        try check(opened.fromClick, "a click outside closes a popover Return opened: no tint either")
    }

    private static func aKeyBringsTheTintBack() throws {
        var tile = ClickFocus()
        try check(!tile.fromClick, "focus no click gave shows")
        tile.clicked()
        tile.focusGained(by: .navigationKey)
        try check(!tile.fromClick, "an arrow or Tab back to a tile clicked before shows")
        tile.clicked()
        tile.keyPressed()
        tile.focusGained(by: .other)
        try check(!tile.fromClick, "Return opens the popover and Esc closes it: the tile still shows where the keyboard is")
    }

    private static func theEventSaysWhatMovedFocus() throws {
        func key(_ code: UInt16) -> ClickFocus.Cause {
            .init(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                   characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
        }
        func mouse(_ type: NSEvent.EventType) -> ClickFocus.Cause {
            .init(NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                     eventNumber: 0, clickCount: 1, pressure: 1))
        }
        try check([48, 123, 124, 125, 126].allSatisfy { key($0) == .navigationKey }, "Tab and the arrows move focus")
        try check(key(53) == .other && key(36) == .other, "Esc and Return do not")
        try check(mouse(.leftMouseDown) == .pointer && mouse(.leftMouseUp) == .pointer, "a press and its release are the pointer")
        try check(mouse(.mouseMoved) == .other && ClickFocus.Cause(nil) == .other, "a moving pointer or no event says nothing")
    }

    private static func record(_ swap: [UInt64?]) -> MachineRecord {
        var record = MachineRecord()
        for (index, value) in swap.enumerated() {
            record.append(MachineSample(at: Date(timeIntervalSince1970: 1_797_000_000 + Double(index) * 10), cpu: nil, memoryUsed: nil, swapUsed: value))
        }
        return record
    }

    private static func theLineNeedsTwoReadings() throws {
        try check(MachineRecorder.swapLine(MachineRecord()).isEmpty, "no record, no line")
        try check(MachineRecorder.swapLine(record([5])).isEmpty, "one reading, no line")
        try check(MachineRecorder.swapLine(record([nil, nil, nil])).isEmpty, "readings without swap, no line")
    }

    private static func theLineSpansFromTheFirstReading() throws {
        let gib: UInt64 = 1 << 30
        let line = MachineRecorder.swapLine(record([nil, 0, 2 * gib, 4 * gib]))
        let points = line.runs.flatMap { $0 }
        try check(points.count == 3 && points.first?.x == 0 && points.last?.x == 1, "from the first reading of swap to the newest, over the whole width")
        try check(points.first?.y == 0 && abs((points.last?.y ?? 0) - 0.8) < 0.001, "zero on the floor, the peak under a quarter of room")
        let small = MachineRecorder.swapLine(record([0, 16 << 20]))
        try check((small.live?.y ?? 1) < 0.1, "a few megabytes stay low")
    }

    private static func onlyPressureWithAWordDrawsTheLine() throws {
        let line = MachineRecorder.swapLine(record([1 << 30, 2 << 30]))
        func usage(pressure: FfiMemoryPressure?) -> FfiSystemUsage {
            FfiSystemUsage(cpuPercent: 10, cpuWarmingUp: false, memoryUsedBytes: 8, memoryTotalBytes: 16,
                           memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil,
                           logicalCores: 8, loadAverage: nil, swapUsedBytes: 2 << 30, swapTotalBytes: 4 << 30, memoryPressure: pressure,
                           network: nil, networkWarmingUp: false)
        }
        let system = BoardSystem(usage: usage(pressure: .normal), capacity: nil, sampling: false, awaitsDisk: true, swap: line)
        try check(system.pressure.graphic == .line(line), "Pressure draws the line")
        try check([system.cpu, system.memory, system.disk].allSatisfy { $0.graphic != .line(line) }, "and no other tile")
        let unread = BoardSystem(usage: usage(pressure: nil), capacity: nil, sampling: false, awaitsDisk: true, swap: line)
        try check(unread.pressure.graphic == nil, "no line beside Unavailable")
        let none = BoardSystem(usage: usage(pressure: .normal), capacity: nil, sampling: false, awaitsDisk: true)
        try check(none.pressure.graphic == nil, "and none without readings, as in the menu bar popover")
    }

    private static func swapIsRecordedWithTheBoardAlone() async throws {
        func recorded(_ recordsSwap: Bool) async -> [UInt64?] {
            var clock = Date(timeIntervalSince1970: 1_797_000_000)
            let recorder = MachineRecorder(engine: SwapMachine(), now: { clock += 10; return clock }, battery: { .absent }, regions: [],
                                           recordsSwap: recordsSwap)
            for _ in 0..<2 { await recorder.sampleOnce() }
            return recorder.record.samples.map(\.swapUsed)
        }
        let on = await recorded(true), off = await recorded(false)
        try check(on == [7_000, 7_000], "with the board on, every sample carries swap, no RAM page needed (D129)")
        try check(off == [nil, nil], "with the board off and no RAM page, the sample stays as it was")
    }
}

private struct SwapMachine: MachineEngine {
    func machineUsage() async -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: 10, cpuWarmingUp: false, memoryUsedBytes: 8, memoryTotalBytes: 16,
                       memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil,
                       logicalCores: 8, loadAverage: nil, swapUsedBytes: 7_000, swapTotalBytes: 9_000, memoryPressure: nil,
                       network: nil, networkWarmingUp: false)
    }

    func diskCapacity() async -> FfiDiskCapacity? { nil }
}
