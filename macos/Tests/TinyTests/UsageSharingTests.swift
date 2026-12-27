import Foundation
import TinyEngine

private actor SiteStub {
    private(set) var signals: [String] = []
    private(set) var requests: [URLRequest] = []
    var status = 204

    func answer(_ status: Int) { self.status = status }

    func take(_ request: URLRequest) -> Int {
        requests.append(request)
        let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }
        signals.append(body?["signal"] ?? "unreadable")
        return status
    }
}

/// Anonymous usage: which signals go out and when, what a request holds, and the onboarding card that asks. The network is a fake; nothing
/// leaves the Mac.
@MainActor enum UsageSharingTests {
    static func run() async throws {
        try await aRequestIsOneSignal()
        try await nothingIsKeptOrSentWhileOffOrOutsideARelease()
        try await eachSignalGoesOnce()
        try await weeksAndMonthsFollowTheCalendar()
        try await aFailureWaitsAndOffDropsIt()
        try settingIsOffAndSurvivesReset()
        try await theCardAsks()
        try await onlyThePersonsOwnWorkCounts()
        print("PASS: 8 usage-sharing checks (a request holds one signal; nothing while off or outside a release; each once; weeks 2 and 5, a new month; a failure waits an hour and off drops it; off by default and reset leaves it; the onboarding card; a scheduled scan does not count)")
    }

    private nonisolated static let start = Date(timeIntervalSince1970: 1_798_800_000)  // 2027-01-01 10:40 UTC
    private nonisolated static let day: TimeInterval = 86_400

    private final class Clock { var now = UsageSharingTests.start }
    private final class Switch { var on = true }

    @MainActor private struct Rig {
        let usage: UsageSharing
        let site = SiteStub()
        let clock = Clock()
        let isOn = Switch()
        let defaults: UserDefaults
        let suite: String

        init(bundleID: String? = CleanStatsReporter.releaseBundleID) {
            suite = "tinysift-usage-" + UUID().uuidString
            defaults = UserDefaults(suiteName: suite)!
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            let site = self.site
            let clock = self.clock
            let isOn = self.isOn
            usage = UsageSharing(bundleID: bundleID, defaults: defaults, isOn: { isOn.on }, now: { clock.now }, calendar: calendar, send: { request in
                let status = await site.take(request)
                return (Data(), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
            })
        }

        func cleanup() { defaults.removePersistentDomain(forName: suite) }
    }

