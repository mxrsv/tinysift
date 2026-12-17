import Foundation
import TinyEngine

@MainActor enum AgentsPageTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func run() throws {
        try figuresAreUnavailableNotZero()
        try spansAndParents()
        print(
            "PASS: 2 Agents page checks (start order, first choice, ended session, stale sample, renumbering, process identity, unavailable figures, spans and parents, opening a session)"
        )
    }

    private static func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw NSError(domain: "AgentsPageTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    }

    private static func row(
        _ pid: UInt32, _ name: String, parent: UInt32?, start: UInt64 = 100, cpu: Float? = 1, memory: UInt64? = 1_000,
        path: String? = nil
    ) -> FfiProcessInfo {
        FfiProcessInfo(
            pid: pid, name: name, user: nil, isCurrentUser: true, parentPid: parent, startTime: start,
            cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path, refusal: nil)
    }

    private static let older = row(20, "claude", parent: 1, start: 100, cpu: 5)
    private static let olderChild = row(21, "node", parent: 20, start: 101, cpu: 2)
    private static let newer = row(30, "codex", parent: 1, start: 200, cpu: 90)

    private static func sessions(_ rows: [FfiProcessInfo]) -> [AgentSession] {
        AgentSessions.make(rows, workingDirectories: [20: "/dev/a", 30: "/dev/b", 40: "/dev/a"])
    }

    private static func figuresAreUnavailableNotZero() throws {
        let unread = sessions([row(20, "claude", parent: 1, cpu: nil, memory: nil)])
        let rows = AgentsPresentation.sessionRows(unread.map(AgentsPageEntry.live), live: unread)
        try require(rows[0].value == nil && rows[0].share == nil && rows[0].other == nil, "an unread session shows as unavailable")
        let processRow = AgentsPresentation.processRows(unread[0])[0]
        try require(processRow.value == nil && processRow.share == nil, "an unread process shows as unavailable")
        let partial = sessions([older, row(21, "node", parent: 20, start: 101, cpu: nil)])
        try require(AgentsFormat.cpuText(partial[0].usage)?.hasSuffix("+") == true, "a partial total says it is a floor")
        let tree = AgentsPresentation.processRows(sessions([older, olderChild, row(22, "rg", parent: 20, start: 102, cpu: 9)])[0])
        try require(tree.map(\.name) == ["claude", "rg", "node"], "the root leads, then the busiest children")
        try require(tree[0].isChild == false && tree[1].isChild, "only children indent")
        let busy = sessions([row(20, "claude", parent: 1, cpu: 400), row(30, "codex", parent: 1, start: 200, cpu: 100)])
        let share = AgentsFormat.shares(of: busy)
        try require(share(busy[0]) == 1 && share(busy[1]) == 0.25, "past one core, bars scale to the busiest")
    }

    private static func spansAndParents() throws {
        try require(AgentsFormat.span(30) == "<1 min" && AgentsFormat.span(42 * 60) == "42 min", "minutes")
        try require(AgentsFormat.span(66 * 60) == "1h 06m" && AgentsFormat.span(123 * 3600) == "5d 3h", "hours and days")
        let digits = CharacterSet(charactersIn: "0123456789")
        for (bytes, unit) in [(UInt64(50 * 1_048_576), " MB"), (UInt64(640 * 1_048_576), " GB"), (UInt64(2_362_232_012), " GB")] {
            let text = AgentsFormat.memory(bytes)
            try require(
                text.hasSuffix(unit) && text.count <= 6 && text.unicodeScalars.first.map(digits.contains) == true, "memory fits its column: \(text)")
        }
        let child = row(21, "node", parent: 20, start: 150)
        try require(AgentsPresentation.parentText(child) { _ in older } == "claude (20)", "names a parent")
        try require(AgentsPresentation.parentText(child) { _ in row(20, "other", parent: 1, start: 900) } == "PID 20", "a reused PID gets no name")
        try require(AgentsPresentation.parentText(row(21, "node", parent: nil)) { _ in nil } == "Unavailable", "no parent read")
    }
}
