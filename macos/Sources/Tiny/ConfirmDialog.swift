import AppKit
import SwiftUI

/// What a confirmation names: the target, the consequence and the action. `detail` is one selectable line under the
/// message (the URL a failed navigation could not open).
struct ConfirmationCopy: Equatable {
    let title: String
    var message: String
    let confirmLabel: String
    let isDestructive: Bool
    var cancelLabel = "Cancel"
    var detail: String?
    /// Paths listed under the message, each with its file's icon, cut in the middle (Duplicates' keepers, R8).
    var paths: [String] = []
    /// The line after `paths` when more were left out: `and 13 more`.
    var pathsMore: String?
    /// A quiet line under the list.
    var note: String?
    /// What a standing choice lets go and what it never touches, each under a check or a cross. The card is wider with them.
    var terms: Terms?
    /// What goes, one row each, all of them: a long list scrolls inside the card (the worktree dialogs). The card is wider with them.
    var rows: [Row] = []
    /// An orange line under `rows`: what nothing brings back.
    var warning: String?
    /// A green line under the message: what closing an app just added to the action.
    var added: String?
    /// Open apps the action leaves alone, one row each with its own button, which answers with the app (`ConfirmResponse.closeApp`). The card
    /// is as wide as with `rows`.
    var apps: [App] = []
    /// The one line drawn for `apps` until its Show is pressed: how many, and how much they hold.
    var appsLine: String?
    /// `apps` are drawn at once, their Show already pressed.
    var appsOpen = false
    /// Why the last app asked to close did not.
    var appsNote: String?

    struct App: Equatable, Identifiable {
        let id: String
        let name: String
        let caption: String
        let size: String?
        /// Empty when TinySift cannot close it: the row has no button.
        let button: String
        /// The button's name for VoiceOver and its tooltip.
        let spoken: String
        /// The app's bundle, for its icon; nil for a tool.
        let icon: String?
    }
    /// A box to tick between the message and the buttons, off unless it says otherwise; ticked, the dialog reads its words.
    var tick: Tick?

    struct Terms: Equatable {
        let goes: [String]
        let staysTitle: String
        let stays: [String]
    }

    /// Smart Clean's `Also delete 1.9 GB for good`. `ids` are the items it speaks for: the ones `rows` name, and the only ones the
    /// answer may delete.
    struct Tick: Equatable {
        let label: String
        let note: String
        let startsOn: Bool
        let ids: [String]
        let title: String
        let message: String
        let confirmLabel: String
        let rows: [Row]
        /// What the tick leaves out, under the list.
        var stays: String?
    }

    /// The words the dialog shows with its box ticked: red, since nothing brings those items back. The orange line speaks for the rest of the
    /// clean, so it stays.
    var ticked: ConfirmationCopy {
        guard let tick else { return self }
        var copy = ConfirmationCopy(title: tick.title, message: tick.message, confirmLabel: tick.confirmLabel, isDestructive: true,
                                    cancelLabel: cancelLabel, detail: detail)
        copy.rows = tick.rows
        copy.warning = warning
        copy.note = tick.stays
        copy.tick = tick
        copy.added = added
        copy.apps = apps
        copy.appsLine = appsLine
        copy.appsOpen = appsOpen
        copy.appsNote = appsNote
        return copy
    }
    /// What goes, in boxes that each have a total (Empty Trash: what was there before the clean, and the rest).
    var sections: [Section] = []
    /// The Trash's folder: a quiet button over Cancel closes the dialog and opens it in Finder, so an item can be put back first.
    var trashFolder: String?

    struct Row: Equatable, Identifiable {
        let id: String
        let title: String
        var caption: String?
        var warning: String?
        var trailing: String?
        /// The title itself is the warning.
        var warns = false
        /// A symbol before the title, whose caption then stands beside it: a process, not a file.
        var symbol: String?
        /// Show in Trash in place of `trailing`: where the item is.
        var reveal: String?
    }

    struct Section: Equatable, Identifiable {
        struct Item: Equatable, Identifiable {
            let path: String
            let bytes: UInt64
            var caption: String?
            var id: String { path }
            var name: String { (path as NSString).lastPathComponent }
        }

