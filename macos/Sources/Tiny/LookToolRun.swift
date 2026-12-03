import Darwin
import Foundation

/// One run of a command-line tool for a reading. `output` and `exitStatus` block; `stop` ends a run that does not answer and
/// returns at once, because the timed-out caller waits for it.
protocol LookToolRun: AnyObject, Sendable {
    func start() throws
    /// What the tool wrote, once it closes its output.
    func output() -> Data
    func exitStatus() -> Int32
    func stop()
}

/// Waits for a tool's answer for at most `timeout`. A tool that does not answer by then is stopped and reads as no answer, so the caller's
/// reading clears and is tried again at its own interval; a non-zero exit is no answer too. The tool is stopped before the caller goes
/// on: resuming first let the caller run while the tool was still to be stopped. The blocking reads run on a utility queue,
/// never the main actor.
enum LookToolRunner {
    static func output(of run: any LookToolRun, timeout: TimeInterval) async -> Data? {
        do { try run.start() } catch { return nil }
        let answer = LookOnceAnswer()
        return await withCheckedContinuation { continuation in
            answer.wait(continuation)
            DispatchQueue.global(qos: .utility).async {
                let data = run.output()
                answer.give(run.exitStatus() == 0 ? data : nil)
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                // Taking the wait first drops a late answer; only then is the tool stopped and the caller resumed.
                guard let waiting = answer.take() else { return }
                run.stop()
                waiting.resume(returning: nil)
            }
        }
    }
}

/// The first of the tool's answer and the timeout resumes the wait; the other is dropped.
private final class LookOnceAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data?, Never>?

    func wait(_ continuation: CheckedContinuation<Data?, Never>) {
        lock.withLock { self.continuation = continuation }
    }

    /// The wait, for the one caller that gets to end it; nil once it has been taken.
    func take() -> CheckedContinuation<Data?, Never>? {
        lock.withLock {
            defer { continuation = nil }
            return continuation
        }
    }

    func give(_ data: Data?) { take()?.resume(returning: data) }
}

/// A real tool run: a fixed, minimal environment (the tool's own folders on `PATH`, nothing from the app's), no input, its errors dropped.
final class LookProcessRun: LookToolRun, @unchecked Sendable {
    private let process = Process()
    private let pipe = Pipe()

    static let environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
    /// How long a stopped tool gets to exit before it is killed.
    static let killGrace: TimeInterval = 1

    init(executable: String, arguments: [String]) {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = Self.environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
    }

    func start() throws { try process.run() }

    func output() -> Data { pipe.fileHandleForReading.readDataToEndOfFile() }

    func exitStatus() -> Int32 {
        process.waitUntilExit()
        return process.terminationStatus
    }

    func stop() {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + Self.killGrace) { [process] in
            if process.isRunning { kill(pid, SIGKILL) }
        }
    }
}
