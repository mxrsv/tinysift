import SwiftUI

/// The new look's frame blocks (NL-U03 to NL-U05, NL-U50): the card, the page header
/// with its range control and `Since`, the segmented control, the quiet and filled buttons, a chip and a state icon. Every page of the
/// new look draws with these; none writes its own copy.
extension View {
    /// NL-U04, LV-G1: every block is a card, a flat `cardBottom` with `cardEdge`, radius 12 (`LookSurfaceRole.card`).
    func lookCard() -> some View {
        lookSurface(.card, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
    }

    /// The five pages and the sidebar draw dark whatever the Appearance setting says (NL-U66).
    func lookAppearance() -> some View { environment(\.colorScheme, .dark).foregroundStyle(Theme.Look.ink) }
}

private struct LookActiveKey: EnvironmentKey { static let defaultValue = false }

private struct LookSearchShowingKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The window shows a new-look page: the sidebar and the window's shell take the new palette (NL-U02).
    var lookActive: Bool {
        get { self[LookActiveKey.self] }
        set { self[LookActiveKey.self] = newValue }
    }

    /// The search modal is over the window: a page's keyboard shortcuts (⌘R, ⌃⌘S) wait, as the page under the modal does not act.
    var lookSearchShowing: Bool {
        get { self[LookSearchShowingKey.self] }
        set { self[LookSearchShowingKey.self] = newValue }
    }
}

/// The page frame's numbers (NL-U03), snapped to `Theme.Space` (NL-U63): the mock's 18.5 side margin and 19 bottom margin are 20.
enum LookFrame {
    static let side = Theme.Space.s5
    static let bottom = Theme.Space.s5
    static let gap = Theme.Space.gap
    /// Under the top row (the mock's 15.5) and between the lower columns (13).
    static let underTop = Theme.Space.s4
    static let columns = Theme.Space.gap
    /// The widest the chart pages' content grows between its side margins (Overview, CPU, Memory, Network; the owner's pick of
    /// 2026-11-24 `rule=page`, `cap=1100`, `align=center`). A lane's chart is a
    /// fixed height, so in a window as wide as the screen it was 20 times as wide as tall and every peak a low hill.
    static let contentCap: CGFloat = 1100
}

extension View {
    /// A chart page's padded content, and its toolbar with it, no wider than `LookFrame.contentCap` and centred in a wider window.
    func lookContentCap() -> some View {
        frame(maxWidth: LookFrame.contentCap + 2 * LookFrame.side).frame(maxWidth: .infinity)
    }
}

/// NL-U03: a page's title, a line under it (Overview's attention line, NL-F16) and the page's controls (`Since HH:MM` while the
/// history is shorter than the picked range, the range control, the page menu), drawn as `LookPageToolbar`: the title, the line as its
/// status, the same controls. A page that names its status, menu and filled button draws `LookPageToolbar` itself.
struct LookPageHeader<Below: View, Controls: View>: View {
    let title: String
    @ViewBuilder var below: Below
    @ViewBuilder var controls: Controls

    /// The height the header takes: the toolbar's. `height` is ignored; it goes with its call sites.
    static func drawnHeight(_ height: CGFloat) -> CGFloat { LookToolbarLayout.drawn }

    var body: some View {
        LookPageToolbar(title: title) { below } controls: { controls }
    }
}

/// The range control (NL-F01, NL-F02): `15m`, `1h`, `6h`; a step that cannot be picked yet is dimmed, not focusable, and says on hover
/// when it opens.
struct LookRangeControl: View {
    @Binding var range: LookRange
    let covered: TimeInterval
    /// Handed to `LookSegmented`, which draws its own track's height; it goes with its call sites.
    var height = Theme.LookSize.control

    var body: some View {
        let drawn = LookRange.effective(range, covered: covered)
        LookSegmented(items: LookRange.allCases.map { step in
            LookSegmented<LookRange>.Item(id: step, title: step.title, enabled: step.isOpen(covered: covered), help: step.isOpen(covered: covered) ? nil : step.opensAfter)
        }, picked: drawn, label: "Range", height: height, minWidth: LookRangeControl.stepWidth, font: .base) { range = $0 }
    }

    /// A step's least width; look v2 controls (mock match, 2026-11-22): the mock's 38 (`.nseg b`, index.html:258).
    static let stepWidth = Theme.LookSize.segmentStep
}

/// `Since 13:02` beside the range control while the history is shorter than the picked range (NL-F03).
struct LookSince: View {
    let date: Date

    var body: some View {
        Text("Since \(date.formatted(date: .omitted, time: .shortened))").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
    }
}

