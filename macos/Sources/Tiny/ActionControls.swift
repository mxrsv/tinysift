import AppKit
import SwiftUI
import TinyEngine

/// Menu items shared by the row context menus, the inspector `⋯` menus and the Ports tile.
@MainActor enum ActionItems {
    @ViewBuilder static func app(_ group: AppGroup, actions: ActionState) -> some View {
        switch AppQuit.resolve(group) {
        case .ready(let target) where !actions.isRunning:
            Button(AppQuitLabel.title(for: group.name)) { actions.request(app: target) }
        case .ready:
            unavailable(ActionCopy.busy.text)
        case .unavailable(let reason):
            unavailable(reason)
        }
        Divider()
        bundleItems(group)
    }

    /// Reveal and Copy Path for an app bundle, also used by the inspector `⋯` menu.
    @ViewBuilder static func bundleItems(_ group: AppGroup) -> some View {
        reveal(group.bundlePath, title: "Reveal in Finder")
        Button("Copy Path") { group.bundlePath.map(Finder.copy) }.disabled(group.bundlePath == nil)
    }

    @ViewBuilder static func process(_ process: FfiProcessInfo, actions: ActionState) -> some View {
        if let reason = ActionCopy.eligibility(process) ?? (actions.isRunning ? ActionCopy.busy.text : nil) {
            unavailable(reason)
        } else {
            Button("Quit") { actions.request(process, kind: .graceful) }
            Button("Force Quit…") { actions.request(process, kind: .force) }
        }
        Divider()
        processItems(process)
    }

    @ViewBuilder static func processItems(_ process: FfiProcessInfo) -> some View {
        reveal(process.executablePath, title: "Reveal Executable in Finder")
        Button("Copy PID") { Finder.copy(String(process.pid)) }
    }

    @ViewBuilder static func group(_ group: AppGroup, actions: ActionState) -> some View {
        if group.isApplication { app(group, actions: actions) }
        else if let member = group.members.first { process(member, actions: actions) }
    }

    static func unavailable(_ reason: String) -> some View {
        Button("Quit unavailable — \(reason)") {}.disabled(true)
    }

    @ViewBuilder private static func reveal(_ path: String?, title: String) -> some View {
        if let path = Finder.existing(path) {
            Button(title) { Finder.reveal(path) }
        } else {
            Button("\(title) (path unavailable)") {}.disabled(true)
        }
    }
}

/// A 28 pt, 8 pt-radius button for text actions: neutral by default, `primary` is the near-white / near-black face,
/// `secondary` an outline, `destructive` red (Force Quit and final confirmations only). A disabled one dims instead of disappearing.
struct PillButtonStyle: ButtonStyle {
    enum Tone { case neutral, primary, secondary, destructive }
    var tone: Tone = .neutral

    func makeBody(configuration: Configuration) -> some View { PillLabel(configuration: configuration, tone: tone) }

    private struct PillLabel: View {
        let configuration: ButtonStyleConfiguration
        let tone: Tone
        @Environment(\.isEnabled) private var enabled

        private var fill: Color {
            switch tone {
            case .neutral: configuration.isPressed ? Theme.Track.quietHover : Theme.Soft.quiet
            case .primary: configuration.isPressed ? Theme.forwardPressed : Theme.forwardFill
            case .secondary: configuration.isPressed ? Theme.Soft.hover : .clear
            case .destructive: configuration.isPressed ? Theme.destructivePressed : Theme.destructiveFill
            }
        }

        private var ink: AnyShapeStyle {
            switch tone {
            case .neutral, .secondary: AnyShapeStyle(Theme.text)
            case .primary: AnyShapeStyle(Theme.forwardInk)
            case .destructive: AnyShapeStyle(.white)
            }
        }

        var body: some View {
            lookFace
        }

