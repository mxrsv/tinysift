import Foundation

/// The seam in front of macOS's notification centre (UG-A6). `SystemNotifier` is the one
/// type that touches the centre, and only in a process with a bundle; checks and scenes use `FakeNotifier`, because asking the centre
/// from a process without one aborts it.
@MainActor protocol Notifier: AnyObject {
    /// What macOS says now. Reading it never asks the user.
    func permission() async -> NotificationPermission
    /// Asks macOS to let TinySift notify; macOS shows its prompt only the first time. Returns what macOS says afterwards.
    func requestPermission() async -> NotificationPermission
    func post(_ notice: AlertNotice)
    /// Notifications in System Settings, opened on TinySift's entry where macOS allows it.
    func openSystemSettings()
    /// Told the alert of a notification the user clicked.
    var onOpen: (@MainActor (AlertKind) -> Void)? { get set }
}

/// A notifier that keeps what it is asked in memory and shows nothing: the checks' and the scenes' notifier, and the app's in a
/// process without a bundle (`swift run`), where the system centre cannot be used.
@MainActor final class FakeNotifier: Notifier {
    /// What `permission()` reports; a request turns `notAsked` into `answer`.
    var status: NotificationPermission
    /// What macOS answers the first request with.
    var answer: NotificationPermission
    private(set) var posted: [AlertNotice] = []
    private(set) var requests = 0
    private(set) var settingsOpened = 0
    var onOpen: (@MainActor (AlertKind) -> Void)?

    init(status: NotificationPermission = .notAsked, answer: NotificationPermission = .allowed) {
        self.status = status
        self.answer = answer
    }

    func permission() async -> NotificationPermission { status }

    func requestPermission() async -> NotificationPermission {
        requests += 1
        if status == .notAsked { status = answer }
        return status
    }

    func post(_ notice: AlertNotice) { posted.append(notice) }

    func openSystemSettings() { settingsOpened += 1 }

    /// The user clicks a notification this notifier posted.
    func click(_ notice: AlertNotice) { onOpen?(notice.kind) }
}