/// A segmented control in the new look: the quiet capsule with no edge; the picked step is a neutral capsule (`pickStep`), never
/// `action` (tokens.md rule 6). Used for the range control and a table's kind tabs. Tab reaches each step that can be picked; Left and Right pick
/// the next one, dimmed steps skipped, and take focus with them (NL-U51, `LookKeyboard.step`). VoiceOver reads the control's name once,
/// then each step by its own name (NL-U52).
struct LookSegmented<ID: Hashable>: View {
    struct Item: Identifiable {
        let id: ID
        let title: String
        var enabled = true
        var help: String?
        /// A count after the title in quieter type (`Installed 16`).
        var count: String?
        /// What VoiceOver says for the step when the title and count do not say it.
        var spoken: String?
    }

    let items: [Item]
    let picked: ID
    /// The control's name for VoiceOver (`Range`, `Kind`).
    var label = "Kind"
    /// Ignored: the track's height is `segmentTrack` (or `segmentTrackCompact`); it goes with its call sites.
    var height = Theme.LookSize.smallControl
    var minWidth: CGFloat = 0
    var font = TypeScale.Step.label
    /// The 30 pt track with 24 pt steps of a control inside a card's body (mock `.g.sch .nseg`), else 34 with 28.
    var compact = false
    let pick: (ID) -> Void
    @FocusState private var focused: ID?
    @Environment(\.lookMaterial) private var material

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                let on = item.id == picked
                let spoken = LookKeyboard.spoken(title: item.spoken ?? [item.title, item.count].compactMap { $0 }.joined(separator: " "), enabled: item.enabled, opens: item.help)
                HStack(spacing: Theme.Space.s1) {
                    Text(item.title).font(.scaled(font, .value))
                    if let count = item.count {
                        Text(count).font(.scaled(.caption, .value)).numerals().foregroundStyle(on ? Theme.Look.pickedCount : Theme.Look.ink3)
                    }
                }
                .lineLimit(1)
                .foregroundStyle(item.enabled ? (on ? Theme.Look.ink : Theme.Look.stepInk(material)) : Theme.Look.ink3.opacity(LookSegmented.dimmed))
                .padding(.horizontal, Theme.LookSize.segmentPadding).frame(minWidth: minWidth).frame(maxHeight: .infinity)
                .background {
                    // Look v2 controls (mock match, 2026-11-22; mock diff S2, S6): a neutral capsule in both looks, in the toolbar and in
                    // a card alike (mock `.nseg b.on`, index.html:259-260).
                    if on {
                        Capsule().fill(Theme.Look.pickStep(material))
                    }
                }
                .help(item.help ?? "")
                .accessibilityLabel(spoken.label).accessibilityHint(spoken.hint ?? "")
                .modifier(LookActivation(enabled: item.enabled, cornerRadius: Theme.Radius.controlFace, keyed: ($focused, item.id), offIsButton: true) {
                    pick(item.id)
                })
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .onMoveCommand(perform: move)
        .accessibilityElement(children: .contain).accessibilityLabel(label)
        .padding(LookSegmented.inset)
        .frame(height: compact ? Theme.LookSize.segmentTrackCompact : Theme.LookSize.segmentTrack)
        // Look v2 (mock diff S7): the track is the quiet capsule with no edge (mock `.nc.nseg`, index.html:249, :257).
        .lookSurface(.control(.flat), in: RoundedRectangle(cornerRadius: Theme.Radius.controlFace))
    }

    static var dimmed: Double { 0.45 }
    static var inset: CGFloat { Theme.LookSize.segmentInset }

    /// Left and Right: the next step that can be picked, from the focused one (else the picked one); Up and Down belong to the page.
    private func move(_ direction: MoveCommandDirection) {
        guard direction == .left || direction == .right,
              let next = LookKeyboard.step(from: focused ?? picked, in: items.map { ($0.id, $0.enabled) }, forward: direction == .right) else { return }
        pick(next)
        focused = next
    }
}

/// A control that takes the click, the keys and the hand only while it can act (NL-U50, NL-U55): a button, a segmented step, an area, a
/// Smart Clean control. `keyed` binds its focus so the arrow keys can move it; `offIsButton` keeps the button trait while it cannot act;
/// `keepsPanel` leaves an open detail panel open when it is pressed.
struct LookActivation<ID: Hashable>: ViewModifier {
    let enabled: Bool
    var cornerRadius = Theme.Radius.control
    var keyed: (focus: FocusState<ID?>.Binding, id: ID)?
    var keepsPanel = false
    var offIsButton = false
    /// A filled face: its focus is the hover step, since the focus tint over the action blue would drop its label under 4.5:1.
    var filledFace = false
    /// A filled face's owner hears the keyboard tint show or go, to draw its lit step: the hover-step tint over the action blue is
    /// faint, so the face itself steps to `actionLit` as well (`LookButtonFace.lit`).
    var focusLit: Binding<Bool>?
    /// The second click of a double click does this instead of `action`; nil: every click is `action`.
    var onDoubleClick: (() -> Void)?
    let action: () -> Void
    @Environment(\.lookMaterial) private var material