        /// The new look's face: primary is the filled one, destructive keeps its red, the rest are quiet.
        private var lookFace: some View {
            LookButtonFace(filled: tone == .primary, fill: tone == .destructive ? Theme.destructiveFill : nil,
                           pressedFill: Theme.destructivePressed, lively: true, pressed: configuration.isPressed) { configuration.label }
                .handCursor()
        }
    }
}

/// The one forward action on a screen (Capsule): a 36 pt pill with the neutral face (near-white on dark, near-black on
/// light), a semibold label and a leading `symbol`. Hover lifts the face; a press scales and darkens it. Disabled is a flat
/// outlined face with a muted label. Reduced motion drops the scale and keeps only the `quick` fill crossfade. With a `tone`
/// (Clean's, so the button matches its sidebar card) the enabled face is the tone's tinted fill with a tone outline and a
/// tone-coloured label and symbol. Disabled stays flat and outlined.
struct ForwardButtonStyle: ButtonStyle {
    let symbol: String
    var tone: StatusTone?

    func makeBody(configuration: Configuration) -> some View { ForwardLabel(configuration: configuration, symbol: symbol, tone: tone) }

    private struct ForwardLabel: View {
        let configuration: ButtonStyleConfiguration
        let symbol: String
        let tone: StatusTone?
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovering = false

        var body: some View {
            lookFace
        }

        /// The new look's filled face at the forward action's height; a tone (Clean's) gives the face its tinted fill.
        private var lookFace: some View {
            let pressed = configuration.isPressed && enabled
            let tinted = enabled ? tone : nil
            return LookButtonFace(filled: tinted == nil, fill: tinted?.fill, ink: tinted?.text, lively: true, pressed: configuration.isPressed,
                                  height: LookButtonFace<EmptyView>.forwardHeight) {
                HStack(spacing: Theme.Space.s2) {
                    Image(systemName: symbol).font(.icon(.small, weight: .semibold)).accessibilityHidden(true)
                    configuration.label.lineLimit(1)
                }
            }
            .scaleEffect(pressed && !reduceMotion ? Theme.Motion.pressScale : 1)
            .animation(Theme.Motion.quick, value: pressed)
            .handCursor()
        }

        private func face(_ tinted: StatusTone?, enabled: Bool, pressed: Bool, lit: Bool) -> Color {
            guard enabled else { return Theme.Soft.quiet }
            if let tinted { return pressed || lit ? tinted.lit.opacity(0.28) : tinted.fill }
            return pressed ? Theme.forwardPressed : lit ? Theme.forwardHover : Theme.forwardFill
        }
    }
}

/// The `⋯` button of a menu of secondary actions: the new look's boxed icon face.
struct MoreMenuLabel: View {
    var body: some View {
        LookIconFace(symbol: "ellipsis", boxed: true, square: true).contentShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
    }
}

/// The shortcut of an action whose visible control is a `⋯` menu item: a menu item answers its key only while the menu
/// is open, so this invisible button holds the key all the time, enabled exactly when the item is.
struct MenuShortcut: View {
    let key: KeyEquivalent
    var modifiers: EventModifiers = .command
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button("", action: action).keyboardShortcut(key, modifiers: modifiers).disabled(disabled)
            .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
    }
}

extension View {
    /// The `⋯` menus: a plain button that opens the menu, without the pop-up arrow.
    func moreMenuStyle() -> some View { menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().handCursor() }
}

/// Cancel and the sheet's one forward action, the same in every review sheet (Clean, Apps).
struct ReviewSheetFooter: View {
    let moveTitle: String
    /// The forward button's symbol: trash to move, sparkles to clean.
    var symbol = "trash"
    let canMove: Bool
    let cancel: @MainActor () -> Void
    let move: @MainActor () -> Void

    var body: some View {
        HStack {
            Button("Cancel", action: cancel).buttonStyle(PillButtonStyle()).keyboardShortcut(.cancelAction)
            Spacer()
            Button(moveTitle, action: move).buttonStyle(ForwardButtonStyle(symbol: symbol)).disabled(!canMove)
        }
    }
}

