import AppKit
import SwiftUI

/// The app's global shortcut for Settings; `nil` where the app has none (checks, and scenes that give none): the row then reads the store
/// and its button does nothing.
private struct GlobalShortcutKey: EnvironmentKey { static let defaultValue: GlobalShortcutController? = nil }

extension EnvironmentValues {
    var globalShortcut: GlobalShortcutController? {
        get { self[GlobalShortcutKey.self] }
        set { self[GlobalShortcutKey.self] = newValue }
    }
}

extension ShortcutModifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        var modifiers: ShortcutModifiers = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        self = modifiers
    }
}

/// GN3: Settings › General's `Global shortcut` row (mock `?section=General`): its value ("None" or the combination), `Record Shortcut`, and
/// in words what macOS refused. While it records, `Press keys…` and `Esc cancels`; every key press goes to the recorder and no menu or
/// field sees it.
struct GlobalShortcutRow: View {
    @Environment(\.appSettings) private var settings
    @Environment(\.globalShortcut) private var controller

    static let noteText = "Shows or hides the popover from any app."
    static let noneValue = "None"
    static let recordTitle = "Record Shortcut"
    static let recordingTitle = "Press keys…"
    static let recordingValue = "Esc cancels"
    static let clearTitle = "Clear the shortcut"
    static let recordingHint = "Press a combination with Command, Control or Option. Escape cancels. Delete clears the shortcut."

    var body: some View {
        let recording = controller?.isRecording == true
        let shortcut = settings.globalShortcut
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            SettingsRow(icon: .symbol("command"), title: "Global shortcut", note: Self.noteText,
                        value: recording ? Self.recordingValue : (shortcut?.display ?? Self.noneValue), speaksTitle: false) {
                HStack(spacing: Theme.Space.s1) {
                    // UR-G1: clears with the pointer; only while a shortcut is set and the row is not waiting for keys.
                    if shortcut != nil && !recording {
                        LookIconButton(symbol: "xmark.circle.fill", label: Self.clearTitle, height: Theme.LookSize.iconButton) { controller?.clear() }
                            .help(Self.clearTitle)
                    }
                    Button(recording ? Self.recordingTitle : Self.recordTitle) { controller?.toggleRecording() }
                        .buttonStyle(PillButtonStyle(tone: recording ? .primary : .neutral))
                        .accessibilityLabel("Global shortcut, \(Self.recordTitle)")
                        .accessibilityValue(recording ? Self.recordingTitle : (shortcut?.spoken ?? Self.noneValue))
                        .accessibilityHint(Self.recordingHint)
                }
            }
            if let message = controller?.message {
                // The refusal appears under the row without moving VoiceOver: say it once.
                SettingsNote(message).padding(.horizontal, Theme.Space.s1).task(id: message) { AccessibilityNotification.Announcement(message).post() }
            }
        }
        .modifier(ShortcutKeyCapture(controller: controller))
    }
}

/// Sends every key press to the recorder while it records, and stops it when the page goes or the app is left.
private struct ShortcutKeyCapture: ViewModifier {
    let controller: GlobalShortcutController?
    @State private var monitor: Any?
    /// The Settings window that hosts the row: only it resigning key cancels, not the popover or another window doing so.
    @State private var hostWindow: NSWindow?

    func body(content: Content) -> some View {
        content
            .background(HostWindowReader { hostWindow = $0 })
            .onChange(of: controller?.isRecording == true) { _, recording in recording ? install() : remove() }
            .onDisappear {
                remove()
                controller?.cancelRecording()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in controller?.cancelRecording() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
                if let hostWindow, note.object as? NSWindow === hostWindow { controller?.cancelRecording() }
            }
    }

    private func install() {
        remove()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let taken = MainActor.assumeIsolated {
                controller?.handle(keyCode: event.keyCode, modifiers: ShortcutModifiers(event.modifierFlags)) ?? false
            }
            return taken ? nil : event
        }
    }

    private func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// Hands over the window its view lives in, once it has one.
private struct HostWindowReader: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow?) -> Void

    private final class Probe: NSView {
        var onWindow: (@MainActor (NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            Task { @MainActor [window, onWindow] in onWindow?(window) }
        }
    }

    func makeNSView(context: Context) -> NSView {
        let probe = Probe()
        probe.onWindow = onWindow
        return probe
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
