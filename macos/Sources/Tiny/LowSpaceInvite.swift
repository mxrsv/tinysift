import Foundation
import Observation

// The Smart Clean Result sheet's one-time offer of `Ask me` (spec 2026-12-27-low-space-clean, L19 to L21). Logic only; `BoardResultSheet.swift`
// draws it.
//
// Public API
//   LowSpaceInviteRow                       what the row says: the offer, its answer, or that macOS shows no notification
//   LowSpaceInvite.row(for:run:settings:permission:)   the row under a run's result; nil when it has none
//   LowSpaceInvite.turnOn(run:settings:)    Turn On was pressed under `run`
//   LowSpaceInvite.dismiss()                ✕ was pressed

enum LowSpaceInviteRow: Equatable {
    case ask(levelGB: Int)
    case on(levelGB: Int)
    /// Turned on, and macOS shows none of TinySift's notifications.
    case turnedOff

    static let turnOn = "Turn On"
    static let change = "Change…"

    var text: String {
        switch self {
        case .ask(let level): "Tell me when free space drops below \(level) GB"
        case .on(let level): "You’ll be told when free space drops below \(level) GB"
        case .turnedOff: AlertsCopy.turnedOff
        }
    }
}

/// Whether the offer was answered. Once it was, no later result makes it again; the run it was answered under keeps saying what it did.
@MainActor @Observable final class LowSpaceInvite {
    nonisolated static let askedKey = "lowSpaceInviteAsked"

    private(set) var asked: Bool
    private var answeredRun: UUID?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        asked = defaults.bool(forKey: Self.askedKey)
    }

    func row(for result: BoardResult, run: UUID?, settings: AppSettings, permission: NotificationPermission?) -> LowSpaceInviteRow? {
        guard settings.lowSpaceAction != .off else {
            guard !asked, !settings.lowSpaceWasPicked, result.asksLowSpace else { return nil }
            return .ask(levelGB: settings.lowSpaceLevelGB)
        }
        guard let run, run == answeredRun else { return nil }
        return permission == .turnedOff ? .turnedOff : .on(levelGB: settings.lowSpaceLevelGB)
    }

    /// The choice itself is set here, so the row answers at once; asking macOS is `AlertMonitor.setLowSpaceAction`'s.
    func turnOn(run: UUID?, settings: AppSettings) {
        answeredRun = run
        dismiss()
        settings.lowSpaceAction = .ask
    }

    func dismiss() {
        asked = true
        defaults.set(true, forKey: Self.askedKey)
    }
}