        var title: String
        var amount: String
        /// The title and the total are the warning.
        var warns = false
        /// Every item in the box and what they hold, named or not.
        var count: UInt64
        var bytes: UInt64
        /// The items with a name, largest first; `limit` of them show.
        var items: [Item] = []
        var limit = 4
        /// Items share blocks, so what the unnamed ones hold by themselves is not known: their line has a count and no size.
        var sharesBlocks = false
        /// Something in the box could not be read: the unnamed items' size is a floor.
        var isFloor = false
        /// An orange last line.
        var caution: String?
        var id: String { title }

        var shown: [Item] { Array(items.prefix(limit)) }

        /// The items without a line of their own: `and 4 more`, or `3 items` when none has one.
        var rest: (text: String, bytes: UInt64)? {
            let left = count > UInt64(shown.count) ? count - UInt64(shown.count) : 0
            guard left > 0 else { return nil }
            let named = shown.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
            return (shown.isEmpty ? CleanCopy.items(Int(left)) : "and \(left) more", bytes > named ? bytes - named : 0)
        }

        /// An item's size. Which item could not be read is not known, so in such a box each is a floor, and none is said to hold nothing.
        func size(of item: Item) -> String { sized(item.bytes) }

        private func sized(_ bytes: UInt64) -> String { !isFloor ? CleanFigure.sizeText(bytes) : bytes > 0 ? "at least \(CleanFigure.sizeText(bytes))" : "" }

        /// The box without `gone`, which are said elsewhere in the dialog: what is left, under `title`.
        func without(_ gone: Set<String>, title: String) -> Section {
            let removed = items.filter { gone.contains($0.path) }
            guard !removed.isEmpty else { return self }
            let held = removed.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
            var left = self
            left.title = title
            left.items.removeAll { gone.contains($0.path) }
            left.count -= UInt64(removed.count)
            left.bytes = bytes > held ? bytes - held : 0
            let size = sharesBlocks ? "" : left.sized(left.bytes)
            left.amount = size.isEmpty ? CleanCopy.items(Int(left.count)) : size
            return left
        }

        /// The size on that line; empty when it is not known.
        var restAmount: String {
            guard let rest, !sharesBlocks else { return "" }
            return sized(rest.bytes)
        }
    }
}

extension ActionRequest {
    var copy: ConfirmationCopy {
        var copy = ConfirmationCopy(title: title, message: message, confirmLabel: confirmLabel, isDestructive: isDestructive)
        copy.rows = rows
        return copy
    }
}

/// `confirmTicked`: confirmed with the dialog's box ticked. A caller that offers no box never gets it, and one that compares with
/// `confirm` alone runs nothing on it.
enum ConfirmResponse: Equatable {
    case cancel, confirm, confirmTicked
    /// The button of one of the copy's `apps`: the action does not run, and that app is asked to close.
    /// `unticked`: the dialog's box was there and off, so one that comes back starts it off.
    case closeApp(String, unticked: Bool)
}

/// Tiny's own confirmation, in place of `NSAlert`: `ConfirmDialogCard` centred over the scrim in a panel that covers the
/// window or sheet it belongs to. Cancel comes first and takes both Return and Escape; the action has no key equivalent,
/// and a click on the scrim does nothing.
@MainActor enum ConfirmDialog {
    /// Every dialog on screen, oldest first, each held here until it answers: nothing else keeps a panel alive. One at a time is the
    /// rule, but a link that would not open says so whatever else is up (`SupportNavigation.presentFailure`), and that question must not
    /// take the place of the one already standing.
    private static var held: [(id: UUID, panel: ConfirmDialogPanel)] = []
    /// The newest dialog still on screen; nil when none is.
    static var current: ConfirmDialogPanel? { held.last?.panel }
    /// The app's settings store, whose `Look` each panel draws in: the app delegate hands over its one store at launch, so a switch
    /// in Settings reaches an open dialog at once. Until then, a store over the standard defaults.
    static var settings = AppSettings()

    @discardableResult
    static func finish(_ response: ConfirmResponse, request: ActionRequest, actions: ActionState) -> Task<Void, Never>? {
        guard response == .confirm else { actions.cancel(); return nil }
        return actions.confirm(request)
    }

    /// Shows the dialog for a captured request; `finish` maps the response exactly once.
    static func present(_ request: ActionRequest, on window: NSWindow, actions: ActionState) {
        present(request.copy, on: window) { finish($0, request: request, actions: actions) }
    }

