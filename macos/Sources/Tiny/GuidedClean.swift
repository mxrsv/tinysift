import Foundation
import Observation

// The onboarding cards (spec 2026-12-24-onboarding-and-tour): the welcome, a demo of the scan, a demo of choosing and cleaning, anonymous
// usage (`UsageSharingSwitch`), and Full Disk Access. Logic only: which card stands, when it shows, and what ends the flow. Nothing in it
// scans, ticks or cleans.
//
// Public API
//   ScanInSheetSwitch / GuidedCleanSwitch   the two parts' switches (`DevFlag`)
//   GuidedClean                             the card the flow stands at
//   AppState.guidedCard                     the card to draw now; nil when none is
//   AppState.guided…()                      what the cards' buttons and what else opens do to the flow

/// Part A: every scan of Smart Clean a person starts opens its sheet, which holds the Full Disk Access question and the progress. On in
/// development and canary builds only until the maintainer turns it on for release. Checks set `override`.
enum ScanInSheetSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.scanInSheet) }
}

/// Part B: the onboarding cards, over the board on a fresh install and from the `…` menu.
enum GuidedCleanSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.guidedClean) }
}

@MainActor @Observable final class GuidedClean {
    enum Card: Int, CaseIterable, Sendable { case welcome, scan, clean, share, access }

    /// The card to go on from after macOS quits and reopens TinySift for Full Disk Access, and since when: `["card": Int, "at": Date]`.
    nonisolated static let resumeKey = "guidedCleanResumes"

    private(set) var card: Card?
    /// Sharing was turned on from this flow's card, whose dot then stays.
    fileprivate(set) var shared = false
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) { self.defaults = defaults }

    /// A launch that finds neither the key every launch writes nor a stored look. Read before this launch writes either.
    nonisolated static func isFreshInstall(storedKeys: Set<String>) -> Bool {
        !storedKeys.contains(PermissionsState.introKey) && !storedKeys.contains(AppSettings.Key.look)
    }

    func go(to card: Card) { self.card = card }

    func end() {
        card = nil
        shared = false
        defaults.removeObject(forKey: Self.resumeKey)
    }

    /// System Settings opened from the last card: a relaunch goes on from it while access is still missing.
    func keepForRelaunch(now: Date = Date()) {
        if let card { defaults.set(["card": card.rawValue, "at": now], forKey: Self.resumeKey) }
    }

    /// At launch, once: the card to go on from, while the relaunch is as recent as a kept scan may be.
    func takeResume(now: Date = Date()) -> Card? {
        defer { defaults.removeObject(forKey: Self.resumeKey) }
        guard let kept = defaults.dictionary(forKey: Self.resumeKey), let card = kept["card"] as? Int, let at = kept["at"] as? Date,
              (0...PermissionsState.pendingScanLifetime).contains(now.timeIntervalSince(at)) else { return nil }
        return Card(rawValue: card)
    }
}

extension AppState {
    /// The card to draw now: none over a sheet or a permission guide.
    var guidedCard: GuidedClean.Card? {
        guard GuidedCleanSwitch.isOn, boardSheet == nil, permissions.sheet == nil, let card = guided.card else { return nil }
        return card == .access && guidedHasAccess ? nil : card
    }

    /// The cards of this flow, one dot each: a Mac that already granted Full Disk Access is not asked for it, nor a person who already shares.
    var guidedCards: [GuidedClean.Card] {
        GuidedClean.Card.allCases.filter { card in
            switch card {
            case .welcome, .scan, .clean: true
            case .share: UsageSharingSwitch.isOn && (guided.shared || !settings.sharesUsage)
            case .access: !guidedHasAccess
            }
        }
    }

    var guidedHasAccess: Bool { if case .observed = permissions.observation(.fullDiskAccess) { true } else { false } }

    /// The Full Disk Access question stands in the open Smart Clean sheet.
    var boardAsksInSheet: Bool { boardScanAskInSheet && boardScanAsks }

    /// `Show Welcome` can start: nothing covers the board.
    var canShowWelcome: Bool { GuidedCleanSwitch.isOn && boardSheet == nil }

    /// `Share Anonymous Usage`: on, then the next card. Its `Not Now` is `guidedNext()`, which leaves sharing as it is.
    func guidedShare() {
        guided.shared = true
        settings.sharesUsage = true
        guidedNext()
    }

    /// `Next`, `Not Now` on the usage card, and `Done` on the last card.
    func guidedNext() {
        guard let card = guided.card else { return }
        if let next = guidedCards.first(where: { $0.rawValue > card.rawValue }) { guided.go(to: next) } else { guidedEnd() }
    }

    /// `Skip`, `Not Now`, `Done`. The first scan still asks for access it does not have.
    func guidedEnd() {
        guided.end()
        if permissions.sheet == nil { permissions.dismiss() }
    }

    /// `Open System Settings` on the last card. macOS may quit and reopen TinySift once access is granted.
    func guidedOpenSettings() {
        guided.keepForRelaunch()
        permissions.openSystemSettings(.fullDiskAccess)
    }

    /// Access came while its card stood: nothing is left to ask.
    func guidedAccessChanged() {
        if guided.card == .access, guidedHasAccess { guidedEnd() }
    }

    /// Something else was opened on the board (a sheet, or a popover the menu bar or a notification asked for): it wins. Called by the
    /// state, not by a view, so it also holds while the window is closed.
    func guidedGivesWay() {
        if guided.card != nil { guidedEnd() }
    }
}
