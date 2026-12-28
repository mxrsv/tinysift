import AppKit
import SwiftUI

// Surface roles (section 8): a block names the role its surface plays, never a fill,
// so one place decides how each role draws. In `solid` (Default) every role draws the fill it had before roles existed; in `glass`
// (Liquid Glass, `lookMaterial`) the same roles draw the system's glass (I7). A role carries both faces, picked from the few below,
// never a colour handed in by the caller. This file is the only one that calls the system's glass (`scripts/test-native.sh`).
//
// On glass: the shell is the window's own background, the desktop through `NSGlassEffectView` (a SwiftUI glass only bends what is
// inside the window); the panel is only a shade over the shell's glass, so a card has the desktop behind it, not a second glass
// (a glass panel left each card a flat shade to bend, 2026-11-20). Glass stays on the sidebar, the toolbar's controls and menus and what
// floats (LV-G2): what floats and a control where `lookGlassControls` is set are SwiftUI's `glassEffect`, controls interactive and in a
// capsule; a control in the content draws its solid face on Liquid Glass too, and the primary button stays solid (LG-U07). No surface
// on glass draws Default's 1 pt edge: the glass draws its own, and the sidebar and the cards draw none (owner, 2026-11-22: "không cần
// dùng border"). The sidebar is the system's sidebar blur under a shade, clipped to its shape, with no lit edge; a card is a solid
// plate one step above the page (LV-G1) whose edge shows only under Increase Contrast.
// A page's whole-background fill is clear on glass: the window's panel shades the shell once. A sheet's or a popover's whole
// background sits on the system's own glass, unshaded, so it draws `Glass.floating` over it.
//
// Public API
//   LookSurfaceRole                          a surface's kind (`shell`, `panel`, `card`, `control`, `floating`, `primary`) and its
//                                            Default face
//   .shell                                   the window around the panel, the sidebar included; Settings' window and sidebar too
//   .shell(.sidebar)                         look v2's floating sidebar card (`LookSidebar.swift`)
//   .panel, .panel(.sticky | .popover)
//                                            the panel a page sits on, Settings' content pane too; a sticky row over content scrolling
//                                            under it; the menu bar popover's page
//   .card, .card(.well | .toned)             a card; a sunk well in a card or sheet; a card whose caller draws its edge (a tone's,
//                                            or the card's through `lookEdge`)
//   .control, .control(.lit | .flat | .bare | .bareLit | .well)
//                                            a secondary control's face: quiet, its hover and press step, quiet without its edge
//                                            (a segmented control's track), no fill, no fill lit, a text field's well
//   .floating, .floating(.deep | .raised | .sheet | .notice | .panel)
//                                            what floats over a page: the card's fill, the deeper or the raised flat fill with an
//                                            edge, a sheet's or popover's whole background, the floating notice (`field`), a
//                                            detail panel laid over a page's content
//   .board(.window | .strip | .sheet | .popover | .inset)
//                                            the widget board's surfaces (spec 2026-12-13-widget-board, D336): solid whatever the look
//                                            while `BoardGlassSwitch` is off
//   .primary, .primary(.lit | .pressed | .deep)
//                                            the one filled button: action, its hover and press steps, Smart Clean's (`deepTop` to
//                                            `deepBottom`)
//   View.lookSurface(_:in:clips:)            draws the role's surface behind the view, in the shape, and its edge over it; `clips`
//                                            clips the view and its fill to the shape before the edge
//   View.lookSurface(_:)                     fills the view's whole background, safe area included: a page, a sheet, a sticky row
//   View.lookEdge(_:in:)                     the role's Default edge alone, over the view; none on glass
//   View.lookPresentationSurface(_:)         a popover's background
//   View.lookPanel(cornerRadius:)            the window's content panel: `panel` clipped to its rounded shape
//   View.lookCastShadow(radius:x:y:)         a floating surface's cast shadow, none on glass
//   View.boardStripSurface()                 a board strip: its fill and, on solid, its deep shadow
//   View.lookGlassGroup(spacing:)            sibling glass controls sampled together (`GlassEffectContainer`); nothing on solid
//   EnvironmentValues.drawsSystemGlass       false in an offscreen scene render, where glass draws its tint flat
//   EnvironmentValues.shellShowsDesktop      false in a picture of the window inside a view: the shell's glass bends the view behind it
//   EnvironmentValues.lookGlassControls      true where a control may be glass: the toolbar (LV-G2)
//   LookSurfaceRole.controlsGlass(_:scope:)  a control draws glass here: on Liquid Glass, only in `scope`
//
// Look v2 (LV-G1, LV-G2): a card is a flat `cardBottom` with no edge in Default and a solid plate on
// Liquid Glass, one step above the page in both.

