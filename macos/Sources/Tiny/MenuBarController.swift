import AppKit
import Observation
import SwiftUI

/// The menu bar item and its popover. It lives as long as the app does, whatever the main window is doing.
@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    /// Drops the pointer moves AppKit sends the item's window while another app is in front (`BackgroundMouseMoves`).
    let backgroundMoves = BackgroundMouseMoveFilter()
    private let recorder: MachineRecorder
    private let defaults: UserDefaults
    /// The app's settings store, for the close notice's look.
    private let settings: AppSettings
    /// Only while the first close's line is up; it takes no clicks and goes by itself.
    private var closeNotice: NSPopover?
    private var closeNoticeTimer: Task<Void, Never>?
    /// Set once the main window's scene exists; shows it, or asks the scene to make it.
    var openWindowAction: () -> Void = {}
    /// The main window as the scene hosts it, found by `MainWindowReader` and never guessed from an identifier.
    private(set) weak var mainWindow: NSWindow?
    /// Called as the main window closes, before the Dock icon goes.
    var onMainWindowClose: () -> Void = {}
    /// Called with `true` as the popover is about to show and `false` once it has closed, by whatever means: a click on the
    /// item, an outside click, or `Open`. The popover's sampling follows it.
    var onPopoverOpenChange: (Bool) -> Void = { _ in }
    /// Called with the status item's screen just before the popover shows, so its content can fit that screen. It answers the popover's
    /// `contentSize` there, set before the show (`MenuBarBoardSize.popoverContentSize`); nil leaves the size as it is.
    var willShowOn: (NSScreen?) -> CGSize? = { _ in nil }
    /// What the right-click menu reaches (menu bar v2 RC1–RC5); set once by the app delegate.
    var menuActions = MenuBarMenuActions()
    /// True while a login launch keeps the main window off screen (GN1): nothing here may show it or bring the Dock icon back.
    var holdsWindowHidden: () -> Bool = { false }
    /// Called first by `openMainWindow`, so the hiding ends before the window is ordered front.
    var onOpenMainWindow: () -> Void = {}
    /// The Appearance choice for the popovers (GN2); nil follows the menu bar, as before. The menu bar item takes none of it.
    var appearance: NSAppearance? {
        didSet {
            popover.appearance = appearance
            closeNotice?.appearance = appearance
        }
    }
    /// The status item's own window, which the Appearance choice must leave alone.
    var statusItemWindow: NSWindow? { item.button?.window }
    private var observers: [any NSObjectProtocol] = []
    /// The status button's appearance: an image with a colour in it is drawn for one appearance, so a change redraws it (MB1).
    private var appearanceObservation: NSKeyValueObservation?
    /// What the status image was last drawn for; see `refreshIcon`.
    private var drawnIcon: DrawnIcon?
    /// The style and the readings the item draws (BR2); set once by the app delegate. Without it the item is the logo.
    var readings: MenuBarReadingsSource? {
        didSet {
            refreshIcon()
            trackIcon()
        }
    }
    /// Which `trackIcon` chain is current: a new source starts a new chain and the old one ends at its next change.
    private var trackedChain = 0

    private struct DrawnIcon: Equatable {
        let state: MenuBarItemState
        /// Only while the image has a colour in it: a template image fits every appearance.
        let appearance: NSAppearance.Name?
    }

    init(recorder: MachineRecorder, settings: AppSettings, content: NSViewController, defaults: UserDefaults = .standard) {
        self.recorder = recorder
        self.settings = settings
        self.defaults = defaults
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = content
        // The content runs on into the arrow, so the arrow takes the colour of the strip under it instead of the system popover's
        // own grey. The content keeps its place: AppKit gives the arrow's room back as the view's safe area.
        popover.hasFullSizeContent = true
        popover.delegate = self
        if let button = item.button {
            button.target = self
            button.action = #selector(toggle(_:))
            // Right-click joins whatever left-click already sends on, so the popover's own open and close stay as they were.
            let mask = NSEvent.EventTypeMask(rawValue: UInt64(button.sendAction(on: [.leftMouseUp])))
            button.sendAction(on: mask.union(.rightMouseUp))
        }
        refreshIcon()
        trackIcon()
        appearanceObservation = item.button?.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.refreshIcon() }
        }
        watchMainWindow()
        backgroundMoves.start()
    }

    isolated deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        NSStatusBar.system.removeStatusItem(item)
    }

    func setMainWindow(_ window: NSWindow?) {
        mainWindow = window
        if holdsWindowHidden() {
            window?.orderOut(nil)
            LaunchLog.shared.note("setMainWindow", window)
            return
        }
        if window?.isVisible == true { NSApp.setActivationPolicy(DockPresence.policy(mainWindowOpen: true)) }
    }

    /// Brings the main window forward, with its Dock icon, creating it if it was closed.
    func openMainWindow() {
        onOpenMainWindow()
        dismissCloseNotice()
        popover.performClose(nil)
        NSApp.setActivationPolicy(DockPresence.policy(mainWindowOpen: true))
        NSApp.activate()
        if let window = mainWindow {
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindowAction()
        }
    }

    func closePopover() { popover.performClose(nil) }

    /// The popover's Quit confirmation (UG-PO8): the window's own card, standing just above the popover and centred on it
    /// (`ConfirmDialog.present(_:above:)`). While it is up the popover stays open whatever takes focus, so the question and the row it
    /// names stay on screen together and the result line shows where the user asked; once answered the popover closes on an outside
    /// click again. A popover closed meanwhile (its item clicked) leaves the question standing; it still answers.
    func confirm(_ copy: ConfirmationCopy, completion: @escaping @MainActor (ConfirmResponse) -> Void) {
        let anchor = popover.isShown ? popover.contentViewController?.view.window : nil
        popover.behavior = .applicationDefined
        ConfirmDialog.present(copy, above: anchor) { [weak self] response in
            if let self {
                popover.behavior = .transient
                // A transient popover only closes on an outside click once its window is key. Read the popover's window now: a popover
                // closed and opened again while the question was up has a window other than the one the question first stood over.
                if popover.isShown { popover.contentViewController?.view.window?.makeKey() }
            }
            completion(response)
        }
    }

    func popoverWillShow(_ notification: Notification) { onPopoverOpenChange(true) }
    func popoverDidClose(_ notification: Notification) { onPopoverOpenChange(false) }

    @objc private func toggle(_ sender: NSStatusBarButton) {
        dismissCloseNotice()
        if let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showMenu()
            return
        }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            showPopover(from: sender)
        }
    }

    private func showPopover(from button: NSStatusBarButton) {
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let size = willShowOn(button.window?.screen), popover.contentSize != size { popover.contentSize = size }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // A transient popover only closes on an outside click once its window is key.
        popover.contentViewController?.view.window?.makeKey()
    }

    /// GN3: the global shortcut shows the popover, and pressed again hides it, from any app. TinySift comes forward first, because a
    /// transient popover only closes on a click outside it while its app is active.
    func togglePopoverFromShortcut() {
        dismissCloseNotice()
        if popover.isShown {
            popover.performClose(nil)
        } else if let button = item.button {
            NSApp.activate()
            showPopover(from: button)
        }
    }

    /// Right-click or Control-click: the native menu, under the item. The menu is attached only while it is open, because a
    /// status item with a menu never sends its action, and left-click must keep opening the popover.
    private func showMenu() {
        popover.performClose(nil)
        menuActions.willOpen()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        for (index, entry) in MenuBarMenuItem.allCases.enumerated() {
            if entry.startsGroup { menu.addItem(.separator()) }
            let menuItem = NSMenuItem(title: entry.title, action: #selector(chooseMenuItem(_:)), keyEquivalent: entry.keyEquivalent)
            menuItem.target = self
            menuItem.tag = index
            switch entry {
            case .openAtLogin: menuItem.state = menuActions.opensAtLogin() ? .on : .off
            case .checkForUpdates:
                menuItem.isEnabled = menuActions.canCheckForUpdates()
                if let version = menuActions.waitingUpdate() { menuItem.title = MenuBarMenuItem.installTitle(version) }
            default: break
            }
            menu.addItem(menuItem)
        }
        item.menu = menu
        item.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) { item.menu = nil }

    @objc private func chooseMenuItem(_ sender: NSMenuItem) {
        let entries = MenuBarMenuItem.allCases
        guard entries.indices.contains(sender.tag) else { return }
        menuActions.choose(entries[sender.tag])
    }

    /// Sets a new image only when it would differ. AppKit swaps the button's appearance while it redraws the item's menu bar
    /// copies, which reports an appearance change, and a new image asks for that redraw again: without this check the two
    /// feed each other and the main thread never rests. A new sample that changes nothing the item draws is no change either.
    private func refreshIcon() {
        let state = MenuBarItemState(style: readings?.style ?? .logo, values: readings?.values ?? [], warning: recorder.diskAlmostFull)
        let appearance = item.button?.effectiveAppearance
        let icon = DrawnIcon(state: state, appearance: state.isTemplate ? nil : appearance?.name)
        guard icon != drawnIcon else { return }
        drawnIcon = icon
        let image = MenuBarItemImage.image(state, appearance: appearance)
        if item.button?.image !== image { item.button?.image = image }
        item.button?.setAccessibilityLabel(state.accessibilityLabel)
        // A ring and its figure carry no word (menu bar spec M12, M20): the tooltip names each reading.
        if item.button?.toolTip != state.toolTip { item.button?.toolTip = state.toolTip }
    }

    /// Re-reads the item whenever the disk warning, the style or a reading it shows changes, and waits for the next change.
    private func trackIcon() {
        trackedChain += 1
        let chain = trackedChain
        withObservationTracking {
            _ = recorder.diskAlmostFull
            _ = readings?.style
            _ = readings?.values
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, chain == self.trackedChain else { return }
                self.refreshIcon()
                self.trackIcon()
            }
        }
    }

    /// The first close only. Nothing here activates the app or makes the popover's window key, so whatever the user went
    /// back to keeps the focus; VoiceOver hears the line as an announcement because focus never reaches it.
    private func showCloseNoticeOnce() {
        guard !popover.isShown, let button = item.button, MenuBarCloseNotice.claim(defaults) else { return }
        // An AppKit root of its own, so it takes the Look as the popover does (I6).
        let content = NSHostingController(rootView: MenuBarCloseNoticeView().lookMaterialRoot(settings))
        content.sizingOptions = .preferredContentSize
        let notice = NSPopover()
        notice.behavior = .applicationDefined
        notice.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        notice.appearance = appearance
        notice.contentViewController = content
        notice.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        closeNotice = notice
        NSAccessibility.post(element: button, notification: .announcementRequested,
                             userInfo: [.announcement: MenuBarCloseNotice.text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        closeNoticeTimer = Task { [weak self] in
            try? await Task.sleep(for: MenuBarCloseNotice.duration)
            if !Task.isCancelled { self?.dismissCloseNotice() }
        }
    }

    private func dismissCloseNotice() {
        closeNoticeTimer?.cancel()
        closeNoticeTimer = nil
        closeNotice?.performClose(nil)
        closeNotice = nil
    }

    /// Closing the main window drops the Dock icon; the process, the status item and the record carry on.
    private func watchMainWindow() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] note in
            let closing = note.object.map { ObjectIdentifier($0 as AnyObject) }
            MainActor.assumeIsolated {
                guard let self, closing == self.mainWindow.map(ObjectIdentifier.init) else { return }
                self.onMainWindowClose()
                NSApp.setActivationPolicy(DockPresence.policy(mainWindowOpen: false))
                self.showCloseNoticeOnce()
            }
        })
        observers.append(center.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { [weak self] note in
            let became = note.object.map { ObjectIdentifier($0 as AnyObject) }
            MainActor.assumeIsolated {
                guard let self, became == self.mainWindow.map(ObjectIdentifier.init) else { return }
                if self.holdsWindowHidden() {
                    self.mainWindow?.orderOut(nil)
                    LaunchLog.shared.note("didBecomeMain", self.mainWindow)
                    return
                }
                NSApp.setActivationPolicy(DockPresence.policy(mainWindowOpen: true))
            }
        })
    }
}

