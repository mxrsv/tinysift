import Foundation

/// What TinySift does when the startup disk's free space drops below the person's level (spec 2026-12-27-low-space-clean).
enum LowSpaceAction: String, CaseIterable, Sendable {
    case off, ask, clean

    /// What the person can pick in this build.
    static var offered: [LowSpaceAction] { LowSpaceCleanSwitch.isOn ? allCases : [.off, .ask] }

    /// A `Clean for me` kept from a build that offers it asks in one that does not: nothing is ever cleaned there.
    var asOffered: LowSpaceAction { Self.offered.contains(self) ? self : .ask }

    var title: String {
        switch self {
        case .off: "Off"
        case .ask: "Ask me"
        case .clean: "Clean for me"
        }
    }
}

/// What the rule remembers across launches. Facts and not settings.
struct LowSpaceMemory: Equatable, Sendable {
    /// When this dip was answered: its scan finished, or the person stopped it. Nil once the disk was well over the level (`LowSpaceRule.isOver`).
    var handledAt: Date?
    /// When the last scan for low space started, whatever came of it.
    var triedAt: Date?
}

/// When a disk that runs low is answered. Pure: the caller hands it the clock, the reading and the quiet.
enum LowSpaceRule {
    /// The disk stays below the level this long first, so a copy under way or a level being typed starts nothing.
    static let holds: TimeInterval = 5 * 60
    /// The dip ends this much over the level, not at it, or a disk that hovers there would be cleaned every day.
    static func isOver(free: UInt64, levelGB: Int) -> Bool { free >= UInt64(max(levelGB, 0)) * (gigabyte + gigabyte / 10) }
    /// One dip is answered once; a disk still low after this long is answered again.
    static let repeats: TimeInterval = 7 * 24 * 60 * 60
    /// Never two scans closer than this, however often the disk crosses the level.
    static let rests: TimeInterval = 24 * 60 * 60

    enum Verdict: Equatable { case off, waitsForFirstScan, enough, settling, answered, busy, start }

    static let gigabyte: UInt64 = 1_000_000_000

    static let widest = AlertLevel(range: 5...500, standard: 20, unit: " GB")

    /// The levels a disk of this size takes: never more than half of it. At the disk's own size it would be low however much was cleaned.
    static func level(diskBytes: UInt64?) -> AlertLevel {
        guard let diskBytes else { return widest }
        let half = Int(clamping: diskBytes / 2 / gigabyte)
        let top = max(widest.range.lowerBound, min(widest.range.upperBound, half))
        return AlertLevel(range: widest.range.lowerBound...top, standard: min(widest.standard, top), unit: widest.unit)
    }

    static func isLow(free: UInt64, levelGB: Int) -> Bool { free < UInt64(max(levelGB, 0)) * gigabyte }

    /// `free` nil is a reading nobody has: never low. A remembered time in the future (the clock was set back) counts as none.
    static func verdict(action: LowSpaceAction, free: UInt64?, levelGB: Int, lowSince: Date?, memory: LowSpaceMemory, now: Date,
                        waitsForFirstScan: Bool, quiet: Bool) -> Verdict {
        guard action != .off else { return .off }
        guard let free, isLow(free: free, levelGB: levelGB) else { return .enough }
        guard !waitsForFirstScan else { return .waitsForFirstScan }
        guard let lowSince, passed(lowSince, now) ?? 0 >= holds else { return .settling }
        if let since = passed(memory.triedAt, now), since < rests { return .answered }
        if let since = passed(memory.handledAt, now), since < repeats { return .answered }
        return quiet ? .start : .busy
    }

    private static func passed(_ date: Date?, _ now: Date) -> TimeInterval? {
        guard let date, date <= now else { return nil }
        return now.timeIntervalSince(date)
    }
}

/// Where the last notice's click opens: what it spoke of.
enum LowSpacePlace: String, Sendable {
    case review, result, largeFiles
}

/// One notice about a disk that runs low: the notification's two lines, and where its click opens.
struct LowSpaceNotice: Equatable, Sendable {
    let title: String
    let fact: String
    /// What a click does; the app's own line leaves it out, since its toast opens nothing.
    var click: String?
    let place: LowSpacePlace

    var body: String { [fact, click].compactMap { $0 }.joined(separator: " ") }
    var inApp: String { "\(title). \(fact)" }
}

/// What a finished scan found, as the scan alert reads it.
struct LowSpaceFound: Equatable, Sendable {
    /// What starts ticked.
    let bytes: UInt64
    var isLowerBound = false
    /// The figure is only a ceiling, so it proves no amount.
    var isUpperBound = false
    /// Everything the scan found, ticked or not; nil when that is not known.
    var found: CleanFound?
    /// Nothing would be ticked, yet the scan found something.
    var needsALook = false
    /// Part of the disk or the Kept rules could not be read, so an empty scan proves nothing.
    var isPartial = false
    /// The level moved while it scanned, perhaps on its way to another: this answer asks and never cleans.
    var asksOnly = false
}

/// How the notices write sizes: free space as the disk's own figures, what went as Clean writes it, down to KB.
struct LowSpaceAmounts {
    let free: (UInt64) -> String
    let removed: (UInt64) -> String
}