struct LookSurfaceRole: Equatable {
    enum Kind { case shell, panel, card, control, floating, primary }
    enum Shell { case window, sidebar }
    enum Panel { case page, sticky, popover }
    enum Card { case raised, well, toned }
    enum Control { case quiet, lit, flat, bare, bareLit, well }
    enum Floating { case card, deep, raised, sheet, notice, panel }
    enum Primary { case action, lit, pressed, deep }
    enum Board { case window, strip, sheet, popover, inset }

    let kind: Kind
    fileprivate let face: LookSolidFace
    fileprivate let glass: LookGlassFace

    private init(_ kind: Kind, _ fill: LookSolidFace.Fill, edge: Color? = nil, glass: LookGlassFace) {
        self.kind = kind
        face = LookSolidFace(fill: fill, edge: edge)
        self.glass = glass
    }

    /// The window around the panel, the sidebar included.
    static let shell = shell(.window)
    /// The rounded panel a page sits on, and what a page paints over it.
    static let panel = panel(.page)
    /// A card or tile (LV-G1): a flat `cardBottom` with `cardEdge`, a solid plate on Liquid Glass.
    static let card = card(.raised)
    static let control = control(.quiet)
    static let floating = floating(.card)
    static let primary = primary(.action)

    /// Settings draws the same shell as the main window (SW6).
    static func shell(_ face: Shell) -> Self {
        switch face {
        case .window: Self(.shell, .color(Theme.Look.sidebar), glass: .window)
        // Look v2's floating sidebar (mock `.nsb`): `group` in Default, the system's sidebar blur under a grey shade on Liquid Glass, with
        // no edge: not the system glass, whose lit edge was thick and bright.
        case .sidebar: Self(.shell, .color(Theme.Look.cardBottom),
                            glass: .blurred(shade: Theme.Look.Glass.sidebarCard, material: Theme.Look.Glass.sidebarMaterial))
        }
    }

    /// A page's fill is clear on glass, where the window's panel is the glass under it; a sticky row keeps a shade, so what scrolls
    /// under it does not show through its text. The menu bar popover's page sits on the system popover's glass, not on a panel, so
    /// as a whole background it takes the floating shade. Settings' pane is the page.
    static func panel(_ face: Panel) -> Self {
        switch face {
        case .page: Self(.panel, .color(Theme.Look.page), glass: .tint(Theme.Look.Glass.content))
        case .sticky: Self(.panel, .color(Theme.Look.page), glass: .tint(Theme.Look.Glass.sticky))
        case .popover: Self(.panel, .color(Theme.Look.page), glass: .glass(shade: Theme.Look.Glass.floating))
        }
    }

    static func card(_ face: Card) -> Self {
        if face != .well {
            // LV-G1, LV-G2: flat, one step above the page; on Liquid Glass a solid plate, never the system's glass.
            return Self(.card, .color(Theme.Look.cardBottom), edge: face == .raised ? Theme.Look.cardEdge : nil,
                        glass: .plate(Theme.Look.Glass.plate, edge: Theme.Look.Glass.plateEdge))
        }
        return Self(.card, .color(Theme.Look.sunk), glass: .tint(Theme.Look.Glass.well))
    }

