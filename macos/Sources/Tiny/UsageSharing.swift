import Foundation

// Anonymous usage, off until the person turns it on (spec 2026-12-26-usage-sharing): whether TinySift gets used after it is installed,
// told as a few signals that carry nothing else.
//
// Public API
//   UsageSignal          everything that can be sent, by the name it is sent under
//   UsageSharing         remembers on this Mac what was reached, and sends each signal once
//   UsageSharingCopy     the words of the onboarding card and of Settings

/// One thing that happened, and the whole of what a request says. The site takes these names only (`usage-rules.ts` in its repository).
enum UsageSignal: String, Codable, CaseIterable, Sendable {
    case sharingOn = "sharing-on"
    case fullDiskAccess = "full-disk-access"
    case firstScan = "first-scan"
    case firstClean = "first-clean"
    /// A Clean on a later day than the first.
    case cleanedAgain = "cleaned-again"
    /// Opened 7 to 13 days, and 28 to 34 days, after sharing was first turned on.
    case openedWeek2 = "opened-week-2"
    case openedWeek5 = "opened-week-5"
    /// The calendar month's (UTC) first, second and fifth Clean.
    case monthClean1 = "month-clean-1"
    case monthClean2 = "month-clean-2"
    case monthClean5 = "month-clean-5"

    static let monthly: Set<UsageSignal> = [.monthClean1, .monthClean2, .monthClean5]
}

/// Sends `{"signal": "<name>"}` and nothing else: no Mac ID, name, path, item, date or version. What was reached is remembered on this Mac
/// alone, so the site never has to recognise one. Only a release build sends, while `AppSettings.sharesUsage` is on; with it off nothing is
/// recorded either. A signal that did not get through waits for a later try; what still waits when sharing goes off is dropped.
@MainActor final class UsageSharing {
    static let endpoint = URL(string: "https://tinysift.app/api/usage")!
    nonisolated static let storeKey = "usageSharing"
    /// After a failure, no new try for this long.
    static let retryAfter: TimeInterval = 60 * 60

    private struct Memory: Codable {
        let startedAt: Date
        /// Never sent again (a monthly one: not this month).
        var reached: Set<UsageSignal> = []
        /// Reached and not through yet, in order.
        var waiting: [UsageSignal] = []
        var firstCleanAt: Date?
        var month = ""
        var monthCleans = 0
    }

    /// Nil in every build but a release one, which then records nothing.
    private let endpoint: URL?
    private let defaults: UserDefaults
    private let isOn: @MainActor () -> Bool
    private let now: () -> Date
    private let calendar: Calendar
    private let send: CleanStatsReporter.Send
    private var sending = false
    private var retryAt: Date?

    init(bundleID: String? = Bundle.main.bundleIdentifier, defaults: UserDefaults, isOn: @escaping @MainActor () -> Bool,
         now: @escaping () -> Date = Date.init, calendar: Calendar = Calendar(identifier: .gregorian),
         send: @escaping CleanStatsReporter.Send = { try await URLSession.shared.data(for: $0) }) {
        endpoint = bundleID == CleanStatsReporter.releaseBundleID ? Self.endpoint : nil
        self.defaults = defaults
        self.isOn = isOn
        self.now = now
        self.calendar = calendar
        self.send = send
    }

    /// The person turned sharing on or off. Off drops what still waits; what was sent is remembered, so on again never repeats it.
    @discardableResult
    func turned(on: Bool, hasFullDiskAccess: Bool) -> Task<Void, Never>? {
        if on { return opened(hasFullDiskAccess: hasFullDiskAccess) }
        guard var memory = stored() else { return nil }
        memory.reached.subtract(memory.waiting)
        memory.waiting = []
        store(memory)
        return nil
    }

    /// The window or the menu bar popover came on screen.
    @discardableResult
    func opened(hasFullDiskAccess: Bool) -> Task<Void, Never>? {
        record { memory, now in
            if hasFullDiskAccess { Self.reach(.fullDiskAccess, in: &memory) }
            switch Int((now.timeIntervalSince(memory.startedAt) / 86_400).rounded(.down)) {
            case 7..<14: Self.reach(.openedWeek2, in: &memory)
            case 28..<35: Self.reach(.openedWeek5, in: &memory)
            default: break
            }
        }
    }

    /// A scan the person started finished.
    @discardableResult
    func scanned() -> Task<Void, Never>? {
        record { memory, _ in Self.reach(.firstScan, in: &memory) }
    }

    /// A Clean the person confirmed removed something.
    @discardableResult
    func cleaned() -> Task<Void, Never>? {
        let calendar = calendar
        return record { memory, now in
            Self.reach(.firstClean, in: &memory)
            if let first = memory.firstCleanAt {
                if now > first, !calendar.isDate(now, inSameDayAs: first) { Self.reach(.cleanedAgain, in: &memory) }
            } else {
                memory.firstCleanAt = now
            }
            memory.monthCleans += 1
            // Every step up to the count, so a fifth never stands without the first: one dropped when sharing went off comes again.
            let steps: [(Int, UsageSignal)] = [(1, .monthClean1), (2, .monthClean2), (5, .monthClean5)]
            for (count, signal) in steps where memory.monthCleans >= count { Self.reach(signal, in: &memory) }
        }
    }