enum LowSpaceCopy {
    static let title = "When space runs low"
    static let row = "TinySift should"
    static let level = "When free space drops below"
    static let offNote = "Nothing happens by itself."
    static let askNote = "Scans, then tells you what you can clean."
    static let cleanNote = "Deletes caches, logs and crash reports for good, then tells you."
    static let waitsForFirstScan = "Starts after your first scan."

    static func note(_ action: LowSpaceAction, waitsForFirstScan: Bool) -> String {
        switch action {
        case .off: offNote
        case .ask: waitsForFirstScan ? "\(askNote) \(Self.waitsForFirstScan)" : askNote
        case .clean: waitsForFirstScan ? "\(cleanNote) \(Self.waitsForFirstScan)" : cleanNote
        }
    }

    static func freeNow(_ amount: String) -> String { "\(amount) free now." }
    static let topOfDisk = "Up to half of this disk."

    /// Under the level: what is free now, and why it goes no higher once it stands at a top the disk sets.
    static func levelNote(free: String?, levelGB: Int, spec: AlertLevel) -> String? {
        let stopped = levelGB == spec.range.upperBound && levelGB < LowSpaceRule.widest.range.upperBound
        let words = [free.map(freeNow), stopped ? topOfDisk : nil].compactMap { $0 }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// The group as Settings › Alerts tells it, beside the disk alert: `Ask me below 20 GB`.
    static func inAlerts(_ action: LowSpaceAction, levelGB: Int) -> String {
        action == .off ? action.title : "\(action.title) below \(LowSpaceRule.widest.text(levelGB))"
    }

    /// The disk alert as Settings › Clean tells it, beside this group. `tells`: it notifies or shows under the menu bar item. `free` is its
    /// level in free space; nil while the disk's size is unknown. A pause takes the line; quiet hours follow it, since it still tells outside them.
    static func diskAlert(tells: Bool, mute: AlertMute, level: String, free: String?) -> String {
        guard tells else { return LowSpaceAction.off.title }
        let held = AlertTuningCopy.held(mute)
        if mute.paused, let held { return held }
        let tells = "Also tells you at " + [level, free.map(DiskAlertCopy.under)].compactMap { $0 }.joined(separator: ", ")
        return held.map { "\(tells). \($0)" } ?? tells
    }

    /// `Clean for me`'s question. It is the one confirmation, so it says that none follows, what is deleted for good and what never is.
    static func confirmTitle(levelGB: Int) -> String { "Clean by itself below \(levelGB) GB?" }
    static let confirmMessage = "TinySift won’t ask again before each clean. These are deleted for good:"
    static let goes = ["Caches that apps and tools make again", "Logs and crash reports"]
    static let staysTitle = "These always wait for you:"
    static let stays = ["Your files, Downloads and the Trash", "Build output, AI models and installed tools", "Anything TinySift isn’t sure about"]
    static let confirmLabel = "Clean for Me"
    /// Red: what it deletes later is gone for good, and this is the only time it is asked.
    static func confirmation(levelGB: Int) -> ConfirmationCopy {
        var copy = ConfirmationCopy(title: confirmTitle(levelGB: levelGB), message: confirmMessage, confirmLabel: confirmLabel, isDestructive: true)
        copy.terms = ConfirmationCopy.Terms(goes: goes, staysTitle: staysTitle, stays: stays)
        return copy
    }

    /// `Ask me`'s notice, and `Clean for me`'s when nothing could go without the person.
    static func found(_ found: LowSpaceFound, free: UInt64, amount: LowSpaceAmounts) -> LowSpaceNotice {
        let title = "\(amount.free(free)) free"
        if found.bytes == 0, !found.needsALook, found.isPartial {
            return LowSpaceNotice(title: title, fact: "Smart Clean could not check everything.", click: "Click to review.", place: .review)
        }
        guard found.bytes > 0 || found.needsALook else {
            return LowSpaceNotice(title: title, fact: "Smart Clean found nothing to clean.", click: "Click to find large files.", place: .largeFiles)
        }
        let ready = CleanFound(bytes: found.bytes, mark: found.isLowerBound ? .atLeast : found.isUpperBound ? .upTo : .exact)
        let fact = CleanFound.sentence(ready: ready, found: found.found, write: amount.removed) ?? "Smart Clean found things to look at."
        return LowSpaceNotice(title: title, fact: fact, click: "Click to review.", place: .review)
    }

    /// `freed` is what the run measured. `free` is read after it; nil when it could not be read.
    static func cleaned(freed: UInt64, isUpperBound: Bool, stayed: Int, stopped: Bool, free: UInt64?, isLow: Bool,
                        amount: LowSpaceAmounts) -> LowSpaceNotice {
        let took = "\(isUpperBound ? "up to " : "")\(amount.removed(freed))"
        let left = stayed > 0 ? " \(stayed) \(stayed == 1 ? "item" : "items") stayed." : ""
        if stopped {
            return LowSpaceNotice(title: "Cleaning stopped", fact: "Cleaned \(took) before it stopped.", click: "Click to see what went.", place: .result)
        }
        if let free, isLow {
            return LowSpaceNotice(title: "Still low: \(amount.free(free)) free", fact: "Cleaned \(took).\(left)", click: "Click to find large files.", place: .largeFiles)
        }
        let now = free.map { "\(amount.free($0)) free now." } ?? "Your disk was running low."
        return LowSpaceNotice(title: "Cleaned \(took)", fact: "\(now)\(left)", click: "Click to see what went.", place: .result)
    }

    static let stoppedEarly = LowSpaceNotice(title: "Cleaning stopped", fact: "Nothing was removed.", place: .review)
    static func couldNot(_ stayed: Int, free: UInt64?, amount: LowSpaceAmounts) -> LowSpaceNotice {
        LowSpaceNotice(title: free.map { "\(amount.free($0)) free" } ?? title,
                       fact: "Couldn’t remove \(stayed) \(stayed == 1 ? "item" : "items"). Nothing was removed.", click: "Click to review.", place: .review)
    }
    static let refused = LowSpaceNotice(title: "Low space clean", fact: "Smart Clean could not start.", click: "Click to scan again.", place: .review)
    static let unknown = LowSpaceNotice(title: "Low space clean", fact: "TinySift could not confirm what it removed.", click: "Click to scan again.", place: .review)
}

/// The disk alert's level is a share used and `When space runs low` counts free GB, so each page says the first in the second's measure.
enum DiskAlertCopy {
    /// Mid-sentence; a row's own note starts with a capital.
    static func under(_ free: String) -> String { "under \(free) free" }
    static func note(_ free: String) -> String { "Under \(free) free" }