    /// On glass a control with a face is an interactive glass capsule; one with no fill stays bare.
    static func control(_ face: Control) -> Self {
        switch face {
        // Look v2 controls (mock match, 2026-11-22; mock diff S7): the quiet face and its hover step have no edge unless Increase
        // Contrast is on (`controlEdge`, mock `.nc`, index.html:248-250).
        case .quiet: Self(.control, .color(Theme.Look.quiet), edge: Theme.Look.controlEdge, glass: .glass(interactive: true))
        case .lit: Self(.control, .color(Theme.Look.quietHover), edge: Theme.Look.controlEdge,
                        glass: .glass(tint: Theme.Look.Glass.hover, interactive: true))
        // End look v2 controls.
        case .flat: Self(.control, .color(Theme.Look.quiet), glass: .glass(interactive: true))
        case .bare: Self(.control, .color(.clear), glass: .clear)
        case .bareLit: Self(.control, .color(Theme.Look.quietHover), glass: .tint(Theme.Look.Glass.hover))
        case .well: Self(.control, .color(Theme.Look.field), edge: Theme.Look.hairline, glass: .glass(interactive: true))
        }
    }

    static func floating(_ face: Floating) -> Self {
        switch face {
        case .card: Self(.floating, .cardGradient, edge: Theme.Look.border, glass: .glass())
        case .deep: Self(.floating, .color(Theme.Look.cardBottom), edge: Theme.Look.border, glass: .glass())
        case .raised: Self(.floating, .color(Theme.Look.cardTop), edge: Theme.Look.border, glass: .glass())
        case .sheet: Self(.floating, .color(Theme.Look.cardBottom), glass: .glass())
        // Mock `.lgtoast-in`: `field` with a faint edge; glass on Liquid Glass.
        case .notice: Self(.floating, .color(Theme.Look.field), edge: Theme.Look.hairline, glass: .glass())
        // A detail panel laid over a page's content (`statsDetailOverlay`): a card's face in Default, where a card is opaque. On
        // Liquid Glass it keeps that solid face, no glass and no blur (owner, 2026-11-22; LV-G2): a card there is a plate, white at
        // 5%, made to sit on the page, and over content it let the page's cards show through the panel.
        case .panel: Self(.floating, card(.raised).face.fill, edge: card(.raised).face.edge, glass: .solid)
        }
    }

    /// The widget board (D336). Its window is a standard material and its strips a shade: Apple keeps Liquid Glass out of the content
    /// and an app's background. What floats, a sheet and a popover, is the system's glass. A tile stays its solid self (`BoardTile`).
    /// `inset` is a panel inside a sheet, which would be glass on glass.
    static func board(_ face: Board) -> Self {
        let on = BoardGlassSwitch.isOn
        return switch face {
        case .window: Self(.shell, .color(Theme.Look.Board.window),
                           glass: on ? .blurred(shade: Theme.Look.Glass.boardWindow, material: Theme.Look.Glass.boardMaterial) : .solid)
        case .strip: Self(.card, .color(Theme.Look.Board.strip), glass: on ? .tint(Theme.Look.Glass.boardStrip) : .solid)
        case .sheet: Self(.floating, .color(Theme.Look.Board.sheetFill), glass: on ? .glass(shade: Theme.Look.Glass.boardFloating) : .solid)
        case .popover: Self(.floating, .color(Theme.Look.Board.popover), glass: on ? .glass(shade: Theme.Look.Glass.boardFloating) : .solid)
        case .inset: Self(.card, .color(Theme.Look.Board.sheet), glass: on ? .tint(Theme.Look.Glass.well) : .solid)
        }
    }

