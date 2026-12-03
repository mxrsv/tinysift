import Foundation

/// `Needs attention` (stats pages BL7, SP8, SP25): each rule, the order worst first, a hot Mac first, `fair` silent, at most three
/// lines, and nothing at all when nothing needs attention.
enum AttentionRulesTests {
    static func run() throws {
        try nothingToReportHasNoLines()
        try eachRuleSaysWhatAndWhereToGo()
        try aHotMacComesFirstAndFairSaysNothing()
        try worstComesFirstAndThreeAtMost()
        try streaksAndLimitsNeedTheirThresholds()
        print("PASS: 5 attention checks (empty, each rule, hot first and fair silent, order and cap, thresholds)")
    }

    private static func streak(_ name: String, minutes: Double, session: Bool = false) -> OverCoreStreak {
        OverCoreStreak(subject: session ? .session("s:\(name)", .claudeCode) : .group("g:\(name)"), name: name, seconds: minutes * 60)
    }

    private static func nothingToReportHasNoLines() throws {
        try check(AttentionRules.lines(AttentionInputs()).isEmpty, "a calm Mac has no lines, so the block is gone")
    }

    private static func eachRuleSaysWhatAndWhereToGo() throws {
        let cpu = AttentionRules.lines(AttentionInputs(cpu: .critical))
        try check(cpu == [AttentionLine(mark: .severity(.critical), subject: "CPU", fact: "Maxed out", action: .openCPU)], "CPU opens CPU")
        try check(AttentionRules.lines(AttentionInputs(memory: .warning)).first?.action == .openRAM, "memory opens RAM")
        let disk = AttentionRules.lines(AttentionInputs(disk: .warning))
        try check(disk.first?.action == .findSpace && disk.first?.action.title == "Find space", "a filling disk offers Find space")
        let limit = AttentionRules.lines(AttentionInputs(limits: [AttentionLimit(tool: .claudeCode, window: "5-hour", percentLeft: 7, resets: "14:30")]))
        try check(limit.first?.subject == "Claude Code 5-hour limit" && limit.first?.fact == "7% left · resets 14:30", "a limit names its window")
        try check(limit.first?.factIsAlarm == true && limit.first?.action == .limits, "in red, with Limits")
        let session = AttentionRules.lines(AttentionInputs(streaks: [streak("tinysift (2)", minutes: 6, session: true)]))
        try check(session.first?.spoken == "tinysift (2) over one core for 6 min", "a session above one core, as the mock words it")
        try check(session.first?.action == .openSession("s:tinysift (2)") && session.first?.mark == .tool(.claudeCode), "it opens Agents")
        let app = AttentionRules.lines(AttentionInputs(streaks: [streak("Xcode", minutes: 8)]))
        try check(app.first?.action == .openGroup("g:Xcode") && app.first?.action.title == "Open", "an app opens its page")
    }

    private static func aHotMacComesFirstAndFairSaysNothing() throws {
        try check(AttentionRules.lines(AttentionInputs(thermal: .fair)).isEmpty, "fair says nothing")
        let hot = AttentionRules.lines(AttentionInputs(cpu: .critical, thermal: .serious,
                                                       limits: [AttentionLimit(tool: .codex, window: "Weekly", percentLeft: 2)]))
        try check(hot.first == AttentionLine(mark: .hot, subject: "Your Mac is hot", fact: "and slowing down", action: .openCPU),
                  "a hot Mac ranks first and opens CPU")
        try check(AttentionRules.lines(AttentionInputs(thermal: .critical)).count == 1, "critical too")
        try check(ThermalLevel(.serious) == .serious && ThermalLevel(.fair) < .serious, "the system's state maps in order")
    }

    private static func worstComesFirstAndThreeAtMost() throws {
        let inputs = AttentionInputs(cpu: .warning, memory: .critical, disk: .normal, thermal: .nominal,
                                     limits: [AttentionLimit(tool: .codex, window: "Weekly", percentLeft: 9),
                                              AttentionLimit(tool: .claudeCode, window: "5-hour", percentLeft: 3)],
                                     streaks: [streak("Xcode", minutes: 8)])
        let lines = AttentionRules.lines(inputs)
        try check(lines.count == AttentionRules.maximumLines, "at most three lines")
        try check(lines.map(\.subject) == ["Memory", "Claude Code 5-hour limit", "Codex Weekly limit"],
                  "critical readings, then limits fewest left first; a warning and a streak fall off")
        let calmer = AttentionRules.lines(AttentionInputs(cpu: .warning, streaks: [streak("short", minutes: 5), streak("long", minutes: 12)]))
        try check(calmer.map(\.subject) == ["CPU", "long", "short"], "a warning before streaks, the longest streak first")
    }

    private static func streaksAndLimitsNeedTheirThresholds() throws {
        try check(AttentionRules.lines(AttentionInputs(streaks: [streak("brief", minutes: 4.9)])).isEmpty, "under five minutes is no streak")
        try check(AttentionRules.lines(AttentionInputs(limits: [AttentionLimit(tool: .codex, window: "Weekly", percentLeft: 10.5)])).isEmpty,
                  "a limit above 10% left is not nearly spent")
        try check(AttentionRules.lines(AttentionInputs(limits: [AttentionLimit(tool: .codex, window: "Weekly", percentLeft: 10)])).count == 1,
                  "10% left counts")
    }
}