    /// Covers `window`, or stands alone in the middle of the screen when there is none. `completion` runs exactly once.
    @discardableResult
    static func present(_ copy: ConfirmationCopy, on window: NSWindow?,
                        completion: @escaping @MainActor (ConfirmResponse) -> Void) -> ConfirmDialogPanel {
        let panel = hold(completion: completion) { ConfirmDialogPanel(host: window, completion: $0) }
        // A panel is an AppKit root of its own: it takes the Look from the app's store, as the windows do.
        panel.contentView = NSHostingView(rootView: ConfirmDialogScene(copy: copy, covers: window != nil) { [weak panel] in
            panel?.resolve($0)
        }.lookMaterialRoot(settings))
        panel.show()
        return panel
    }

    /// Stands alone just above `anchor` (the menu bar popover), centred on it, never its child: the popover closing cannot take the
    /// question with it, and the panel is one level over the popover's window, so the popover never covers it (UG-PO8). It takes the
    /// keys without bringing the app forward, and stays on screen when another app takes focus. With no anchor it stands in the middle
    /// of the screen. `completion` runs exactly once.
    @discardableResult
    static func present(_ copy: ConfirmationCopy, above anchor: NSWindow?,
                        completion: @escaping @MainActor (ConfirmResponse) -> Void) -> ConfirmDialogPanel {
        let panel = hold(completion: completion) { ConfirmDialogPanel(above: anchor, completion: $0) }
        panel.contentView = NSHostingView(rootView: ConfirmDialogScene(copy: copy, covers: false) { [weak panel] in panel?.resolve($0) }
            .lookMaterialRoot(settings))
        panel.show()
        return panel
    }

    /// Keeps the panel `make` builds until it answers, then lets go of that one only and runs `completion`; any other open dialog
    /// stays held. It shows nothing, so a check can hold two.
    static func hold(completion: @escaping @MainActor (ConfirmResponse) -> Void,
                     _ make: (@escaping @MainActor (ConfirmResponse) -> Void) -> ConfirmDialogPanel) -> ConfirmDialogPanel {
        let id = UUID()
        let panel = make { response in
            held.removeAll { $0.id == id }
            completion(response)
        }
        held.append((id: id, panel: panel))
        return panel
    }

    /// No confirmation is on screen: one at a time is the rule.
    static var isFree: Bool { held.isEmpty }

    /// The last step of a review sheet (Clean, Uninstall): one confirmation, mapped once. With no window to hold it
    /// nothing runs, and `unavailable` says why. `ticked` runs before `finish` when the box in `copy` was ticked.
    static func confirmMove(_ copy: ConfirmationCopy, ticked: @escaping @MainActor () -> Void = {}, unavailable: @MainActor () -> Void,
                            finish: @escaping @MainActor (Bool) -> Void) {
        guard let window = hostWindow() else { unavailable(); return }
        present(copy, on: window) { answer($0, ticked: ticked, finish: finish) }
    }

    /// The tick is told before the run it belongs to starts. Only the action's own button confirms: an app's button does not.
    static func answer(_ response: ConfirmResponse, ticked: @MainActor () -> Void, finish: @MainActor (Bool) -> Void) {
        if response == .confirmTicked { ticked() }
        finish(response == .confirm || response == .confirmTicked)
    }

    /// `window` can take a confirmation now, whether or not the app is in front.
    static func canHost(_ window: NSWindow) -> Bool { isFree && window.isVisible && window.attachedSheet == nil }

    /// The window a confirmation can cover, or nil when none can take one now.
    static func hostWindow() -> NSWindow? {
        // A popover (the Ports list) can be the key window, but it is too small to hold a dialog; use the app's own window.
        // While the Clean review sheet is open it is the key window and the main window is occupied by it, so a
        // sheet is accepted too: the confirmation covers the review sheet, never the busy window.
        guard isFree, let window = [NSApp.keyWindow, NSApp.mainWindow].compactMap({ $0 }).first(where: { $0.isSheet || $0.canBecomeMain }),
              window.attachedSheet == nil else { return nil }
        return window
    }
}