    /// LG-U07: the one filled button stays solid in both looks.
    static func primary(_ face: Primary) -> Self {
        switch face {
        case .action: Self(.primary, .color(Theme.Look.action), glass: .solid)
        case .lit: Self(.primary, .color(Theme.Look.actionLit), glass: .solid)
        case .pressed: Self(.primary, .color(Theme.Look.actionPressed), glass: .solid)
        // Look v2 (LV-C3): the mock's Clean is the flat action fill, so both ends are `action` there.
        case .deep: Self(.primary, .gradient(top: Theme.Look.deepTop, bottom: Theme.Look.deepBottom), glass: .solid)
        }
    }
}

extension LookSurfaceRole {
    /// What the role draws on glass as a whole background (`lookSurface(_:)`): its tint, the floating shade for a surface that sits
    /// on the system's own glass (a sheet, a popover's page), or nothing.
    fileprivate var shadeBehind: Color? {
        switch glass {
        // A page's fill sits on the window's panel, which draws the shade already.
        case .tint where self == .panel(.page): nil
        case .tint(let color): color
        case .plate(let fill, _): fill
        case .glass(_, let shade?, _) where kind == .floating: shade
        case .glass where kind == .floating || self == .panel(.popover): Theme.Look.Glass.floating
        default: nil
        }
    }
}

/// Default's drawing of a role: a flat colour or a top-to-bottom gradient, and an optional 1 pt edge inside the shape.
private struct LookSolidFace: Equatable {
    enum Fill: Equatable {
        case color(Color)
        case gradient(top: Color, bottom: Color)

        static let cardGradient = Self.gradient(top: Theme.Look.cardTop, bottom: Theme.Look.cardBottom)

        static func linear(_ top: Color, _ bottom: Color) -> LinearGradient {
            LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
        }
    }

    let fill: Fill
    let edge: Color?
}

/// Liquid Glass's drawing of a role.
private enum LookGlassFace: Equatable {
    /// The solid face, as in Default: the filled primary button (LG-U07).
    case solid
    /// Nothing: a control with no fill.
    case clear
    /// A shade with no glass of its own, where a second glass would sit on glass: the panel, a well, a bare control's hover, a
    /// sticky row.
    case tint(Color)
    /// The system's glass, tinted toward `tint`, with `shade` drawn over it under the content; `interactive` answers the pointer, as
    /// a control does. A tint only lightens the glass, even a dark one (measured, plan task 6), so a surface that must stay dark for
    /// its text and marks takes a shade.
    case glass(tint: Color? = nil, shade: Color? = nil, interactive: Bool = false)
    /// A standard material behind the window (`LookBackdropBlur`) under `shade`, with no glass and no edge: look v2's floating sidebar and
    /// the board's window. Where the system glass is not drawn (a picture of a view) only the shade draws.
    case blurred(shade: Color, material: NSVisualEffectView.Material)
    /// A solid plate on glass, no glass of its own, with a faint edge: a card (LV-G1, LV-G2).
    case plate(Color, edge: Color)
    /// The window's own background: the desktop through the system's glass.
    case window
}

private struct LookSurfaceInShape<S: InsettableShape>: ViewModifier {
    let role: LookSurfaceRole
    let shape: S
    let clips: Bool
    @Environment(\.lookMaterial) private var material
    @Environment(\.drawsSystemGlass) private var drawsSystemGlass
    @Environment(\.lookGlassControls) private var glassControls

    @ViewBuilder func body(content: Content) -> some View {
        if material == .glass, role.glass != .solid, role.kind != .control || LookSurfaceRole.controlsGlass(material, scope: glassControls) {
            glass(content)
        } else {
            solid(content)
        }
    }

    private func solid(_ content: Content) -> some View {
        clipped(filled(content), in: shape)
            // The edge is drawing only: the fill under it already takes the pointer.
            .overlay { if let edge = role.face.edge { shape.strokeBorder(edge).allowsHitTesting(false) } }
    }

