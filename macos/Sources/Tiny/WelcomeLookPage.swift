import AppKit
import SwiftUI

// The welcome page (LG-U10 to LG-U12, I1): `Choose a look`, the two previews side by
// side, `Continue` and one quiet line, in the main window the first time a fresh install opens on macOS 26. The page draws in Default
// whatever is picked; each preview carries its own look. Default is picked at first; a click on a preview, Left or Right moves the
// pick, and Tab moves it from the first choice to the second, then on to Continue; Continue or Return stores it; Esc or closing the
// window stores Default. A look stored in Settings meanwhile takes the page away. Logic in `FirstRunLook.swift`.
//
// Public API
//   FirstRunLookGate(firstRun:permissions:content:)
//                                         the welcome page while it shows, then its permission step (R6), else `content` (the app)
//   WelcomeLookPage(firstRun:backdrop:)   the page; `backdrop` nil reads the desktop picture, a scene passes `.drawn`

struct FirstRunLookGate<Content: View>: View {
    let firstRun: FirstRunLookState
    /// The permission step after the look (R6); nil shows the look step alone.
    var permissions: PermissionsState?
    @ViewBuilder let content: Content

    var body: some View {
        if firstRun.isShowing {
            WelcomeLookPage(firstRun: firstRun)
        } else if let permissions, permissions.welcomeStep {
            PermissionWelcomeStep(permissions: permissions)
        } else {
            content
        }
    }
}

struct WelcomeLookPage: View {
    @Bindable var firstRun: FirstRunLookState
    /// What the previews' window sits on; nil reads the person's desktop picture once the page shows.
    var backdrop: WelcomeLookBackdrop?
    @State private var read = WelcomeLookBackdrop.drawn
    @FocusState private var focus: AppLook?

    var body: some View {
        VStack(spacing: Theme.Space.s5) {
            Text("Choose a look").font(.scaled(.figure, weight: .semibold)).foregroundStyle(Theme.Look.ink)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Theme.Space.s5) {
                ForEach(AppLook.allCases, id: \.self) { look in
                    WelcomeLookChoice(look: look, picked: firstRun.pick == look, last: look == AppLook.allCases.last,
                                      backdrop: backdrop ?? read, focus: $focus) {
                        firstRun.pick = look
                        focus = look
                    } move: {
                        firstRun.movePick()
                        focus = firstRun.pick
                    }
                }
            }
            Button("Continue", action: firstRun.finish)
                .buttonStyle(WelcomeContinueStyle())
                .keyboardShortcut(.defaultAction)
            Text("You can change it in Settings.").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
        }
        .padding(Theme.Space.s6)
        .frame(minWidth: ProcessesView.minimumWidth, maxWidth: .infinity, minHeight: ProcessesView.minimumHeight, maxHeight: .infinity)
        .lookSurface(.panel)
        // Esc anywhere on the page is Default (I1), as is closing the window.
        .background(MenuShortcut(key: .escape, modifiers: [], disabled: false, action: firstRun.dismiss))
        .background(WindowCloseWatch(onClose: firstRun.dismiss))
        .defaultFocus($focus, firstRun.pick)
        .onAppear { focus = firstRun.pick }
        // A key that moved focus by other means (VoiceOver, Shift-Tab past the edge) moves the pick with it.
        .onChange(of: focus) { _, now in if let now { firstRun.pick = now } }
        .task { if backdrop == nil { read = await WelcomeLookBackdrop.current() } }
        // LG-U12: the page itself is Default, dark, in the new look, whatever the window around it was set to.
        .environment(\.lookMaterial, .solid)
        .environment(\.lookActive, true)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(Theme.Look.ink)
    }
}

/// One look: its preview, then its symbol, name and round tick. The whole of it is the hit area; it takes keyboard focus, which is
/// the pick, so the pick's ring is the focus and no focus ring is drawn.
private struct WelcomeLookChoice: View {
    let look: AppLook
    let picked: Bool
    /// The second choice: Tab goes on from it to Continue.
    let last: Bool
    let backdrop: WelcomeLookBackdrop
    let focus: FocusState<AppLook?>.Binding
    let pick: () -> Void
    let move: () -> Void
    @State private var hovering = false

    var body: some View {
        let frame = RoundedRectangle(cornerRadius: Theme.Radius.group)
        Button(action: pick) {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                WelcomeLookPreview(look: look, backdrop: backdrop)
                    .clipShape(frame)
                    .overlay {
                        frame.strokeBorder(picked ? Theme.Look.action : hovering ? Theme.Look.ink3 : Theme.Look.border,
                                           lineWidth: picked ? Theme.LookSize.pickedOutline : 1)
                    }
                HStack(spacing: Theme.Space.s2) {
                    Image(systemName: look.symbol).font(.icon(.small))
                    Text(look.title).font(.scaled(.label, weight: .semibold))
                    Spacer(minLength: 0)
                    LookTickBox(mark: picked ? .on : .off, round: true)
                }
                .foregroundStyle(picked || hovering ? Theme.Look.ink : Theme.Look.ink2)
                .padding(.horizontal, Theme.Space.s1)
            }
            .frame(width: WelcomeLookLayout.preview.width)
            .contentShape(Rectangle())
        }
        .buttonStyle(WelcomeChoiceStyle())
        .handCursor()
        .onHover { hovering = $0 }
        .focusable()
        .focused(focus, equals: look)
        .focusEffectDisabled()
        // Two looks: Left and Right move to the other, never on into the previews' pictures. Tab moves from the first to the
        // second, then goes on to Continue, so Full Keyboard Access reaches it; Shift-Tab goes back as the system moves focus.
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { _ in
            move()
            return .handled
        }
        .onKeyPress(keys: [.tab]) { press in
            guard !last, !press.modifiers.contains(.shift) else { return .ignored }
            move()
            return .handled
        }
        .animation(Theme.Motion.quick, value: picked)
        .animation(Theme.Motion.quick, value: hovering)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(look.title)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    }
}

/// A choice sinks a little while pressed, as the app's buttons do; not with Reduce Motion.
private struct WelcomeChoiceStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Pressed(configuration: configuration) }

    private struct Pressed: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? Theme.Motion.pressScale : 1)
                .animation(Theme.Motion.quick, value: configuration.isPressed)
        }
    }
}

/// `Continue`: the page's one filled button, at the forward action's height.
private struct WelcomeContinueStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        LookButtonFace(filled: true, lively: true, pressed: configuration.isPressed, height: LookButtonFace<EmptyView>.forwardHeight,
                       width: WelcomeLookLayout.continueWidth) { configuration.label }
            .handCursor()
    }
}

extension WelcomeLookLayout {
    /// `Continue`'s width, as the mock draws it.
    static let continueWidth: CGFloat = 220
}

extension AppLook {
    /// The symbol beside the look's name on the welcome page.
    fileprivate var symbol: String {
        switch self {
        case .standard: "square"
        case .liquidGlass: "drop"
        }
    }
}

/// Calls `onClose` when the window this view sits in starts to close; it stops watching when the view leaves the window. The Welcome
/// page's two steps use it.
struct WindowCloseWatch: NSViewRepresentable {
    let onClose: @MainActor () -> Void

    final class Probe: NSView {
        var onClose: (@MainActor () -> Void)?
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = window.map { window in
                NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.onClose?() }
                }
            }
        }

        isolated deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.onClose = onClose
        return probe
    }

    func updateNSView(_ probe: Probe, context: Context) { probe.onClose = onClose }
}