    @ViewBuilder func body(content: Content) -> some View {
        let tint = filledFace ? Theme.Look.hover(material) : Theme.Look.focus(material)
        let shown: ((Bool) -> Void)? = filledFace ? focusLit.map { binding in { binding.wrappedValue = $0 } } : nil
        if enabled {
            if let keyed {
                content.statsActivatable(cornerRadius: cornerRadius, focusTint: tint, focus: keyed.focus, id: keyed.id, focusShown: shown,
                                         onDoubleClick: onDoubleClick, action: action)
            } else if keepsPanel {
                content.statsActivatable(cornerRadius: cornerRadius, focusTint: tint, focusShown: shown, onDoubleClick: onDoubleClick, action: action)
                    .keepsDetailPanelOpen()
            } else {
                content.statsActivatable(cornerRadius: cornerRadius, focusTint: tint, focusShown: shown, onDoubleClick: onDoubleClick, action: action)
            }
        } else if offIsButton {
            content.accessibilityAddTraits(.isButton)
        } else {
            content
        }
    }
}

/// NL-U05's drawing of a text button, apart from its click: `LookButton` draws it, and so does every older button style. A face is `quiet` with a `border` edge, or `filled` in `action`, or carries its own `fill` (a destructive button: the
/// new look has none), or is `bare` (a text button with no fill). `lively` adds what `LookButton` lacks: a hover step and a pressed step.
/// A button that cannot act reads `ink3` on `quiet`, never dimmed.
struct LookButtonFace<Label: View>: View {
    var filled = false
    /// The face's own fill in place of `action`, and what it turns while pressed.
    var fill: Color?
    var pressedFill: Color?
    var bare = false
    /// The label's colour in place of `ink` (a quiet or bare face) or `onFill` (a filled one).
    var ink: Color?
    var lively = false
    var pressed = false
    /// Keyboard focus or any other reason to show the hover step, on a lively face or not.
    var lit = false
    /// Whether it can act, when the button does not read the environment's `isEnabled`.
    var enabled: Bool?
    var height = Theme.LookSize.control
    var width: CGFloat?
    var fills = false
    var font: TypeScale.Step?
    @ViewBuilder let label: Label
    @Environment(\.isEnabled) private var environmentEnabled
    @State private var hovering = false

    /// The forward action's height; a dialog's buttons are `Theme.LookSize.cardFilledButton`.
    static var forwardHeight: CGFloat { 36 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.controlFace)
        let on = enabled ?? environmentEnabled
        let solid = (filled || fill != nil) && on
        let stepped = on && ((lively && hovering) || lit)
        let down = lively && on && pressed
        label
            .font(.scaled(font ?? .label, .value))
            .foregroundStyle(solid ? ink ?? Theme.Look.onFill : !on ? Theme.Look.ink3 : bare ? (stepped ? Theme.Look.ink : ink ?? Theme.Look.ink2) : ink ?? Theme.Look.ink)
            .padding(.horizontal, Theme.Space.s3)
            .frame(width: width, height: height)
            .frame(maxWidth: fills ? .infinity : nil)
            // A face with its own fill carries a state colour (destructive, a tone), solid in every look; the rest name a role.
            .background(solid ? ownFill(down: down) ?? .clear : .clear, in: shape)
            .lookSurface(surface(solid: solid, stepped: stepped, down: down), in: shape)
            .overlay { if fill != nil && solid && stepped && !down { shape.fill(Theme.Look.hover) } }
            .modifier(LookFaceReach(lively: lively, shape: shape, hovering: $hovering))
    }

    private func ownFill(down: Bool) -> Color? {
        guard let fill else { return nil }
        return down ? pressedFill ?? fill : fill
    }

    private func surface(solid: Bool, stepped: Bool, down: Bool) -> LookSurfaceRole {
        if solid {
            if fill != nil { return .control(.bare) }
            return .primary(down ? .pressed : stepped ? .lit : .action)
        }
        if bare { return .control(down || stepped ? .bareLit : .bare) }
        return .control(down || stepped ? .lit : .quiet)
    }
}

