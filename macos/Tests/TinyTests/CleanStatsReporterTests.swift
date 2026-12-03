import Foundation

private actor SentRequests {
    private(set) var requests: [URLRequest] = []
    func record(_ request: URLRequest) { requests.append(request) }
}

/// The total cleaned on tinysift.app: what a run sends, and when nothing is sent. The network is a fake; nothing leaves the Mac.
@MainActor enum CleanStatsReporterTests {
    static func run() async throws {
        try await releaseBuildSendsOnlyTheFreedBytes()
        try await nothingIsSentOutsideAReleaseOrWithTheSwitchOff()
        try settingDefaultsOnAndSurvivesReset()
        print("PASS: 3 cleaned-total checks (a release sends only the freed bytes, capped at what the site takes, nothing from other builds, the switch, zero or an upper bound, the setting is on and reset leaves it)")
    }

    private static func reporter(bundleID: String?, isOn: Bool = true, log: SentRequests) -> CleanStatsReporter {
        CleanStatsReporter(bundleID: bundleID, isOn: { isOn }, send: { request in
            await log.record(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: nil, headerFields: nil)!
            return (Data(), response)
        })
    }

    private static func releaseBuildSendsOnlyTheFreedBytes() async throws {
        let log = SentRequests()
        await reporter(bundleID: CleanStatsReporter.releaseBundleID, log: log)
            .report(freedBytes: 1_234_567_890, isUpperBound: false)?.value
        let sent = await log.requests
        guard let request = sent.first, sent.count == 1, let body = request.httpBody else {
            throw CheckFailure(message: "a release build sends one request after a run")
        }
        try check(request.url == URL(string: "https://tinysift.app/api/clean-stats") && request.httpMethod == "POST"
                  && request.value(forHTTPHeaderField: "Content-Type") == "application/json"
                  && request.value(forHTTPHeaderField: "User-Agent") == "TinySift", "it posts JSON to the site's clean-stats route, naming no version")
        let json = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        try check(json?.count == 1 && (json?["bytes"] as? NSNumber)?.uint64Value == 1_234_567_890,
                  "the body is the freed bytes and nothing else")
        let huge = reporter(bundleID: CleanStatsReporter.releaseBundleID, log: log).request(freedBytes: 750_000_000_000, isUpperBound: false)
        let capped = try JSONSerialization.jsonObject(with: huge?.httpBody ?? Data()) as? [String: Any]
        try check((capped?["bytes"] as? NSNumber)?.uint64Value == CleanStatsReporter.maxReportBytes,
                  "a run above what the site takes sends the most it takes, never more than was freed")
    }

    private static func nothingIsSentOutsideAReleaseOrWithTheSwitchOff() async throws {
        let log = SentRequests()
        let release = CleanStatsReporter.releaseBundleID
        let cases: [(String?, Bool, UInt64, Bool, String)] = [
            ("com.mxrsv.tiny.dev", true, 5_000_000_000, false, "a development build"),
            (nil, true, 5_000_000_000, false, "a build without a bundle ID"),
            (release, false, 5_000_000_000, false, "the switch off"),
            (release, true, 0, false, "a run that freed nothing"),
            (release, true, 5_000_000_000, true, "a figure that is only an upper bound"),
        ]
        for (bundleID, isOn, bytes, upperBound, name) in cases {
            let task = reporter(bundleID: bundleID, isOn: isOn, log: log).report(freedBytes: bytes, isUpperBound: upperBound)
            try check(task == nil, "\(name) sends nothing")
        }
        let sent = await log.requests
        try check(sent.isEmpty, "no request reached the network")
    }

    private static func settingDefaultsOnAndSurvivesReset() throws {
        let suite = "tinysift-cleaned-total-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        try check(settings.addsToCleanedTotal, "on by default")
        settings.addsToCleanedTotal = false
        try check(!AppSettings(defaults: defaults).addsToCleanedTotal, "a second store reads it off")
        settings.reset()
        try check(!settings.addsToCleanedTotal, "Reset all settings leaves the person's choice")
    }
}
