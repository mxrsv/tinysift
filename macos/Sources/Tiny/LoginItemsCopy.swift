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

    /// `on, of 24`, after the figure.
    static func onOf(_ total: Int) -> String { "on, of \(total)" }

    /// `11 running now`, at the bar's other end.
    static func runningNow(_ count: Int) -> String { "\(count) running now" }

    /// The header's caption: how long ago the list was read.
    static func readAgo(_ readAt: Date, now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(readAt) / 60)
        switch minutes {
        case ..<1: return "Checked just now"
        case 1: return "Checked 1 minute ago"
        case ..<60: return "Checked \(minutes) minutes ago"
        default: return "Checked at \(readAt.formatted(date: .omitted, time: .shortened))"
        }
    }

    // MARK: The three state cards (D10)

    static let running = "Running now"
    static let waiting = "Waiting"
    static let off = "Off"

    // MARK: The table

    static let openAtLogin = "Open at login"
    static let background = "In the background"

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

    // MARK: Startup files of removed apps

    static let leftBehind = "From apps no longer on this Mac"
    static let startupMoving = "Moving to the Trash…"
    static let startupHelp = "Moves only the files that start them. macOS asks for nothing."
    static let startupNothing = "Select what to move first"

    /// `At login · its app is gone`.
    static func startupReason(_ start: FfiLoginItemStart, on: Bool) -> String { "\(starts(start, on: on)) · its app is gone" }

    static func startupSelected(_ count: Int) -> String { "\(count) selected · startup files only" }

    static func startupMove(_ count: Int) -> String { count == 0 ? "Move to Trash…" : "Move \(count) to Trash…" }

    private static func files(_ count: Int) -> String { count == 1 ? "1 startup file" : "\(count) startup files" }

    /// What the in-flight marker records and the relaunch notice prints.
    static func startupSummary(_ files: [FfiStartupFile]) -> String { "Move \(Self.files(files.count)) of removed apps to Trash" }

    private static let confirmedPaths = 6

    static func startupConfirmation(_ files: [FfiStartupFile]) -> ConfirmationCopy {
        let count = files.count
        var copy = ConfirmationCopy(
            title: count == 1 ? "Move the startup file of “\(files[0].app)” to the Trash?" : "Move \(count) startup files to the Trash?",
            message: count == 1 ? "Its app is no longer on this Mac. The file stays in the Trash until you empty it."
                : "Their apps are no longer on this Mac. The files stay in the Trash until you empty it.",
            confirmLabel: "Move to Trash", isDestructive: false)
        copy.paths = files.prefix(confirmedPaths).map(\.path)
        copy.pathsMore = count > confirmedPaths ? "and \(count - confirmedPaths) more" : nil
        copy.note = "TinySift checks again first and leaves a file whose app is back."
        return copy
    }

    /// Refused before anything moved.
    static func startupRefused(_ error: any Error) -> String {
        switch error as? FfiError {
        case .Busy?: UninstallCopy.busy
        case .ProtectionChanged?: "The list of kept paths changed, so nothing was moved."
        case .InvalidInput?, .PreviewInvalid?: "The list changed, so nothing was moved."
        default: "Nothing was moved. \(ActionCopy.describe(error))"
        }
    }

    /// The result line: what moved, then the first file that did not and why, how many more stayed, and what launchd may still hold.
    static func startupOutcome(_ report: FfiStartupFilesReport) -> (tone: ActionNotice.Tone, text: String) {
        let total = report.results.count, moved = Int(report.movedCount)
        let all = moved == total
        var text = all ? "\(files(total)) moved to the Trash." : moved == 0 ? "Nothing was moved." : "\(moved) of \(files(total)) moved to the Trash."
        if let stopped = report.stopped {
            text += stopped == .protectionChanged ? " The list of kept paths changed." : " The list of kept paths could not be read."
        } else if let left = report.results.first(where: { $0.outcome != .movedToTrash }) {
            text += " " + startupLeft(left)
            let more = total - moved - 1
            if more > 0 { text += " \(more) more did not move." }
        }
        if report.results.contains(where: \.stillLoaded) { text += " macOS may keep what it had loaded until you log out." }
        return (all ? .success : .warning, text)
    }

    private static func startupLeft(_ result: FfiStartupFileResult) -> String {
        let name = (result.path as NSString).lastPathComponent
        switch result.outcome {
        case .skipped(.changed, _), .skipped(.missing, _): return "\(name) changed or its app is back, so TinySift left it."
        case .skipped(.kept, _), .skipped(.holdsKept, _), .skipped(.keepUncertain, _): return "\(name) is on your list of kept paths."
        case .failed(_, let detail, _): return "macOS did not move \(name). \(sentence(detail))"
        default: return "TinySift could not check \(name), so it left it."
        }
    }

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