/// The part of a lively face that reaches past its fill: the whole shape takes the pointer, and the pointer sets the hover step.
private struct LookFaceReach: ViewModifier {
    let lively: Bool
    let shape: RoundedRectangle
    @Binding var hovering: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if lively { content.contentShape(shape).onHover { hovering = $0 } } else { content }
    }
}

/// NL-U05: the quiet button, `quiet` fill and a `border` edge; and the one filled button of a page, in `action`.
struct LookButton: View {
    enum Kind { case quiet, filled }

    let title: String
    var kind = Kind.quiet
    var symbol: String?
    /// A symbol before the title, as a detail card's actions draw it (mock `dd-bt`).
    var leading: String?
    /// The leading symbol's colour in place of the title's: a state tone, as `Review Permissions`' warning lock (R12).
    var leadingTint: Color?
    var height = Theme.LookSize.control
    var width: CGFloat?
    /// The button takes the width it is offered: a detail card's actions.
    var fills = false
    /// The title's type in place of the kind's: a detail card's actions are `body`.
    var font: TypeScale.Step?
    /// A text button with no fill (mock `.nc.bare`, index.html:251): `Pick all`, `Show N more`.
    var bare = false
    /// The title's and symbols' colour in place of `ink` while the button can act: the Applications table's red `Uninstall…` (A7).
    var ink: Color?
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var focusLit = false

    var body: some View {
        // `lively`: the hover step every control has (DESIGN.md "Hover lifts the face"); the face ignores it while it cannot act.
        LookButtonFace(filled: kind == .filled, bare: bare, ink: ink, lively: true, lit: focusLit, height: height, width: width, fills: fills, font: font) {
            HStack(spacing: Theme.Space.s2) {
                if let leading { Image(systemName: leading).font(.icon(.small)).foregroundStyle(leadingTint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.foreground)) }
                Text(title).lineLimit(1)
                if let symbol { Image(systemName: symbol).font(.icon(.small)) }
            }
        }
        .modifier(LookActivation<Int>(enabled: enabled, cornerRadius: Theme.Radius.controlFace, filledFace: kind == .filled, focusLit: $focusLit,
                                      action: action))
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityAddTraits(.isButton)
    }
}

/// A round, borderless icon button: the search icon on a table's title row, a table's or page's `⋯`.
struct LookIconButton: View {
    let symbol: String
    let label: String
    var boxed = false
    /// The face's height: the toolbar's and the floating notice's are `LookToolbarLayout.control`, a 28 pt hit area at least.
    var height = LookIconButton.defaultHeight
    /// The symbol's colour; the quiet grey for a secondary control that must not compete with its card's figure.
    var tint = Theme.Look.ink
    let action: () -> Void
    @Environment(\.lookMaterial) private var material
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        LookIconFace(symbol: symbol, boxed: boxed, height: height, lit: hovering && enabled, tint: tint)
            .onHover { hovering = $0 }
            .statsActivatable(cornerRadius: Theme.Radius.controlFace, focusTint: Theme.Look.focus(material), action: action)
            .accessibilityLabel(label)
    }

    /// The default face: a 28 pt hit area at least (BM8).
    static let defaultHeight = Theme.LookSize.iconButton
}

/// The drawing of a round icon control: the symbol in a face as wide as it is high, and when `boxed` the quiet circle. It does not take
/// the click: `LookIconButton` and `LookMenuButton` add that.
struct LookIconFace: View {
    let symbol: String
    var boxed = false
    /// Ignored: every face is as wide as it is high; it goes with its call sites.
    var square = false
    /// The face's height, and its width when not boxed: the toolbar's controls are `LookToolbarLayout.control`.
    var height = Theme.LookSize.control
    /// The pointer is over it: the soft fill an icon shows on hover only, one step up for a boxed face.
    var lit = false
    var tint = Theme.Look.ink
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        // Look v2 controls (mock match, 2026-11-22; mock diff S6, S7): a boxed face is the quiet circle (mock `.nc.ib`, index.html:251).
        Image(systemName: symbol).font(.icon(.medium, weight: .medium)).foregroundStyle(enabled ? tint : Theme.Look.iconOff)
            .frame(width: height, height: height)
            .lookSurface(.control(boxed ? (lit ? .lit : .quiet) : (lit ? .bareLit : .bare)),
                         in: RoundedRectangle(cornerRadius: Theme.Radius.controlFace))
    }
}

