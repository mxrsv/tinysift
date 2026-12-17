import Foundation

/// Claude Code's limits from Anthropic's server, and Codex's archived logs. The answers are written by hand in the server's shape;
/// no check goes online or reads the Keychain.
@MainActor enum ClaudeUsageTests {
    static func run() async throws {
        try serverAnswerReadsTheTwoWindows()
        try tokenIsUsedOnlyWhileValid()
        try await clientAsksAtMostOncePerInterval()
        try await theSwitchOffSendsNothing()
        try serverFiguresReplaceTheOfferAndAStaleTap()
        try codexArchivedLogIsRead()
        print("PASS: 6 Claude server limit checks (answer, token, client interval, switch off sends nothing, tiles, Codex archive)")
    }

    private static let now = Date(timeIntervalSince1970: 1_796_550_000)

    nonisolated private static let answer = """
        {"five_hour":null,"seven_day":{"utilization":22.0,"utilization_precise":21.9,"resets_at":"2026-12-11T16:00:00.097374+00:00",\
        "limit_dollars":null},"seven_day_opus":null,"extra_usage":{"is_enabled":false},"limits":[{"kind":"weekly_all","percent":22}]}
        """

    private static func serverAnswerReadsTheTwoWindows() throws {
        let weekly = try require(ClaudeUsage.reading(from: Data(answer.utf8), at: now), "the weekly window reads")
        try check(weekly.tool == .claudeCode && weekly.windows.count == 1, "a null 5-hour window is left out, never drawn as 0%")
        try check(weekly.windows[0].minutes == 10080 && weekly.windows[0].usedPercent == 22, "weekly use as the server reports it")
        try check(weekly.windows[0].resetsAt == Date(timeIntervalSince1970: 1_797_004_800), "a reset time with a six-digit fraction reads")
        try check(weekly.readAt == now, "the reading's time is the answer's")
        let both = #"{"five_hour":{"utilization":8,"resets_at":"2026-12-06T16:00:00+00:00"},"seven_day":{"utilization":130,"resets_at":"2026-12-11T16:00:00Z"}}"#
        let two = try require(ClaudeUsage.reading(from: Data(both.utf8), at: now), "both windows")
        try check(two.windows.map(\.minutes) == [300, 10080], "shortest window first")
        try check(two.windows[1].usedPercent == 100, "use past the limit is drawn as the limit")
        try check(ClaudeUsage.reading(from: Data(#"{"five_hour":null,"seven_day":null}"#.utf8), at: now) == nil, "no window, no reading")
        try check(ClaudeUsage.reading(from: Data(#"{"seven_day":{"utilization":"x","resets_at":"soon"}}"#.utf8), at: now) == nil,
                  "a shape this build does not know is no reading")
        try check(ClaudeUsage.reading(from: Data("<html>".utf8), at: now) == nil, "not JSON")
    }

    private static func tokenIsUsedOnlyWhileValid() throws {
        func credentials(_ expires: Double?) -> Data {
            let field = expires.map { ",\"expiresAt\":\(Int64($0))" } ?? ""
            return Data("{\"claudeAiOauth\":{\"accessToken\":\"t0k\"\(field)},\"mcpOAuth\":{}}".utf8)
        }
        let later = (now.timeIntervalSince1970 + 3600) * 1000, earlier = (now.timeIntervalSince1970 - 1) * 1000
        try check(ClaudeUsage.token(fromCredentials: credentials(later), now: now) == "t0k", "a live token is used")
        try check(ClaudeUsage.token(fromCredentials: credentials(nil), now: now) == "t0k", "a token without an expiry is used")
        try check(ClaudeUsage.token(fromCredentials: credentials(earlier), now: now) == nil, "an expired token is left for Claude Code to renew")
        try check(ClaudeUsage.token(fromCredentials: Data("{}".utf8), now: now) == nil, "no sign-in, no token")
        let request = ClaudeUsage.request(token: "t0k")
        try check(request.value(forHTTPHeaderField: "Authorization") == "Bearer t0k" && request.url == ClaudeUsage.endpoint,
                  "the token goes only to the usage endpoint")
    }

    private final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var status = 200
        func add() { lock.withLock { value += 1 } }
        var count: Int { lock.withLock { value } }
    }

    private static func clientAsksAtMostOncePerInterval() async throws {
        let calls = Calls()
        let client = ClaudeUsageClient(token: { _ in "t0k" }, fetch: { request in
            calls.add()
            let response = HTTPURLResponse(url: request.url!, statusCode: calls.status, httpVersion: nil, headerFields: nil)!
            return (Data(answer.utf8), response)
        })
        let first = await client.reading(at: now, asks: true)
        try check(first?.windows.first?.usedPercent == 22 && calls.count == 1, "the first read asks")
        let soon = await client.reading(at: now.addingTimeInterval(30), asks: true)
        try check(soon == first && calls.count == 1, "a read inside the interval keeps the last answer")
        calls.status = 429
        let refused = await client.reading(at: now.addingTimeInterval(ClaudeUsageClient.interval), asks: true)
        try check(refused == first && calls.count == 2, "a refusal keeps the last answer")
        _ = await client.reading(at: now.addingTimeInterval(2 * ClaudeUsageClient.interval + 1), asks: true)
        try check(calls.count == 2, "after 429 the client waits longer than the interval")
        calls.status = 200
        let after = await client.reading(at: now.addingTimeInterval(ClaudeUsageClient.interval + ClaudeUsageClient.backoff), asks: true)
        try check(calls.count == 3 && after?.readAt == now.addingTimeInterval(ClaudeUsageClient.interval + ClaudeUsageClient.backoff),
                  "it asks again after the backoff")
        let signedOut = ClaudeUsageClient(token: { _ in nil }, fetch: { _ in calls.add(); throw URLError(.badURL) })
        let none = await signedOut.reading(at: now, asks: true)
        try check(none == nil && calls.count == 3, "without a token nothing is sent")
    }

    /// Settings spec S11, AC10: with `Ask Anthropic for Claude Code limits` off, no token is read and no request is sent, from the client
    /// and from the app's own limit read; the last answer is dropped, so Claude's limit comes from the status-line step alone.
    private static func theSwitchOffSendsNothing() async throws {
        let calls = Calls(), tokens = Calls()
        let fetch: ClaudeUsageClient.Fetch = { request in
            calls.add()
            return (Data(answer.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let client = ClaudeUsageClient(token: { _ in tokens.add(); return "t0k" }, fetch: fetch)
        let off = await client.reading(at: now, asks: false)
        try check(off == nil && calls.count == 0 && tokens.count == 0, "off: no token is read and nothing is sent")
        let on = await client.reading(at: now, asks: true)
        try check(on != nil && calls.count == 1, "on: it asks")
        let offAgain = await client.reading(at: now.addingTimeInterval(1), asks: false)
        try check(offAgain == nil && calls.count == 1, "off again: the last answer is dropped and nothing is sent")
        let back = await client.reading(at: now.addingTimeInterval(2), asks: true)
        try check(back == nil && calls.count == 1, "on again inside the interval: still one request per interval")
        try check(ClaudeUsageClient.interval == 180 && ClaudeServerAsk.note.contains("at most every 3 minutes"),
                  "the note's minutes are the client's interval")

        let name = "tinysift-claude-ask-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        try check(settings.asksClaudeServer, "S11 starts on")
        settings.asksClaudeServer = false
        let appCalls = Calls()
        // The app reads on the real clock, so this answer's window resets long after it.
        let live = #"{"five_hour":{"utilization":50.0,"resets_at":"2099-01-01T15:30:00+00:00"}}"#
        let appClient = ClaudeUsageClient(token: { _ in "t0k" }, fetch: { request in
            appCalls.add()
            return (Data(live.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        let state = AppState(cleanDefaults: defaults, limitReader: { AgentLimitReads(claudeSetup: .available(statusLine: true), tools: $0) },
                             claudeServer: appClient, settings: settings)
        await state.refreshLimits()
        try check(appCalls.count == 0 && state.agentLimits.claudeServer == nil, "the app sends nothing while the switch is off")
        settings.asksClaudeServer = true
        await state.refreshLimits()
        try check(appCalls.count == 1 && state.agentLimits.claudeServer != nil, "switched on, the app asks")
        // D128, D141: the Settings row is in every build, and Claude's limit tile only with the board on, so the released popover has none.
        let previous = WidgetBoardSwitch.override
        defer { WidgetBoardSwitch.override = previous }
        WidgetBoardSwitch.override = true
        let shown = state.boardLimits(now: Date(), locale: Locale(identifier: "en_GB"))
        try check(shown.first?.tool == .claudeCode && shown.first?.window == "5-hour" && shown.first?.percentLeft == 50
                    && shown.first?.resets != nil, "with the board on, Claude's limit is a tile with its reset: \(shown)")
        WidgetBoardSwitch.override = false
        try check(!state.boardLimits(now: Date()).contains { $0.tool == .claudeCode }, "with the board off, no Claude limit tile")
        func kept() -> [LimitWindowID] { state.statsFacts.limits.history.newest.map(\.id) }
        try check(kept() == [LimitWindowID(tool: .claudeCode, minutes: 300)], "the server's answer joins the history: \(kept())")
        settings.asksClaudeServer = false
        await state.refreshLimits()
        try check(appCalls.count == 1 && state.agentLimits.claudeServer == nil, "switched off, the server's figures leave the tiles")
        try check(kept().isEmpty, "and the history, which the menu bar's reading, the alerts and the run-out read")

        settings.asksClaudeServer = true
        let flipped = Calls()
        let slowClient = ClaudeUsageClient(token: { _ in "t0k" }, fetch: { request in
            flipped.add()
            await MainActor.run { settings.asksClaudeServer = false }
            return (Data(live.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        })
        let slow = AppState(cleanDefaults: defaults, limitReader: { AgentLimitReads(claudeSetup: .available(statusLine: true), tools: $0) },
                            claudeServer: slowClient, settings: settings)
        await slow.refreshLimits()
        try check(flipped.count == 1 && slow.agentLimits.claudeServer == nil, "switched off while the request was out, its answer is not shown")
    }

    private static func serverFiguresReplaceTheOfferAndAStaleTap() throws {
        let resets = now.addingTimeInterval(86_400)
        let server = AgentLimitReading(tool: .claudeCode, windows: [.init(minutes: 10080, usedPercent: 22, resetsAt: resets)], readAt: now)
        let staleTap = AgentLimitReading(tool: .claudeCode, windows: [.init(minutes: 10080, usedPercent: 6, resetsAt: resets)],
                                         readAt: now.addingTimeInterval(-86_400))
        func tile(_ setup: ClaudeLimitsSetup.State, tap: AgentLimitReading?, server: AgentLimitReading?) -> AgentLimitTile? {
            AgentLimitReads(claudeCode: tap.map { .reading($0) } ?? .noReading, claudeServer: server, claudeSetup: setup)
                .tiles(at: now).first { $0.tool == .claudeCode }
        }
        func used(_ tile: AgentLimitTile?) -> Double? {
            guard case .windows(let windows)? = tile?.content else { return nil }
            return 100 - windows[0].percentLeft
        }
        try check(used(tile(.installed, tap: staleTap, server: server)) == 22, "a tap a day old gives way to the server")
        let freshTap = AgentLimitReading(tool: .claudeCode, windows: [.init(minutes: 10080, usedPercent: 23, resetsAt: resets)],
                                         readAt: now.addingTimeInterval(10))
        try check(used(tile(.installed, tap: freshTap, server: server)) == 23, "a tap that wrote after the answer is newer")
        try check(tile(.installed, tap: nil, server: server)?.removable == true, "the tap can still be turned off")
        let offered = tile(.available(statusLine: true), tap: nil, server: server)
        try check(used(offered) == 22 && offered?.removable == false, "with server figures the tap is not offered")
        guard case .offer? = tile(.available(statusLine: true), tap: staleTap, server: nil)?.content else {
            throw CheckFailure(message: "without server figures the offer stays")
        }
        let reads = AgentLimitReads(claudeCode: .reading(staleTap), claudeServer: server)
        try check(reads.outcomes.first == .reading(server), "the attention rules and the history get the newest figures")
        try check(AgentLimitReads(claudeServer: server, tools: [.codex]).outcomes == [.noReading], "a tool switched off has no reading")
    }

    private static func codexArchivedLogIsRead() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-codex-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        func write(_ path: String, used: Int, modified: TimeInterval) throws {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let line = "{\"timestamp\":\"2026-12-06T10:07:46.273Z\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\","
                + "\"rate_limits\":{\"primary\":{\"used_percent\":\(used),\"window_minutes\":10080,\"resets_at\":1797500000}}}}"
            try Data(line.utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: modified)], ofItemAtPath: url.path)
        }
        let sessions = root.appendingPathComponent("sessions"), archive = root.appendingPathComponent("archived_sessions")
        try write("sessions/2026/12/05/rollout-a.jsonl", used: 5, modified: 1_000)
        try write("archived_sessions/rollout-2026-12-06T17-06-38-b.jsonl", used: 9, modified: 2_000)
        func used(_ outcome: AgentLimitOutcome) -> Double? {
            if case .reading(let reading) = outcome { return reading.windows.first?.usedPercent }
            return nil
        }
        try check(used(CodexLimits.latest(in: sessions)) == 5, "without the archive only the live log is seen")
        try check(used(CodexLimits.latest(in: sessions, archive: archive)) == 9, "a session archived after its last reply is newer")
        try check(CodexLimits.recentReadings(in: sessions, archive: archive).first?.windows.first?.usedPercent == 9, "the history reads it too")
        try check(used(CodexLimits.latest(in: root.appendingPathComponent("none"), archive: archive)) == 9, "an archive alone is enough")
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }
}