    /// What is free when `percent` of the disk is used; nil when that says nothing.
    static func freeBytes(atPercentUsed percent: Int, diskBytes: UInt64?) -> UInt64? {
        guard let diskBytes, diskBytes > 0, (0...100).contains(percent) else { return nil }
        return UInt64(Double(diskBytes) * Double(100 - percent) / 100)
    }
}

/// What happens once a scan for low space has finished, over the steps the app hands it, so the order is checked without the app.
@MainActor struct LowSpaceFlow {
    enum Outcome: Equatable {
        /// Core found nothing it may take, or the person came back first.
        case nothing
        /// The run broke off with no report.
        case unknown
        /// Core refused the run once it was asked for.
        case refused
        case done(freed: UInt64, isUpperBound: Bool, items: Int, stayed: Int, stopped: Bool)
    }

    let action: () -> LowSpaceAction
    let levelGB: () -> Int
    let isQuiet: () -> Bool
    /// The startup disk's free space, read now.
    let free: () async -> UInt64?
    /// Takes core's own preview and runs it.
    let clean: () async -> Outcome
    /// Lets free space settle after a run: macOS hands some of it back a little later (`CleanRunRecorder.settleDelay`).
    let settle: () async -> Void
    /// `cleaned`: files may have gone, so the app itself says it too.
    let say: (_ notice: LowSpaceNotice, _ cleaned: Bool) async -> Void
    let amount: LowSpaceAmounts

    /// False when nothing was answered: the disk could not be read, or its space came back.
    func scanFinished(_ found: LowSpaceFound) async -> Bool {
        // Read again: the scan took a while, and space that came back by itself needs nobody.
        guard let before = await free() else { return false }
        guard LowSpaceRule.isLow(free: before, levelGB: levelGB()) else { return false }
        guard action() != .off else { return true }
        guard action() == .clean, isQuiet(), !found.asksOnly else {
            await say(LowSpaceCopy.found(found, free: before, amount: amount), false)
            return true
        }
        let outcome = await clean()
        // Turned off while core was answering: nothing is said either.
        if outcome == .nothing, action() == .off { return true }
        let (notice, cleaned) = await words(for: outcome, found, before: before)
        await say(notice, cleaned)
        return true
    }

    private func words(for outcome: Outcome, _ found: LowSpaceFound, before: UInt64) async -> (LowSpaceNotice, cleaned: Bool) {
        let asks = LowSpaceCopy.found(found, free: before, amount: amount)
        switch outcome {
        case .nothing: return (asks, false)
        case .refused: return (LowSpaceCopy.refused, true)
        case .unknown: return (LowSpaceCopy.unknown, true)
        case .done(let freed, let isUpperBound, let items, let stayed, let stopped):
            guard items > 0 || freed > 0 else {
                if stopped { return (LowSpaceCopy.stoppedEarly, true) }
                return stayed > 0 ? (LowSpaceCopy.couldNot(stayed, free: before, amount: amount), true) : (asks, false)
            }
            var after = await free()
            if !stopped, after.map(isLow) ?? true {
                await settle()
                after = await free()
            }
            return (LowSpaceCopy.cleaned(freed: freed, isUpperBound: isUpperBound, stayed: stayed, stopped: stopped, free: after,
                                         isLow: after.map(isLow) ?? false, amount: amount), true)
        }
    }

    private func isLow(_ free: UInt64) -> Bool { LowSpaceRule.isLow(free: free, levelGB: levelGB()) }
}