/// A neutral chip (open question 7): Cleanup's `1.8 GB found`, a `Running` chip.
struct LookChip: View {
    let text: String
    /// A symbol before the words, for a chip that had one.
    var symbol: String?
    /// Monospaced type, for a port or a path.
    var mono = false
    /// What VoiceOver says when it differs from `text` (a floor's `+` is "at least").
    var spoken: String?

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            if let symbol { Image(systemName: symbol).font(.icon(.small)).accessibilityHidden(true) }
            Text(text).font(.scaled(.caption, .value)).fontDesign(mono ? .monospaced : .default).lineLimit(1)
                .accessibilityLabel(spoken ?? text)
        }
        .foregroundStyle(Theme.Look.ink2)
        .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
        // Look v2 controls (mock match, 2026-11-22; mock diff S6): a capsule.
        .background(Theme.Look.quiet, in: RoundedRectangle(cornerRadius: Theme.Radius.pill))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.pill).strokeBorder(Theme.Look.controlEdge))
    }
}

/// `Running` beside an app's name (NL-F41, NL-F42): a dot and the word in `ok`, so the state has a word, never colour alone (NL-U53).
struct LookRunningChip: View {
    var body: some View {
        // Look v2 controls (mock match, 2026-11-22; mock diff S14): the dot and the word in `ok`, no fill (mock `.run`, index.html:406).
        HStack(spacing: Theme.Space.s1) {
            Circle().fill(Theme.Look.ok).frame(width: Theme.LookSize.runDot, height: Theme.LookSize.runDot)
            Text("Running").font(.scaled(.caption, .text)).lineLimit(1)
        }
        .foregroundStyle(Theme.Look.ok)
        .frame(height: Theme.LookSize.runChip)
        .fixedSize()
    }
}

/// `LookRunningChip` in a row with no room for the word: the dot alone, `Running` as its label (the chip's fallback beside a name).
struct LookRunningDot: View {
    var body: some View {
        Circle().fill(Theme.Look.ok).frame(width: Theme.LookSize.runDot, height: Theme.LookSize.runDot)
            .padding(Theme.Space.s1).fixedSize()
            .accessibilityLabel("Running")
    }
}

/// NL-F06, NL-U53: a reading in a state shows a coloured state icon beside its label, never colour alone.
struct LookStateIcon: View {
    let severity: Severity

    var body: some View {
        switch severity {
        case .normal: EmptyView()
        case .warning: Image(systemName: "exclamationmark.triangle.fill").font(.icon(.small)).foregroundStyle(Theme.Look.warning)
                .accessibilityLabel("Warning")
        case .critical: Image(systemName: "exclamationmark.octagon.fill").font(.icon(.small)).foregroundStyle(Theme.Look.critical)
                .accessibilityLabel("Critical")
        }
    }
}

extension Severity {
    /// A figure's colour in the new look: `ink` while fine, else the state's (NL-F06).
    var lookInk: Color {
        switch self {
        case .normal: Theme.Look.ink
        case .warning: Theme.Look.warning
        case .critical: Theme.Look.critical
        }
    }
}

/// A tick box (NL-U50): `r-small`, an `action` fill when ticked, a dash when partly ticked. Smart Clean's new page draws it; Overview
/// has none (NL-F60).
struct LookTickBox: View {
    let mark: SmartCleanCard.Mark
    /// A round tick: one choice of several, as the welcome page's looks, where a box would read as a list to tick.
    var round = false
    /// Look v2 controls (mock match, 2026-11-22; mock diff S11): the mock's pick circle, 16 pt with a white 35% edge while off (mock
    /// `.pk`, index.html:382-383).
    var pickCircle = false
    /// The Review modal's smaller box (RM7).
    var compact = false

    var body: some View {
        if circle { face(Circle()) } else { face(RoundedRectangle(cornerRadius: Theme.Radius.small)) }
    }

    private var circle: Bool { round || picks }
    private var picks: Bool { pickCircle }
    private var side: CGFloat { compact ? Theme.LookSize.modalTick : Self.side }

    private func face(_ shape: some InsettableShape) -> some View {
        ZStack {
            if mark == .off {
                shape.strokeBorder(picks ? Theme.Look.pickCircleEdge : Theme.Look.ink3, lineWidth: Self.edge)
            } else {
                shape.fill(Theme.accentFill)
                Image(systemName: mark == .on ? "checkmark" : "minus").font(.icon(.micro, .title)).foregroundStyle(Theme.accentInk)
            }
        }
        .frame(width: picks ? Theme.LookSize.pickCircle : side, height: picks ? Theme.LookSize.pickCircle : side)
        .accessibilityHidden(true)
    }

    static let side: CGFloat = 15
    static let edge: CGFloat = 1.5
}