    // A colour stays a colour, so a fill that changes with a press or hover animates as it did before roles.
    @ViewBuilder private func filled(_ content: Content) -> some View {
        switch role.face.fill {
        case .color(let color): content.background(color, in: shape)
        case .gradient(let top, let bottom): content.background(LookSolidFace.Fill.linear(top, bottom), in: shape)
        }
    }

    /// A control on glass is a capsule, as the system draws its glass controls (the approved mock); every other role keeps its shape.
    @ViewBuilder private func glass(_ content: Content) -> some View {
        if #available(macOS 26, *) {
            let shape = role.kind == .control ? AnyShape(Capsule()) : AnyShape(shape)
            switch role.glass {
            case .solid: solid(content)
            case .clear: clipped(content, in: shape)
            case .tint(let color): clipped(content, in: shape).background(color, in: shape)
            case .plate(let fill, let edge):
                clipped(content, in: shape).background(fill, in: shape).overlay { self.shape.strokeBorder(edge).allowsHitTesting(false) }
            case .blurred(let shade, let backdrop):
                clipped(content, in: shape).background(shade, in: shape)
                    .background { if drawsSystemGlass { LookBackdropBlur(material: backdrop).clipShape(shape).allowsHitTesting(false) } }
            case .glass(let tint, let shade, _) where !drawsSystemGlass:
                clipped(content, in: shape).background(shade ?? .clear, in: shape).background(tint ?? .clear, in: shape)
            case .glass(let tint, let shade, let interactive):
                clipped(content, in: shape).background(shade ?? .clear, in: shape)
                    .glassEffect(Glass.regular.tint(tint).interactive(interactive), in: shape)
            case .window: content.background { LookWindowBackground().allowsHitTesting(false) }
            }
        } else {
            solid(content)
        }
    }

    @ViewBuilder private func clipped(_ view: some View, in shape: some Shape) -> some View {
        if clips { view.clipShape(shape) } else { view }
    }
}

/// A whole-background fill. On glass only a shade draws, never a second glass: a page's fill sits on the window's glass panel, which
/// is shaded already, so it draws nothing; a sheet's or popover's sits on the system's own glass, unshaded, so it draws
/// `Glass.floating` (`shadeBehind`).
private struct LookSurfaceBehind: ViewModifier {
    let role: LookSurfaceRole
    @Environment(\.lookMaterial) private var material

    @ViewBuilder func body(content: Content) -> some View {
        if material == .glass, role.glass != .solid {
            if let shade = role.shadeBehind { content.background(shade) } else { content }
        } else {
            switch role.face.fill {
            case .color(let color): content.background(color)
            case .gradient(let top, let bottom): content.background(LookSolidFace.Fill.linear(top, bottom))
            }
        }
    }
}

/// On glass a popover keeps the system's own background, which is its glass.
private struct LookPresentationSurface: ViewModifier {
    let role: LookSurfaceRole
    @Environment(\.lookMaterial) private var material

    @ViewBuilder func body(content: Content) -> some View {
        if material == .glass, role.glass != .solid {
            content
        } else {
            switch role.face.fill {
            case .color(let color): content.presentationBackground(color)
            case .gradient(let top, let bottom): content.presentationBackground(LookSolidFace.Fill.linear(top, bottom))
            }
        }
    }
}

/// The role's Default edge alone, over the view, as a card's was before roles: a scroller inside never covers it. None on glass.
private struct LookEdge<S: InsettableShape>: ViewModifier {
    let role: LookSurfaceRole
    let shape: S
    @Environment(\.lookMaterial) private var material

    func body(content: Content) -> some View {
        content.overlay {
            if material != .glass || role.glass == .solid, let edge = role.face.edge { shape.strokeBorder(edge).allowsHitTesting(false) }
        }
    }
}

