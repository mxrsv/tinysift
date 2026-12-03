import AppKit
import UserNotifications

/// The one file that touches macOS's notification centre (UG-A6; `test-native.sh` checks
/// that no other file names it). The centre needs a bundle: asked from a process without one it aborts with
/// `bundleProxyForCurrentProcess is nil`, so `make` hands such a process a `FakeNotifier`. It is its own delegate, so a click reaches
/// `onOpen` whether or not a window is open, and a notification shows while TinySift is in front too.
@MainActor final class SystemNotifier: NSObject, Notifier, UNUserNotificationCenterDelegate {
    /// Names the alert in a notification's user info, for the click.
    nonisolated static let alertKey = "alert"

    let bundleIdentifier: String
    var onOpen: (@MainActor (AlertKind) -> Void)?

    /// The app's notifier: the system's when the process has a bundle, else one that posts nothing. Made before the app finishes
    /// launching, so a click that launched TinySift is delivered to it.
    static func make(bundleIdentifier: String? = Bundle.main.bundleIdentifier) -> any Notifier {
        guard let bundleIdentifier else { return FakeNotifier() }
        return SystemNotifier(bundleIdentifier: bundleIdentifier)
    }

    private init(bundleIdentifier: String) {
        self.bundleIdentifier = bundleIdentifier
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func permission() async -> NotificationPermission {
        Self.permission(await UNUserNotificationCenter.current().notificationSettings().authorizationStatus)
    }

    /// Banners only: alerts have no sound (settings expansion, out of scope).
    func requestPermission() async -> NotificationPermission {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
        return await permission()
    }

    func post(_ notice: AlertNotice) {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.userInfo = [Self.alertKey: notice.kind.rawValue]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: notice.id, content: content, trigger: nil))
    }

    func openSystemSettings() {
        let pane = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        let url = URL(string: "\(pane)?id=\(bundleIdentifier)") ?? URL(string: pane)
        if let url { NSWorkspace.shared.open(url) }
    }

    private static func permission(_ status: UNAuthorizationStatus) -> NotificationPermission {
        switch status {
        case .notDetermined: .notAsked
        case .denied: .turnedOff
        case .authorized, .provisional, .ephemeral: .allowed
        @unknown default: .turnedOff
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let name = response.notification.request.content.userInfo[Self.alertKey] as? String
        completionHandler()
        guard let kind = name.flatMap(AlertKind.init(rawValue:)) else { return }
        Task { @MainActor in self.onOpen?(kind) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}
