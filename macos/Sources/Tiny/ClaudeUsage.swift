import Foundation

/// Claude Code's limits as Anthropic's server reports them, the same figures Claude Code's own `/usage` shows. The status line
/// tap (`ClaudeLimitsTap`) only runs while Claude Code is open in a terminal, so its file stops moving as soon as the work goes
/// through another client (an SDK app, a desktop app); the server answers for every client of the account.
///
/// The request carries Claude Code's own sign-in token, read where Claude Code keeps it, and nothing else. The endpoint is not
/// documented: any answer this build cannot read is no reading, and the tap's figures stay in use.
enum ClaudeUsage {
    static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    /// Claude Code's Keychain item. Claude Code writes it with `/usr/bin/security`, so reading it through the same tool asks nothing.
    static let keychainService = "Claude Code-credentials"

    /// The access token in Claude Code's credentials, or `nil` when there is none or it has expired. Claude Code renews an expired
    /// token on its next run; TinySift never renews it, since a renewal would replace the token Claude Code holds.
    static func token(fromCredentials data: Data, now: Date) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let oauth = root["claudeAiOauth"] as? [String: Any],
            let token = oauth["accessToken"] as? String, !token.isEmpty
        else { return nil }
        if let expires = (oauth["expiresAt"] as? NSNumber)?.doubleValue, Date(timeIntervalSince1970: expires / 1000) <= now { return nil }
        return token
    }

    /// The 5-hour and weekly windows in the server's answer; `nil` when neither is there or the shape is not the expected one.
    static func reading(from data: Data, at now: Date) -> AgentLimitReading? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let windows = [(300, "five_hour"), (10080, "seven_day")].compactMap { minutes, key -> AgentLimitReading.Window? in
            guard let slot = root[key] as? [String: Any], let used = (slot["utilization"] as? NSNumber)?.doubleValue, used.isFinite,
                let text = slot["resets_at"] as? String, let resets = date(text)
            else { return nil }
            return AgentLimitReading.Window(minutes: minutes, usedPercent: min(max(used, 0), 100), resetsAt: resets)
        }
        return windows.isEmpty ? nil : AgentLimitReading(tool: .claudeCode, windows: windows, readAt: now)
    }

    /// `2026-12-11T16:00:00.097374+00:00`: the fraction has more digits than `ISO8601DateFormatter` reads, and a reset time needs none.
    static func date(_ text: String) -> Date? {
        let whole = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: whole)
    }

    /// The token from the Keychain item, or from `~/.claude/.credentials.json` where Claude Code keeps it without a Keychain.
    @Sendable static func storedToken(now: Date) -> String? {
        if let data = keychainCredentials(), let token = token(fromCredentials: data, now: now) { return token }
        let file = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/.credentials.json")
        return (try? Data(contentsOf: file)).flatMap { token(fromCredentials: $0, now: now) }
    }

    private static func keychainCredentials() -> Data? {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        child.arguments = ["find-generic-password", "-s", keychainService, "-w"]
        let output = Pipe()
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        guard (try? child.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        child.waitUntilExit()
        return child.terminationStatus == 0 && !data.isEmpty ? data : nil
    }

    /// No cookies, no cache and a short timeout; the agent names the app only, like the Clean total's request.
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.httpAdditionalHeaders = ["User-Agent": "TinySift"]
        return URLSession(configuration: configuration)
    }()

    static func request(token: String) -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        return request
    }
}

/// Asks the server at most once per `interval` and keeps the last answer in between, so the limit tiles' 30-second reads cost
/// nothing. A refused or failed request keeps the last answer, which ages on its card like any other reading.
actor ClaudeUsageClient {
    static let live = ClaudeUsageClient()

    /// Minutes, not seconds: a window is hours long, and the server limits how often one account asks.
    static let interval: TimeInterval = 180
    /// After `429 Too Many Requests`.
    static let backoff: TimeInterval = 900

    typealias Token = @Sendable (Date) -> String?
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let token: Token
    private let fetch: Fetch
    private var last: AgentLimitReading?
    private var nextAsk = Date.distantPast

    init(token: @escaping Token = { ClaudeUsage.storedToken(now: $0) },
         fetch: @escaping Fetch = { try await ClaudeUsage.session.data(for: $0) }) {
        self.token = token
        self.fetch = fetch
    }

    /// `asks` is the user's `Ask Anthropic for Claude Code limits` (Settings spec S11). Off, the client reads no token, sends nothing
    /// and forgets its last answer, so Claude's limit comes from the status-line step alone; the interval keeps counting, so turning
    /// the switch off and on never asks more than once per `interval`.
    func reading(at now: Date, asks: Bool = true) async -> AgentLimitReading? {
        guard asks else {
            last = nil
            return nil
        }
        guard now >= nextAsk else { return last }
        // Set before the request, so a second read arriving meanwhile returns the last answer instead of asking again.
        nextAsk = now.addingTimeInterval(Self.interval)
        guard let token = token(now) else { return last }
        guard let (data, response) = try? await fetch(ClaudeUsage.request(token: token)),
            let status = (response as? HTTPURLResponse)?.statusCode
        else { return last }
        if status == 429 { nextAsk = now.addingTimeInterval(Self.backoff) }
        if status == 200, let reading = ClaudeUsage.reading(from: data, at: now) { last = reading }
        return last
    }
}