    /// The request for one signal.
    static func request(_ signal: UsageSignal, to endpoint: URL) -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: CleanStatsReporter.requestTimeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(CleanStatsReporter.userAgent, forHTTPHeaderField: "User-Agent")
        // Replaces URLSession's own, which names the Mac's languages.
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        request.httpBody = Data(#"{"signal":"\#(signal.rawValue)"}"#.utf8)
        return request
    }

    private static func reach(_ signal: UsageSignal, in memory: inout Memory) {
        if memory.reached.insert(signal).inserted { memory.waiting.append(signal) }
    }

    private func record(_ change: (inout Memory, Date) -> Void) -> Task<Void, Never>? {
        guard let endpoint, isOn() else { return nil }
        let now = now()
        var memory = stored() ?? Memory(startedAt: now)
        // A new month starts its own count; last month's signals would be dated wrong by the site, so they go.
        // Months are UTC's, as the site's days are.
        let parts = calendar.dateComponents(in: .gmt, from: now)
        let month = "\(parts.year ?? 0)-\(parts.month ?? 0)"
        if memory.month != month {
            memory.month = month
            memory.monthCleans = 0
            memory.reached.subtract(UsageSignal.monthly)
            memory.waiting.removeAll(where: UsageSignal.monthly.contains)
        }
        Self.reach(.sharingOn, in: &memory)
        change(&memory, now)
        store(memory)
        return deliver(to: endpoint, now: now)
    }

    /// Sends what waits, one after the other, until all is through, one fails or sharing goes off.
    private func deliver(to endpoint: URL, now: Date) -> Task<Void, Never>? {
        guard !sending, retryAt.map({ $0 <= now }) ?? true, stored()?.waiting.isEmpty == false else { return nil }
        sending = true
        retryAt = nil
        return Task {
            defer { sending = false }
            while isOn(), let signal = stored()?.waiting.first {
                let status: Int
                do {
                    let (_, response) = try await send(Self.request(signal, to: endpoint))
                    status = (response as? HTTPURLResponse)?.statusCode ?? 0
                } catch {
                    NSLog("TinySift: usage signal not sent (\(error.localizedDescription)).")
                    status = 0
                }
                // 400: the site does not know the name, so another try would not help.
                guard status == 204 || status == 400 else {
                    retryAt = self.now().addingTimeInterval(Self.retryAfter)
                    return
                }
                // Read again: it may have changed while the request was out.
                guard var memory = stored() else { return }
                memory.waiting.removeAll { $0 == signal }
                memory.reached.insert(signal)
                store(memory)
            }
        }
    }

    private func stored() -> Memory? {
        defaults.data(forKey: Self.storeKey).flatMap { try? JSONDecoder().decode(Memory.self, from: $0) }
    }

    private func store(_ memory: Memory) {
        if let data = try? JSONEncoder().encode(memory) { defaults.set(data, forKey: Self.storeKey) }
    }
}

enum UsageSharingCopy {
    static let cardTitle = "Help improve TinySift"
    static let cardLine = "Tell us if TinySift gets used."
    static let cardPromise = "Anonymous. Turn it off any time in Settings."
    static let share = "Share Anonymous Usage"

    static let cleanedTotalTitle = "Add to the total cleaned on tinysift.app"
    static let settingTitle = "Share anonymous usage"
    static let settingNote = "Tells us if TinySift gets used, with no name, path or Mac ID."
    static let details = "See What Is Sent"

    static let sentTitle = "Sent"
    static let neverTitle = "Never sent"
    /// The card's short list; `once` and `monthly` name every signal.
    static let sentShort = ["Sharing is on", "Full Disk Access is on", "First scan and Clean", "A Clean on another day", "Opened in weeks 2 and 5", "1, 2 or 5 Cleans a month"]
    /// The cleaned total is not part of this choice (`CleanStatsReporter`, on by default): Not Now must not read as nothing sent.
    static let sentApart = "Either way, each Clean sends the space it freed, until turned off in Settings."
    static let never = ["File names or paths", "App names", "An ID for your Mac", "Your name or email"]

    static let listTitle = "What is sent"
    static let listLine = "Share anonymous usage sends only these signals, and only while it is on."
    static let onceTitle = "Once each"
    static let once = ["Sharing was turned on", "Full Disk Access was allowed", "A first scan finished", "A first Clean finished", "A Clean on another day",
                       "TinySift was opened in week 2", "TinySift was opened in week 5"]
    static let monthlyTitle = "Once a month each"
    static let monthly = ["The month reached 1, 2 or 5 Cleans"]
    static let listPromise = "Never sent: file names, paths, app names or an ID for your Mac. tinysift.app keeps daily totals, not your IP address."
    static let listApart = "Add to the total cleaned has its own switch: while it is on, each Clean also sends the space it freed, as one number."
}

extension AppState {
    /// The window or the menu bar popover came on screen.
    func usageOpened() { usage?.opened(hasFullDiskAccess: guidedHasAccess) }

    /// Binds usage sharing to what the app does. Only the app's own launch calls it: scenes and checks share nothing.
    func shareUsage(with usage: UsageSharing) {
        self.usage = usage
        settings.sharesUsageChanged = { [weak self] on in
            guard let self else { return }
            self.usage?.turned(on: on, hasFullDiskAccess: guidedHasAccess)
        }
        clean.scanFinished = { [weak self] in self?.usage?.scanned() }
        clean.runRemoved = { [weak self] in self?.usage?.cleaned() }
    }
}