/// The window's content panel. Solid: the fill is square and the clip rounds it, so the corner is antialiased once. Glass: the
/// glass takes the rounded shape itself, so its edge follows the corner.
private struct LookPanel: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.lookMaterial) private var material

    @ViewBuilder func body(content: Content) -> some View {
        if material == .glass {
            content.lookSurface(.panel, in: RoundedRectangle(cornerRadius: cornerRadius), clips: true)
        } else {
            content.lookSurface(.panel, in: Rectangle()).clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        }
    }
}

private struct LookGlassGroup: ViewModifier {
    let spacing: CGFloat
    @Environment(\.lookMaterial) private var material

    @ViewBuilder func body(content: Content) -> some View {
        if material == .glass, #available(macOS 26, *) { GlassEffectContainer(spacing: spacing) { content } } else { content }
    }
}

/// The shell on glass: the window's glass with the shell's shade over it. In a picture of a window (`shellShowsDesktop` off) the glass
/// bends what is behind it in the view instead, and the window it sits in stays as it is.
private struct LookWindowBackground: View {
    @Environment(\.drawsSystemGlass) private var drawsSystemGlass
    @Environment(\.shellShowsDesktop) private var showsDesktop

    var body: some View {
        ZStack {
            if drawsSystemGlass {
                if showsDesktop {
                    LookWindowGlass()
                } else if #available(macOS 26, *) {
                    Color.clear.glassEffect(Glass.regular, in: Rectangle())
                }
            }
            Theme.Look.Glass.shell
        }
    }
}

/// A standard macOS material, the desktop behind the window blurred and desaturated: under the shade of look v2's floating sidebar and of
/// the board's window, which draw no glass of their own, so no lit edge.
private struct LookBackdropBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct DrawsSystemGlassKey: EnvironmentKey {
    static let defaultValue = true
}

/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct LookGlassControlsKey: EnvironmentKey {
    static let defaultValue = false
}

extension LookSurfaceRole {
    /// A control draws the system's glass in `material`: on Liquid Glass only where `scope` is set (the toolbar, LV-G2). Elsewhere it
    /// draws its Default face.
    static func controlsGlass(_ material: LookMaterial, scope: Bool) -> Bool {
        material == .glass && scope
    }
}

/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct ShellShowsDesktopKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// Controls under it may draw the system's glass (LV-G2): the toolbar sets it; the content leaves it off.
    var lookGlassControls: Bool {
        get { self[LookGlassControlsKey.self] }
        set { self[LookGlassControlsKey.self] = newValue }
    }

    /// False in a picture of the window drawn inside another view (the welcome page's previews): the shell's glass then bends the
    /// picture's own backdrop and never turns the real window transparent.
    var shellShowsDesktop: Bool {
        get { self[ShellShowsDesktopKey.self] }
        set { self[ShellShowsDesktopKey.self] = newValue }
    }

    /// False in an offscreen scene render (`Snapshot.render`), where each glass draws its tint flat and the shell its shade alone:
    /// there is nothing behind to sample, and a cached drawing of a page under the panel's glass comes out empty.
    var drawsSystemGlass: Bool {
        get { self[DrawsSystemGlassKey.self] }
        set { self[DrawsSystemGlassKey.self] = newValue }
    }
}

/// The system's glass behind the whole window, which shows the desktop only while the window itself is
/// transparent. It makes its window transparent while it is in it and gives the window back as it was when it leaves (the look
/// turned back to Default, the window closed).
private struct LookWindowGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        guard #available(macOS 26, *) else { return NSView() }
        return LookWindowGlassView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

@available(macOS 26, *)
private final class LookWindowGlassView: NSGlassEffectView {
    /// Per window, not per view: how many of these sit in it, and what it was before the first arrived. Two in one window (a page
    /// swap that adds the new before removing the old) must not save the first one's transparent state as the window's own.
    private static var holds: [ObjectIdentifier: (count: Int, opaque: Bool, background: NSColor)] = [:]
    private weak var held: NSWindow?