/// The right-click menu's ties to the app: its two live states and one handler for every item.
struct MenuBarMenuActions {
    /// Reads anything the menu shows again (the login item's status can change in System Settings).
    var willOpen: () -> Void = {}
    var opensAtLogin: () -> Bool = { false }
    var canCheckForUpdates: () -> Bool = { false }
    /// The version of an update found and not installed yet, if any.
    var waitingUpdate: () -> String? = { nil }
    var choose: (MenuBarMenuItem) -> Void = { _ in }
}

/// Reports the window its SwiftUI scene lives in, once it has one.
struct MainWindowReader: NSViewRepresentable {
    let onWindow: @MainActor (NSWindow?) -> Void
    /// Runs at once where the view meets its window, before any frame, for what must not wait a turn.
    var early: (@MainActor (NSWindow) -> Void)?

    private final class Probe: NSView {
        var onWindow: (@MainActor (NSWindow?) -> Void)?
        var early: (@MainActor (NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let window = window
            if let window { early?(window) }
            Task { @MainActor [onWindow] in onWindow?(window) }
        }
    }

    func makeNSView(context: Context) -> NSView {
        let probe = Probe()
        probe.onWindow = onWindow
        probe.early = early
        return probe
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// Hands the scene's `openWindow` action to the menu bar, which has no view of its own to read it from.
private struct RegistersOpenWindow: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    let id: String
    let register: (@escaping () -> Void) -> Void

    func body(content: Content) -> some View {
        content.onAppear { register { openWindow(id: id) } }
    }
}

/// Hands the scene's `openSettings` action to the menu bar's `Settings…`, which has no view to read it from (RC3).
private struct RegistersOpenSettings: ViewModifier {
    @Environment(\.openSettings) private var openSettings
    let register: (@escaping () -> Void) -> Void

    func body(content: Content) -> some View {
        content.onAppear { register { openSettings() } }
    }
}

extension View {
    func registersOpenSettings(_ register: @escaping (@escaping () -> Void) -> Void) -> some View {
        modifier(RegistersOpenSettings(register: register))
    }

    func registersOpenWindow(id: String, _ register: @escaping (@escaping () -> Void) -> Void) -> some View {
        modifier(RegistersOpenWindow(id: id, register: register))
    }
}