/// The borderless panel that holds one dialog. Over a host it takes the host's frame and follows its size; closing the
/// host cancels. Every way out (a button, Return, Escape, the host closing) goes through `resolve`, which answers once.
final class ConfirmDialogPanel: NSPanel {
    /// Return, keypad Enter and Escape, the keys that pick Cancel wherever focus is.
    static let cancelKeyCodes: Set<UInt16> = [36, 76, 53]

    private weak var host: NSWindow?
    /// The window a standing panel sits above (the popover's); never a parent.
    private weak var anchor: NSWindow?
    private var completion: (@MainActor (ConfirmResponse) -> Void)?
    private var observers: [NSObjectProtocol] = []

    init(host: NSWindow?, completion: @escaping @MainActor (ConfirmResponse) -> Void) {
        self.host = host
        self.completion = completion
        super.init(contentRect: host?.frame ?? .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        configure()
    }

    /// A panel standing above `anchor` (`ConfirmDialog.present(_:above:)`): non-activating when there is one, so it takes the keys
    /// without bringing the app's windows forward.
    init(above anchor: NSWindow?, completion: @escaping @MainActor (ConfirmResponse) -> Void) {
        self.anchor = anchor
        self.completion = completion
        super.init(contentRect: .zero, styleMask: anchor == nil ? [.borderless] : [.borderless, .nonactivatingPanel], backing: .buffered,
                   defer: false)
        configure()
        collectionBehavior = Self.standingBehavior
    }

    /// A standing panel shows on the Space the user is on, over a full-screen app too, where the menu bar's popover opens: without it
    /// the question can land on another Space while the popover stays up waiting for it. A panel over a host follows its host instead.
    static let standingBehavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

    private func configure() {
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        // Above the popover, the popover's dark look (`lookAppearance`), as the window's own dialog takes the window's.
        appearance = host?.appearance ?? (anchor == nil ? nil : NSAppearance(named: .darkAqua))
    }

    /// Where a standing panel of `size` goes over `anchor`: centred on it, one level above it and never under a modal panel's level.
    static func standing(_ size: CGSize, over anchor: CGRect, level: NSWindow.Level) -> (frame: CGRect, level: NSWindow.Level) {
        let origin = CGPoint(x: (anchor.midX - size.width / 2).rounded(), y: (anchor.midY - size.height / 2).rounded())
        return (CGRect(origin: origin, size: size), NSWindow.Level(rawValue: max(NSWindow.Level.modalPanel.rawValue, level.rawValue + 1)))
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    static func cancels(_ event: NSEvent) -> Bool { event.type == .keyDown && cancelKeyCodes.contains(event.keyCode) }

    override func sendEvent(_ event: NSEvent) {
        if Self.cancels(event) { resolve(.cancel) } else { super.sendEvent(event) }
    }

    override func cancelOperation(_ sender: Any?) { resolve(.cancel) }

    var isResolved: Bool { completion == nil }

    func show() {
        if let host {
            setFrame(host.frame, display: false)
            host.addChildWindow(self, ordered: .above)
            let center = NotificationCenter.default
            observers = [
                center.addObserver(forName: NSWindow.didResizeNotification, object: host, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.followHost() }
                },
                center.addObserver(forName: NSWindow.willCloseNotification, object: host, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.resolve(.cancel) }
                },
            ]
            // A SwiftUI sheet can end without closing its window; its parent then posts that the sheet ended.
            if let parent = host.sheetParent {
                observers.append(center.addObserver(forName: NSWindow.didEndSheetNotification, object: parent, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.resolve(.cancel) }
                })
            }
        } else if let anchor {
            setContentSize(contentView?.fittingSize ?? .zero)
            let placed = Self.standing(frame.size, over: anchor.frame, level: anchor.level)
            setFrame(placed.frame, display: false)
            level = placed.level
        } else {
            setContentSize(contentView?.fittingSize ?? .zero)
            center()
            level = .modalPanel
            NSApp.activate()
        }
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; animator().alphaValue = 1 }
    }

    func resolve(_ response: ConfirmResponse) {
        guard let completion else { return }
        self.completion = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        host?.removeChildWindow(self)
        orderOut(nil)
        host?.makeKey()
        completion(response)
    }

    private func followHost() {
        guard let host else { return }
        setFrame(host.frame, display: true)
    }
}