    override init(frame: NSRect) {
        super.init(frame: frame)
        style = .regular
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    override func viewWillMove(toWindow window: NSWindow?) {
        super.viewWillMove(toWindow: window)
        guard window !== held else { return }
        if let held { Self.release(held) }
        held = window
        if let window { Self.take(window) }
    }

    /// The first arrival saves the window's state and makes it transparent; later ones only count.
    private static func take(_ window: NSWindow) {
        let id = ObjectIdentifier(window)
        if let hold = holds[id] {
            holds[id] = (hold.count + 1, hold.opaque, hold.background)
            return
        }
        holds[id] = (1, window.isOpaque, window.backgroundColor)
        window.isOpaque = false
        window.backgroundColor = .clear
    }

    /// The last departure gives the window back as it was.
    private static func release(_ window: NSWindow) {
        let id = ObjectIdentifier(window)
        guard let hold = holds[id] else { return }
        guard hold.count <= 1 else {
            holds[id] = (hold.count - 1, hold.opaque, hold.background)
            return
        }
        holds[id] = nil
        window.isOpaque = hold.opaque
        window.backgroundColor = hold.background
    }
}

/// The older floating shadow under a floating surface; none on glass, which casts its own.
private struct LookCastShadow: ViewModifier {
    let radius: CGFloat, x: CGFloat, y: CGFloat
    @Environment(\.lookMaterial) private var material

    func body(content: Content) -> some View { content.shadow(color: Theme.panelShadow(material), radius: radius, x: x, y: y) }
}

private struct BoardStripSurface: ViewModifier {
    let scale: CGFloat
    @Environment(\.lookMaterial) private var material

    func body(content: Content) -> some View {
        content
            .lookSurface(.board(.strip), in: RoundedRectangle(cornerRadius: Theme.Look.Board.stripRadius * scale, style: .continuous))
            .shadow(color: material.drawsBoardGlass ? .clear : Theme.Look.Board.stripShadow, radius: Theme.Look.Board.stripShadowRadius,
                    y: Theme.Look.Board.stripShadowY)
    }
}

extension View {
    func lookSurface<S: InsettableShape>(_ role: LookSurfaceRole, in shape: S, clips: Bool = false) -> some View {
        modifier(LookSurfaceInShape(role: role, shape: shape, clips: clips))
    }

    /// The role's fill behind the whole view, into the safe area as `background(_:)` does. Its edge, if any, is not drawn: a page or
    /// a sheet has none.
    func lookSurface(_ role: LookSurfaceRole) -> some View { modifier(LookSurfaceBehind(role: role)) }

    /// The role's Default edge over the view, without its fill: a card whose fill sits in a background shared with a wash, and whose
    /// edge must stay above a scroller inside it. Nothing on glass.
    func lookEdge<S: InsettableShape>(_ role: LookSurfaceRole, in shape: S) -> some View { modifier(LookEdge(role: role, shape: shape)) }

    /// A popover's own background in place of the system's.
    func lookPresentationSurface(_ role: LookSurfaceRole) -> some View { modifier(LookPresentationSurface(role: role)) }

    /// The window's rounded content panel.
    func lookPanel(cornerRadius: CGFloat) -> some View { modifier(LookPanel(cornerRadius: cornerRadius)) }

    /// `Theme.panelShadow` under a floating surface, dropped on glass.
    func lookCastShadow(radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> some View { modifier(LookCastShadow(radius: radius, x: x, y: y)) }

    /// A board strip's surface (D10); on Liquid Glass a shade with no shadow, which would show through it.
    func boardStripSurface(scale: CGFloat = 1) -> some View { modifier(BoardStripSurface(scale: scale)) }

    /// Sibling glass controls, such as a page header's, sampled as one group so they read as one layer; nothing on solid.
    func lookGlassGroup(spacing: CGFloat) -> some View { modifier(LookGlassGroup(spacing: spacing)) }
}