    private static func aRequestIsOneSignal() async throws {
        let rig = Rig()
        defer { rig.cleanup() }
        await rig.usage.turned(on: true, hasFullDiskAccess: false)?.value
        let requests = await rig.site.requests
        guard let request = requests.first, requests.count == 1 else { throw CheckFailure(message: "turning on sends one request") }
        try check(request.url == URL(string: "https://tinysift.app/api/usage") && request.httpMethod == "POST"
                  && request.value(forHTTPHeaderField: "User-Agent") == "TinySift"
                  && request.value(forHTTPHeaderField: "Accept-Language") == "en" && request.httpBody == Data(#"{"signal":"sharing-on"}"#.utf8), "it holds the signal's name and nothing else")
    }

    private static func nothingIsKeptOrSentWhileOffOrOutsideARelease() async throws {
        for (rig, name) in [(Rig(), "off"), (Rig(bundleID: "com.mxrsv.tiny.dev"), "a development build"), (Rig(bundleID: nil), "no bundle ID")] {
            defer { rig.cleanup() }
            rig.isOn.on = name != "off"
            let tasks = [rig.usage.opened(hasFullDiskAccess: true), rig.usage.scanned(), rig.usage.cleaned()]
            let sent = await rig.site.signals
            try check(tasks.allSatisfy { $0 == nil } && sent.isEmpty && rig.defaults.object(forKey: UsageSharing.storeKey) == nil,
                      "\(name): nothing is sent or remembered")
        }
    }

    private static func eachSignalGoesOnce() async throws {
        let rig = Rig()
        defer { rig.cleanup() }
        await rig.usage.turned(on: true, hasFullDiskAccess: true)?.value
        for _ in 0..<2 {
            await rig.usage.scanned()?.value
            await rig.usage.cleaned()?.value
            await rig.usage.opened(hasFullDiskAccess: true)?.value
        }
        var sent = await rig.site.signals
        try check(sent == ["sharing-on", "full-disk-access", "first-scan", "first-clean", "month-clean-1", "month-clean-2"], "each once: \(sent)")
        rig.isOn.on = false
        rig.usage.turned(on: false, hasFullDiskAccess: true)
        rig.isOn.on = true
        await rig.usage.turned(on: true, hasFullDiskAccess: true)?.value
        sent = await rig.site.signals
        try check(sent.count == 6, "off and on again repeats nothing: \(sent)")
    }

    private static func weeksAndMonthsFollowTheCalendar() async throws {
        let rig = Rig()
        defer { rig.cleanup() }
        await rig.usage.turned(on: true, hasFullDiskAccess: false)?.value
        await rig.usage.cleaned()?.value
        var known = await rig.site.signals.count
        func new() async -> [String] {
            let all = await rig.site.signals
            defer { known = all.count }
            return Array(all.dropFirst(known))
        }
        for (days, expected) in [(6.9, []), (7, ["opened-week-2"]), (13.9, []), (14, []), (27.9, []), (28, ["opened-week-5"]), (40, [])] as [(Double, [String])] {
            rig.clock.now = start.addingTimeInterval(days * day)
            await rig.usage.opened(hasFullDiskAccess: false)?.value
            let got = await new()
            try check(got == expected, "day \(days): \(got)")
        }
        // Day 40 is in February: a new month, and a later day than the first Clean.
        for expected in [["cleaned-again", "month-clean-1"], ["month-clean-2"], [], [], ["month-clean-5"], []] {
            await rig.usage.cleaned()?.value
            let got = await new()
            try check(got == expected, "February's Cleans: \(got)")
        }
    }

    private static func aFailureWaitsAndOffDropsIt() async throws {
        let rig = Rig()
        defer { rig.cleanup() }
        await rig.site.answer(503)
        await rig.usage.turned(on: true, hasFullDiskAccess: false)?.value
        try check(rig.usage.scanned() == nil, "no new try right after a failure")
        await rig.site.answer(204)
        rig.clock.now = start.addingTimeInterval(UsageSharing.retryAfter)
        await rig.usage.opened(hasFullDiskAccess: false)?.value
        var sent = await rig.site.signals
        try check(sent == ["sharing-on", "sharing-on", "first-scan"], "an hour later both go: \(sent)")
        await rig.site.answer(503)
        await rig.usage.cleaned()?.value
        rig.usage.turned(on: false, hasFullDiskAccess: false)
        await rig.site.answer(204)
        rig.clock.now = start.addingTimeInterval(3 * UsageSharing.retryAfter)
        await rig.usage.turned(on: true, hasFullDiskAccess: false)?.value
        sent = await rig.site.signals
        try check(sent.dropFirst(3) == ["first-clean"], "turned off, what waited is dropped: \(sent)")
    }

    private static func settingIsOffAndSurvivesReset() throws {
        let suite = "tinysift-usage-setting-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        var told: [Bool] = []
        settings.sharesUsageChanged = { told.append($0) }
        try check(!settings.sharesUsage, "off until the person turns it on")
        settings.sharesUsage = true
        settings.sharesUsage = true
        settings.reset()
        try check(settings.sharesUsage && told == [true], "Reset all settings leaves the person's choice, and a change is told once")
    }

    private static func theCardAsks() async throws {
        UsageSharingSwitch.override = true
        GuidedCleanSwitch.override = true
        defer {
            UsageSharingSwitch.override = nil
            GuidedCleanSwitch.override = nil
        }
        let (state, _, cleanup) = GuidedCleanTests.make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        try check(state.guidedCards == [.welcome, .scan, .clean, .share, .access], "the card stands before Full Disk Access")
        state.guided.go(to: .share)
        state.guidedNext()
        try check(state.guidedCard == .access && !state.settings.sharesUsage, "Not Now goes on and shares nothing")
        state.guided.go(to: .share)
        state.guidedShare()
        try check(state.guidedCard == .access && state.settings.sharesUsage && state.guidedCards.count == 5, "the blue button shares and goes on")
        state.guidedEnd()
        try check(!state.guidedCards.contains(.share), "who shares is not asked again")
        state.settings.sharesUsage = false
        state.guided.go(to: .welcome)
        state.guidedEnd()
        try check(!state.settings.sharesUsage, "Skip shares nothing")
    }

    private static func onlyThePersonsOwnWorkCounts() async throws {
        let (state, _, cleanup) = GuidedCleanTests.make(fullDisk: .blocked("blocked"))
        defer { cleanup() }
        var scans = 0
        state.clean.scanFinished = { scans += 1 }
        await state.clean.startScan(request: [], selecting: false)?.value
        try check(scans == 0, "a scheduled scan does not count")
        await state.clean.scan()?.value
        try check(scans == 1, "a scan the person started does")
        await state.clean.scan(categoryIDs: [CleanCardsOperations.trashID], keepingFeedback: true)?.value
        try check(scans == 1, "the scan that is a step of Empty Trash does not")
    }
}
