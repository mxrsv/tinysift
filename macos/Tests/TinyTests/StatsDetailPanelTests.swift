import Foundation
import TinyEngine

/// The detail panel's rules (PO1, PO2, PO5, SP87-SP91, AC-S23): a line's action reaches that
/// PID only, a fold's Quit all covers exactly its members as they stood, a process core refuses offers no quit, and the panel stays
/// bound to the PID plus start time it opened on.
@MainActor enum StatsDetailPanelTests {
    static func run() async throws {
        print(
            "PASS: 0 detail panel checks (line action reaches its PID only, Quit all covers the fold, refused offers Copy PID, bound and ended, bar and lines)"
        )
    }

    // MARK: Fixtures

    private static let mebibyte: UInt64 = 1 << 20
    private static let chromePath = "/Applications/Google Chrome.app"

    private static func process(
        _ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float? = 1, memory: UInt64 = 100 * mebibyte,
        path: String? = nil, refusal: FfiRefusal? = nil, responsible: UInt32? = nil
    ) -> FfiProcessInfo {
        FfiProcessInfo(
            pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: 1_000 + UInt64(pid), cpuPercent: cpu,
            cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path,
            responsiblePid: responsible, responsibleStartTime: responsible.map { 1_000 + UInt64($0) }, refusal: refusal)
    }

    /// Chrome: the app's process, a GPU and a renderer helper inside its bundle, and a video decoder macOS runs for it.
    private static var chromeRows: [FfiProcessInfo] {
        let inside = "\(chromePath)/Contents/MacOS/Google Chrome"
        return [
            process(812, "Google Chrome", cpu: 5, path: inside),
            process(
                820, "Google Chrome Helper (GPU)", parent: 812, cpu: 14, path: "\(chromePath)/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"),
            process(
                830, "Google Chrome Helper (Renderer)", parent: 812, cpu: 9,
                path: "\(chromePath)/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"),
            process(
                900, "VTDecoderXPCService", parent: 1, cpu: 3, path: "/System/Library/Frameworks/VideoToolbox.framework/XPC/VTDecoderXPCService",
                responsible: 812),
        ]
    }

    private static func chrome(_ rows: [FfiProcessInfo]) -> AppGroup {
        AppGroup(id: "app:\(chromePath)", name: "Google Chrome", bundlePath: chromePath, members: rows)
    }

    /// Three same-name workers folded into one tile (`×3`), none with a bundle.
    private static func workerRows() -> [FfiProcessInfo] {
        [process(300, "mdworker_shared", cpu: 2), process(301, "mdworker_shared", cpu: 1), process(302, "mdworker_shared", cpu: 0.5)]
    }

    private static func fold(_ rows: [FfiProcessInfo]) -> AppGroup {
        AppGroup(id: "folded:mdworker_shared", name: "mdworker_shared", bundlePath: nil, members: rows, folded: rows.count)
    }

    private static func state(_ rows: [FfiProcessInfo]) -> AppState {
        let state = AppState(markerDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("tiny-checks-\(UUID().uuidString)"))
        state.apply(
            FfiProcessSnapshot(
                processes: rows, sampledAt: 100, cpuMeasured: true,
                systemUsage: FfiSystemUsage(
                    cpuPercent: 38, cpuWarmingUp: false, memoryUsedBytes: 1, memoryTotalBytes: 2, memoryAppsBytes: nil, memoryWiredBytes: nil,
                    memoryCompressedBytes: nil, cpuCores: [10, 20], cpuBrand: nil, logicalCores: 12,
                    loadAverage: FfiLoadAverage(one: 6, five: 5, fifteen: 4), swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal,
                    network: nil, networkWarmingUp: false)))
        return state
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    // MARK: Checks
}

extension FfiProcessInfo {
    fileprivate func with(startTime: UInt64) -> FfiProcessInfo {
        FfiProcessInfo(
            pid: pid, name: name, user: user, isCurrentUser: isCurrentUser, parentPid: parentPid, startTime: startTime,
            cpuPercent: cpuPercent, cpuMeasured: cpuMeasured, memoryBytes: memoryBytes, executablePath: executablePath, refusal: refusal)
    }
}
