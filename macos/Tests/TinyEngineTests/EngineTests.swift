import Foundation
@testable import TinyEngine

struct EngineTests {
    static func run() async throws {
        try await liveProcessLifecycleAndWarmup()
        try await wrongStartTimeIsRejected()
        try postProbeIdentityIsRevalidated()
        try await terminateOwnedChild()
        try await liveMachineUsageAndWorkingDirectory()
        print("PASS: 5 engine checks (live lifecycle, identity, post-probe revalidation rule, real terminate, machine usage and working directory)")
    }

    private static func liveProcessLifecycleAndWarmup() async throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        defer { if child.isRunning { child.terminate(); child.waitUntilExit() } }
        let engine = Engine()
        let first = try await engine.list()
        try check(!first.cpuMeasured, "first CPU sample unmeasured")
        try check(first.systemUsage.cpuPercent == nil && first.systemUsage.cpuWarmingUp, "system CPU warmup explicit")
        try check((first.systemUsage.memoryTotalBytes ?? 0) > 0, "system RAM total measured")
        try check((first.systemUsage.memoryUsedBytes ?? UInt64.max) <= (first.systemUsage.memoryTotalBytes ?? 0), "system used RAM bounded")
        try check(first.processes.allSatisfy { $0.cpuPercent == nil }, "no fake zero CPU during warmup")
        guard let spawned = first.processes.first(where: { $0.pid == UInt32(child.processIdentifier) }) else {
            throw CheckFailure(message: "owned child must appear")
        }
        try check(spawned.name == "sleep" && spawned.isCurrentUser, "owned child identity")
        let detail = try await engine.detail(spawned.identity)
        try check(detail.process.identity == spawned.identity, "detail identity")
        try check(detail.ports != nil || detail.portsError != nil, "ports have value or explicit failure")
        let measured = try await engine.list()
        try check(measured.systemUsage.cpuPercent.map { (0...100).contains($0) } == true, "whole-machine CPU 0...100 measured")
        try check(!measured.systemUsage.cpuWarmingUp, "system warmup completed")
        let sampled = measured.processes.first { $0.identity == spawned.identity }
        try check(sampled?.cpuMeasured == true && sampled?.cpuPercent != nil, "third spaced sample measured")
        child.terminate()
        child.waitUntilExit()
        let after = try await engine.list()
        try check(!after.processes.contains { $0.identity == spawned.identity }, "exited child removed")
        do {
            _ = try await engine.detail(spawned.identity)
            throw CheckFailure(message: "exited detail must throw")
        } catch is FfiError {
            // The process disappeared, not an empty successful detail.
        }
    }

    private static func liveMachineUsageAndWorkingDirectory() async throws {
        let engine = Engine()
        let first = await engine.machineUsage()
        try check(first.cpuWarmingUp && first.cpuPercent == nil, "the first machine reading is warming up, not zero")
        try check((first.memoryTotalBytes ?? 0) > 0, "machine reading carries total RAM")
        let split = [first.memoryAppsBytes, first.memoryWiredBytes, first.memoryCompressedBytes]
        try check(split.allSatisfy { $0 != nil } && split.compactMap { $0 }.reduce(0, +) == first.memoryUsedBytes,
                  "apps, wired and compressed memory add up to the used figure")
        try await Task.sleep(for: .milliseconds(300))
        let next = await engine.machineUsage()
        try check(next.cpuPercent.map { (0...100).contains($0) } == true, "the next machine reading measures CPU")
        let own = UInt32(ProcessInfo.processInfo.processIdentifier)
        let folders = await engine.workingDirectories([own, UInt32.max])
        let expected = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).resolvingSymlinksInPath().path
        try check(folders[own].map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == expected, "own working directory is read")
        try check(folders[UInt32.max] == nil, "an unreadable process has no entry, not an empty path")
    }

    private static func wrongStartTimeIsRejected() async throws {
        let engine = Engine()
        let list = try await engine.list()
        guard let own = list.processes.first(where: { $0.pid == UInt32(ProcessInfo.processInfo.processIdentifier) }) else {
            throw CheckFailure(message: "own process must appear")
        }
        let wrong = ProcessIdentity(pid: own.pid, startTime: own.startTime + 1)
        do {
            _ = try await engine.detail(wrong)
            throw CheckFailure(message: "reused PID identity must throw")
        } catch is EngineError {
            // Expected identity mismatch.
        }
        let folders = await engine.workingDirectories(of: [own.identity])
        try check(folders[own.pid] != nil, "a process still running keeps its folder")
        let reused = await engine.workingDirectories(of: [wrong])
        try check(reused.isEmpty, "a reused PID names no folder")
    }

    /// Signals only a child spawned here. SIGTERM is ignored and survives `exec`,
    /// so graceful reports StillRunning, and force is a separate call that core sends
    /// even while a graceful one is still settling.
    private static func terminateOwnedChild() async throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sh")
        child.arguments = ["-c", "trap '' TERM; exec /bin/sleep 30"]
        try child.run()
        defer { if child.isRunning { kill(child.processIdentifier, SIGKILL); child.waitUntilExit() } }
        let engine = Engine()
        var spawned: FfiProcessInfo?
        for _ in 0..<20 where spawned == nil {
            spawned = try await engine.list().processes.first { $0.pid == UInt32(child.processIdentifier) && $0.name == "sleep" }
        }
        guard let spawned else { throw CheckFailure(message: "owned child must appear after exec") }
        let target = FfiTerminateTarget(spawned)
        var reused = target
        reused.startTime += 5
        let changed = try await engine.terminate(reused, kind: .force)
        try check(changed == .identityChanged, "reused PID identity is not signalled")
        let first = try await engine.terminate(target, kind: .graceful)
        try check(first == .stillRunning && child.isRunning, "ignored SIGTERM reported as still running")
        async let settling = engine.terminate(target, kind: .graceful)
        try await Task.sleep(for: .milliseconds(400))
        let forced = try await engine.terminate(target, kind: .force)
        try check(forced == .exited, "force quit is sent while a graceful one settles, not refused as busy")
        let second = try await settling
        try check(second == .exited, "the settling graceful call sees the forced exit")
        child.waitUntilExit()
        let again = try await engine.terminate(target, kind: .graceful)
        try check(again == .alreadyExited, "exited target reported")
        let own = FfiTerminateTarget(pid: UInt32(ProcessInfo.processInfo.processIdentifier), startTime: 0, name: "x", executablePath: nil)
        let refused = try await engine.terminate(own, kind: .graceful)
        try check(refused == .refused(reason: .ownProcess), "own process refused")
    }

    /// The rule `detail()` applies after its probe; `detail()` itself is driven only by the live checks above.
    private static func postProbeIdentityIsRevalidated() throws {
        let row = process(memory: 4096, cpu: 0)
        let matching = FfiProcessSnapshot(processes: [row], sampledAt: 100, cpuMeasured: true, systemUsage: FfiSystemUsage(cpuPercent: nil, cpuWarmingUp: true, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: nil))
        try Engine.requireCurrent(row.identity, in: matching)
        for snapshot in [FfiProcessSnapshot(processes: [], sampledAt: 100, cpuMeasured: true, systemUsage: FfiSystemUsage(cpuPercent: nil, cpuWarmingUp: true, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: nil)), matching] {
            let expected = snapshot.processes.isEmpty ? row.identity :
                ProcessIdentity(pid: row.pid, startTime: row.startTime + 1)
            do {
                try Engine.requireCurrent(expected, in: snapshot)
                throw CheckFailure(message: "post-probe exit/PID reuse must fail")
            } catch is EngineError {
                // Probe result must not survive loss of its process identity.
            }
        }
    }

    private static func process(memory: UInt64?, cpu: Float?) -> FfiProcessInfo {
        FfiProcessInfo(pid: 1, name: "fixture", user: nil, isCurrentUser: false,
            parentPid: nil, startTime: 10, cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: nil, refusal: nil)
    }
}

struct CheckFailure: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw CheckFailure(message: message) }
}

/// `value`, or a failure that says `message`.
func require<T>(_ value: T?, _ message: String) throws -> T {
    guard let value else { throw CheckFailure(message: message) }
    return value
}

/// `value`, or a failure that says what was expected.
func unwrap<T>(_ value: T?, _ what: String) throws -> T {
    try require(value, "expected \(what)")
}
