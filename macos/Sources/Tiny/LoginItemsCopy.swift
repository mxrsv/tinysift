import Foundation
import TinyEngine

/// The Login Items page's words (spec 2026-12-04-login-items-page, "Behavior and error cases" and Inferred). Rust decides what happened;
/// these say it. No em dash in any line (rulebook §3).
enum LoginItemsCopy {
    // MARK: Header and hero

    static let refresh = "Refresh"
    static let refreshHelp = "Read again (⌘R)"
    static let reading = "Reading…"
    static let heroLabel = "Turned on"
    static let systemSettings = "System Settings"
    static let systemSettingsHelp = "Open Login Items in System Settings"

    static func items(_ count: Int) -> String { count == 1 ? "item" : "items" }

    /// `of 24 that start on their own`, after the figure.
    static func ofTotal(_ total: Int) -> String { "of \(total) that start on their own" }

    /// The folded line's figure words: `23 items on`.
    static func itemsOn(_ count: Int) -> String { "\(items(count)) on" }

    /// The toolbar's status: how long ago the list was read.
    static func readAgo(_ readAt: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(readAt) / 60)
        switch minutes {
        case ..<1: return "Read just now"
        case 1: return "Read 1 minute ago"
        case ..<60: return "Read \(minutes) minutes ago"
        default: return "Read \(readAt.formatted(date: .omitted, time: .shortened))"
        }
    }

    // MARK: The three state cards (D10)

    static let running = "Running now"
    static let waiting = "Waiting"
    static let off = "Off"

    // MARK: The table

    static let openAtLogin = "Open at login"
    static let background = "In the background"

    /// A group header's or owner's count: `6 items`.
    static func count(_ count: Int) -> String { "\(count) \(items(count))" }

    /// In the background's note: how many only System Settings can turn off.
    static func onlyInSettings(_ count: Int) -> String { "\(count) only in System Settings" }

    static let runningWord = "Running"
    static let appGone = "App is gone"
    static let noOwner = "No app owns it"
    static let unknownOwner = "Unknown owner"
    static let notSignedByApple = "Not signed by Apple"
    /// A signature not judged yet, or that macOS kept from being judged.
    static let notChecked = "Not checked"
    static let turnedBackOn = "Turned back on by its app"
    static let cantRead = "Can’t read this item"

    /// An app's own login item, registered with macOS (`SMAppService`), has no path of its own in the list.
    static func addedByItself(_ owner: String) -> String { "Added by \(owner) itself" }

    static func starts(_ start: FfiLoginItemStart, on: Bool) -> String {
        guard on else { return "Off" }
        switch start {
        case .atLogin: return "At login"
        case .alwaysOn: return "Always on"
        case .scheduled: return "On a schedule"
        case .onDemand: return "When asked"
        }
    }

    // MARK: Locked switches

    /// The tooltip of a switch TinySift cannot change, ending with what System Settings shows (Inferred: no admin-free reader).
    static func lockedHelp(_ lock: LoginItemRow.Lock) -> String {
        switch lock {
        case .admin: "Runs for all users. Only System Settings can turn it off, with an administrator’s password. System Settings shows its current state."
        case .systemSettings: "Registered by its app with macOS. Only System Settings can turn it off. System Settings shows its current state."
        case .unreadable(let why): "TinySift can’t read this item’s file, so it can’t switch it. \(why)"
        case .listUnavailable: "macOS did not return the Open at Login list, so TinySift can’t switch this app here. System Settings can."
        case .needsApproval: "macOS is waiting for you to allow TinySift in Login Items. Open System Settings to approve it."
        }
    }

    /// The toast of a press on a locked switch.
    static func lockedPress(_ name: String, lock: LoginItemRow.Lock, on: Bool = true) -> String {
        switch lock {
        case .admin:
            on ? "Turn off \(name) in System Settings. It asks for an administrator."
                : "Change \(name) in System Settings. It asks for an administrator."
        case .systemSettings, .listUnavailable:
            on ? "Only System Settings can turn off \(name)." : "Only System Settings can change \(name)."
        case .unreadable: "TinySift can’t read \(name), so it can’t switch it."
        case .needsApproval: "Allow \(name) in System Settings › Login Items."
        }
    }

    static let openLoginItems = "Open Login Items"

    // MARK: Switching (pending, done, failure)

    static func turning(_ direction: LoginItemsState.Direction, _ name: String) -> String {
        direction == .off ? "Turning off \(name)" : "Turning on \(name)"
    }

    /// The result line while the change runs. Written whole, so the scene text check reads its "…" as the app's copy.
    static func pending(_ direction: LoginItemsState.Direction, _ name: String) -> String {
        direction == .off ? "Turning off \(name)…" : "Turning on \(name)…"
    }

    /// The toast after core read the item back. `openAtLogin` words an app that opens at login (`won’t open at login`).
    static func outcome(_ change: FfiLoginItemChange, name: String, direction: LoginItemsState.Direction,
                        openAtLogin: Bool) -> (tone: ActionNotice.Tone, text: String) {
        let base: (ActionNotice.Tone, String)
        switch change.outcome {
        case .offAndStopped: base = (.success, "\(name) is off and stopped.")
        case .off: base = (.success, openAtLogin ? "\(name) won’t open at login." : "\(name) is off.")
        case .offKeepsRunning: base = (.success, "\(name) won’t start next time. It keeps running until you quit it.")
        case .offButStillRunning: base = (.warning, "\(name) won’t start next time, but macOS did not stop it. It is still running.")
        case .on: base = (.success, openAtLogin ? "\(name) opens at login again." : "\(name) is on again.")
        case .onButNotLoaded: base = (.warning, "\(name) will start next time, but macOS did not start it now.")
        case .notChanged:
            base = (.warning, direction == .off ? "Couldn’t turn off \(name). Nothing changed." : "Couldn’t turn on \(name). Nothing changed.")
        case .unconfirmed: base = (.unknown, "TinySift could not read back whether \(name) changed. Refresh to see its state.")
        case .refused: base = (.warning, refusal(change.refusal, name: name, direction: direction))
        }
        var text = base.1
        if !change.succeeded, change.outcome != .refused, let detail = change.detail, !detail.isEmpty { text += " \(sentence(detail))" }
        if change.recordError != nil { text += " Undo after a relaunch may not work." }
        return (base.0, text)
    }

    private static func refusal(_ refusal: FfiLoginItemRefusal?, name: String, direction: LoginItemsState.Direction) -> String {
        switch refusal {
        case .needsAdmin: "Turn off \(name) in System Settings. It asks for an administrator."
        case .systemSettingsOnly: "Only System Settings can turn off \(name)."
        case .unreadable: "TinySift can’t read \(name), so it can’t switch it."
        case .apple: "\(name) is part of macOS. TinySift never changes it."
        case .appGone: "\(name)’s app is gone, so it can’t open at login again."
        case nil: direction == .off ? "TinySift did not turn off \(name)." : "TinySift did not turn on \(name)."
        }
    }

    /// The bridge failed before or instead of the change.
    static func failed(_ direction: LoginItemsState.Direction, _ name: String, _ error: any Error) -> String {
        "\(turning(direction, name)) failed. \(ActionCopy.describe(error))"
    }

    /// TinySift's own item (switched through `SMAppService`, as Settings › General does).
    static func ownOutcome(_ on: Bool, needsApproval: Bool = false, name: String, failure: String?) -> (tone: ActionNotice.Tone, text: String) {
        if let failure { return (.warning, failure) }
        if needsApproval { return (.warning, lockedPress(name, lock: .needsApproval)) }
        return (.success, on ? "\(name) opens at login again." : "\(name) won’t open at login.")
    }

    static func ownUnavailable(_ name: String) -> String {
        "Couldn’t change \(name) here. Change Open at login in Settings › General."
    }

    /// Partial read warnings returned by core (`launchctl` or the turned-off record).
    static func readWarning(_ warnings: [String]) -> String {
        guard let first = warnings.first else { return "" }
        let suffix = warnings.count > 1 ? " (\(warnings.count - 1) more)" : ""
        return "Some login items could not be read. \(sentence(first))\(suffix)"
    }

    /// A read that did not finish.
    static let readFailedTitle = "Couldn’t read what starts on its own"

    // MARK: Empty

    static let emptyTitle = "Nothing starts on its own"
    static let emptyLine = "No app opens at login and no helper runs in the background."

    /// Core's detail as a sentence: a capital first letter and a full stop.
    private static func sentence(_ detail: String) -> String {
        let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "" }
        let capital = first.uppercased() + trimmed.dropFirst()
        return capital.hasSuffix(".") ? capital : capital + "."
    }
}
