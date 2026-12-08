import AppKit
import SwiftUI

/// Content widths, excluding the sidebar and screen padding. Compact layouts keep navigation labelled and reflow content.
enum WindowLayout {
    /// The main window's measures: the size policy's set (owner decision 2026-12-08, spec 2026-12-08-overview-dashboard D10) or the
    /// landscape one every build keeps until the policy is turned on (`WindowPolicySwitch`, off until every page passes portrait).
    struct Sizes: Equatable {
        let minimumWidth: CGFloat, minimumHeight: CGFloat, defaultWidth: CGFloat, defaultHeight: CGFloat
        /// A dragged window stops here, and zoom stops here too; only full screen is exempt.
        let maximumWidth: CGFloat
    }

    /// Mildly portrait; long pages scroll.
    static let policy = Sizes(minimumWidth: 740, minimumHeight: 600, defaultWidth: 880, defaultHeight: 920, maximumWidth: 1120)
    /// Landscape, no width cap: what every build uses while the policy is off.
    static let previous = Sizes(minimumWidth: 1024, minimumHeight: 640, defaultWidth: 1440, defaultHeight: 850, maximumWidth: .greatestFiniteMagnitude)

    static func sizes(policyOn: Bool) -> Sizes { policyOn ? policy : previous }
    static var sizes: Sizes { sizes(policyOn: WindowPolicySwitch.isOn) }

    static var minimumWidth: CGFloat { sizes.minimumWidth }
    static var minimumHeight: CGFloat { sizes.minimumHeight }
    static var defaultWidth: CGFloat { sizes.defaultWidth }
    static var defaultHeight: CGFloat { sizes.defaultHeight }
    static var maximumWidth: CGFloat { sizes.maximumWidth }
    /// The content panel sits on the window's shell, inset from its top, right and bottom edges, with rounded corners.
    static let panelInset: CGFloat = 10
    static let panelRadius: CGFloat = 14
    static let compactWidth: CGFloat = 1000
    static let compactListHeight: CGFloat = 300
    static let compactDetailHeight: CGFloat = 300
}

private struct WindowCompactKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var windowCompact: Bool {
        get { self[WindowCompactKey.self] }
        set { self[WindowCompactKey.self] = newValue }
    }
}

enum Theme {
    /// Spacing on a 4 pt step (D6).
    enum Space {
        static let s1: CGFloat = 4, s2: CGFloat = 8, s3: CGFloat = 12, s4: CGFloat = 16, s5: CGFloat = 20, s6: CGFloat = 24
        /// Between cards, and between a panel's edge and its cards (SS2).
        static let gap = s3
        /// Between tiles of one cluster inside a card or beside a card (SS2).
        static let cluster = s2
        /// Padding inside every card, hero included (SS3).
        static let card: CGFloat = 12
    }
    /// Radius by role (D6): tile, group, control, and the confirmation dialog; a pill is a `Capsule`.
    enum Radius {
        static let tile: CGFloat = 22, group: CGFloat = 12, control: CGFloat = 8, dialog: CGFloat = 20
        /// The new look's card (NL-U04): the same 12 as `group`.
        static let card: CGFloat = 12
        /// The new look's (NL-U62): a picked row, a chip; a tick box; a Breakdown's swatch. Its card is `group`, its control `control`.
        static let row: CGFloat = 6, small: CGFloat = 4, swatch: CGFloat = 3
        /// The swatch of Network's lane label: `swatch`.
        static let networkSwatch: CGFloat = swatch
    }
    /// The new look's fixed sizes (NL-U62, tokens.md section 3), in points.
    enum LookSize {
        /// Row heights: every table's (`LookTable`, Applications' height since 2026-11-18), Cleanup's, Active Agents' and a
        /// Breakdown's.
        static let tableRow: CGFloat = 34, cleanupRow: CGFloat = 32.7, agentRow: CGFloat = 29, breakdownRow: CGFloat = 24
        /// Overview's Cleanup row and Active Agents row. Look v2 (mock gaps, 2026-11-22): 30 (mock `.row`, computed from its 13 pt line
        /// and padding) and 40 (mock `.nag`, index.html:325); the popover keeps `agentRow`.
        static let cleanupRowLean: CGFloat = 30
        static let overviewAgentRow: CGFloat = 40
        /// The picked row's leading bar (`Theme.Look.pickBar`), and an icon button's face: a 28 pt hit area at least (BM8).
        static let pickBar: CGFloat = 2, iconButton: CGFloat = 28
        /// A table's filter field (mock `.fld`, stage.css:74): a 28 pt capsule at least 168 pt wide.
        static let filterHeight: CGFloat = 28, filterWidth: CGFloat = 168
        /// The range control, the page menu and Cleanup's buttons; tabs and the footer's button. Look v2 controls (mock match,
        /// 2026-11-22): 30 and 28 (mock `.nc` 30, `.nc.sm` 28, index.html:248, :390).
        static let control: CGFloat = 30
        static let smallControl: CGFloat = 28
        /// A bar in a row, Storage's bar on Overview, the capacity bar on Storage; a row bar's width in every table (Applications'
        /// width since 2026-11-18).
        static let rowBar: CGFloat = 5.5, storageBar: CGFloat = 12.3, capacityBar: CGFloat = 22, tableBarWidth: CGFloat = 96
        /// A logo in every list (DS42), a reading card's symbol.
        static let logo: CGFloat = 18, readingIcon: CGFloat = 17
        /// The Browsers table: a profile's avatar (smaller than the browser's logo above it) and that logo.
        static let tableAvatar: CGFloat = 20, browserLogo: CGFloat = 30
        /// A mark's square in a table's row (`StatsRowIconView`): an app icon whose artwork, like a tool's logo and a symbol's ink
        /// beside it, is 16 pt (`IconArtwork.share`; the owner's call on 2026-11-22, 14.4 pt in an 18 pt square before).
        static let rowMark: CGFloat = 20
        /// A search result's row and the mark that leads it (the ⌘K list): larger than a table row, so the page tile and the logo read at a glance.
        static let searchRow: CGFloat = 46, searchMark: CGFloat = 28
        /// A sidebar row's tile and the row that holds it (DESIGN.md: a 24 pt tile, rows 8 pt apart).
        static let sidebarTile: CGFloat = 24, sidebarRow: CGFloat = 34
        /// A page header's height, and on Applications and Storage (NL-U03).
        static let header: CGFloat = 92, detailHeader: CGFloat = 84
        /// Applications (mock `dd-*`): a header tab's least width; the detail card's logo, its quiet and filled buttons, a fact's label
        /// column; the list's size figure and `Last used` column; Updates' versions and chevron columns; the list width under which a
        /// row drops its `Running` chip (NL-U42); a legend's square swatch and the width its name stops at (NL-F84); the `Running` chip's
        /// height and its dot.
        static let pageTab: CGFloat = 84, detailLogo: CGFloat = 56, cardButton: CGFloat = 30, cardFilledButton: CGFloat = 32, factLabel: CGFloat = 96
        static let appsSize: CGFloat = 66, storageSize: CGFloat = 92, appsLast: CGFloat = 98, updateVersions: CGFloat = 220, chevron: CGFloat = 13
        /// The Applications table's Kind, Last Used and Size columns and the hover icons' reserved slot; below `appsTableWide` the table drops Last Used and narrows Kind to `appsTableKindNarrow`.
        static let appsTableKind: CGFloat = 150, appsTableKindNarrow: CGFloat = 96, appsTableLast: CGFloat = 100, appsTableSize: CGFloat = 104
        static let appsTableActions: CGFloat = 56, appsTableWide: CGFloat = 640
        static let rowChipsFrom: CGFloat = 480, swatch: CGFloat = 9, legendName: CGFloat = 110, runChip: CGFloat = 18, runDot: CGFloat = 6
        /// The Review modal (RM1, RM7; mock `.modal`): Smart Clean's and Large Files' widths, the tallest
        /// card, its margin to the window's edge, the header's and foot's heights, a list row, its buttons' and × face, and its tick box.
        static let modalWide: CGFloat = 400, modalNarrow: CGFloat = 360, modalMaxHeight: CGFloat = 440, modalMargin: CGFloat = 28
        static let modalHeader: CGFloat = 42, modalFooter: CGFloat = 42, modalRow: CGFloat = 34, modalControl: CGFloat = 26
        static let modalClose: CGFloat = 24, modalTick: CGFloat = 13, modalSection: CGFloat = 26
        /// The Large Files modal's header icon and its facts' label column (mock `.modal .mh .ico`, `.modal .kv`).
        static let modalIcon: CGFloat = 24, modalFactLabel: CGFloat = 56
    }
    static let radius = Radius.tile
    static let gap = Space.gap
    /// A number in the rounded numeral face, tabular (LV-T1): a key figure at `.title` (Semibold), a value standing alone at
    /// `.value` (Medium, BM2).
    static func number(_ step: TypeScale.Step, _ role: TypeScale.Weight = .title) -> Font {
        .scaled(step, role, design: .rounded).monospacedDigit()
    }
}

extension Theme {
    /// Motion tokens from DESIGN.md: one curve, three durations, a short travel.
    enum Motion {
        static func ease(_ duration: Double) -> Animation { .timingCurve(0.22, 0.8, 0.24, 1, duration: duration) }
        static let quick = ease(0.2)
        static let base = ease(0.35)
        static let slow = ease(0.6)
        /// A panel entering or leaving: `slow`, or a `base` crossfade when the system asks for reduced motion.
        static func panel(reduceMotion: Bool) -> Animation { reduceMotion ? base : slow }
        /// Largest translate, in points.
        static let distance: CGFloat = 16
        /// A pressed control scales to the low end of the scale range.
        static let pressScale: CGFloat = 0.96
        /// How far a screen rises as it fades in, in points (within `distance`).
        static let rise: CGFloat = 12
    }
}

// Look v2 controls (mock match, 2026-11-22; S6, S7, S11, S15). Look v2 mock
// ; the line numbers below are that file's.
extension Theme.Radius {
    /// Larger than half of any control's height: a `RoundedRectangle` clamps its radius to half its shorter side, so a face drawn with
    /// it is a capsule and stays an `InsettableShape` for its edge.
    static let pill: CGFloat = 999
    /// A control's face and focus shape: a capsule, in both looks (mock `.nc`, `.nseg`, `.npri`, `.lgchip`: `border-radius:999px`,
    /// :248, :257-258, :265, :576).
    static let controlFace: CGFloat = pill
}

extension Theme.LookSize {
    /// A segmented control (mock `.nseg`, :257-258): a 34 pt track with 28 pt steps 3 in from its edge; `compact` in a
    /// card's body, 30 with 24 (`.g.sch .nseg`, :463). A step is at least 38 wide with 10 each side of its label.
    static let segmentTrack: CGFloat = 34, segmentTrackCompact: CGFloat = 30, segmentInset: CGFloat = 3
    static let segmentStep: CGFloat = 38, segmentPadding: CGFloat = 10
    /// The pick circle (mock `.pk`, :382): 16 pt, a 1.5 pt edge while off.
    static let pickCircle: CGFloat = 16, pickCircleEdge: CGFloat = 1.5
    /// The neutral switch (mock `.sw`, :440-442): a 32 × 18 track, a 14 pt knob 2 in from its edge.
    static let switchTrack = CGSize(width: 32, height: 18), switchKnob: CGFloat = 14
}
// End look v2 controls.

extension Theme.LookSize {
    /// Storage's (NL-F50 to NL-F52), from the mock's `dd-` rules: the breadcrumb card's
    /// height, the folder list's column titles, a detail card's action, the icon that leads it.
    static let crumb: CGFloat = 40, listHeader: CGFloat = 34, detailAction: CGFloat = 30, detailIcon: CGFloat = 52
    /// The search field that opens at the trailing end of the breadcrumb's line (UR-E1); the trail shortens first.
    static let crumbSearch: CGFloat = 200
    /// The capacity bar: the hair between two parts, the picked folder's outline, and the stripes of `N smaller items` (3 pt wide, 6 apart).
    static let segmentGap: CGFloat = 1.5, pickedOutline: CGFloat = 2, hatchLine: CGFloat = 3, hatchStep: CGFloat = 6
    /// The lock on a folder icon that could not be read whole, as a share of the icon's side.
    static let lockBadge: CGFloat = 0.58
}

/// `false` while a snapshot scene renders: an offscreen window would catch entry motion mid-frame, so screens and heroes
/// start settled, with their final values.
private struct PlaysEntryMotionKey: EnvironmentKey { static let defaultValue = true }

/// `false` while no TinySift window is visible (`AppState.visible`): nothing on a stage animates then.
private struct WindowVisibleKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    var playsEntryMotion: Bool {
        get { self[PlaysEntryMotionKey.self] }
        set { self[PlaysEntryMotionKey.self] = newValue }
    }

    var windowVisible: Bool {
        get { self[WindowVisibleKey.self] }
        set { self[WindowVisibleKey.self] = newValue }
    }
}

/// A screen chosen in the sidebar fades in within `base`, rising `Motion.rise`; the screen it replaces leaves at once, so
/// two never overlap. Reduced motion keeps only the fade.
private struct ScreenEntry: ViewModifier {
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion

    func body(content: Content) -> some View {
        let settled = shown || !playsEntryMotion
        content.opacity(settled ? 1 : 0).offset(y: settled || reduceMotion ? 0 : Theme.Motion.rise)
            .onAppear { withAnimation(Theme.Motion.base) { shown = true } }
    }
}

extension View {
    /// Apply inside the view whose identity is the screen, so each new screen enters once.
    func screenEntry() -> some View { modifier(ScreenEntry()) }
}

extension AnyTransition {
    /// A transient line arriving at a foot (a toast, a floating notice): it fades in while rising `Motion.distance`, the default
    /// transition in DESIGN.md's Motion, rather than sliding its whole height in from the edge. Reduce Motion keeps only the fade.
    static func footRise(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: Theme.Motion.distance))
    }
}

struct Tile<Content: View>: View {
    var padding: CGFloat = Theme.Space.s5
    /// A warning or critical reading tints the edge and wash, adds a glow, and recolours the number, chart and bar inside (D5).
    var severity: Severity = .normal
    @ViewBuilder var content: Content
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius)
        let tone = severity.tone
        content.padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .environment(\.severity, severity)
            // The card's fill sits in the same background as a tone's wash: a separate background layer changes how a masked bar
            // inside blends its edges. The edge is over the content, so a scroller in a card with no padding never covers it; a tone
            // draws its own edge in place of the card's, and on glass there is none.
            .background {
                Color.clear.lookSurface(.card(.toned), in: shape)
                if let tone {
                    shape.fill(LinearGradient(stops: [.init(color: tone.lit.opacity(0.15), location: 0), .init(color: .clear, location: 0.75)],
                                              startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay { if let tone { shape.strokeBorder(tone.lit.opacity(0.5)) } }
            .lookEdge(tone == nil ? .card : .card(.toned), in: shape)
    }
}

extension View {
    /// A grouped inset (D1): the surface of a list on Clean, Apps, CPU and RAM.
    func groupSurface() -> some View { modifier(GroupSurface()) }
}

/// The new look's card (`lookCard`), named here through its role: the native checks compile this file without the screens' blocks.
private struct GroupSurface: ViewModifier {
    func body(content: Content) -> some View {
        content.lookSurface(.card, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
    }
}

struct Pill: View {
    let text: String
    var tint: Color = Theme.textSecondary
    /// Defaults to a quiet wash of `tint`; a status pill passes its tone's fill.
    var fill: Color?
    var body: some View {
        Text(text).font(.scaled(.caption, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(fill ?? tint.opacity(0.12), in: Capsule()).foregroundStyle(tint)
    }
}

/// Quiet canvas; system Blue survives only as a faint gradient tint, strongest on dark.
struct Backdrop: View {
    private static let glowTop = Theme.adaptive(dark: NSColor.systemBlue.withAlphaComponent(0.07), light: NSColor.systemBlue.withAlphaComponent(0.11))
    private static let glowBottom = Theme.adaptive(dark: NSColor.systemBlue.withAlphaComponent(0.10), light: NSColor.systemBlue.withAlphaComponent(0.08))

    var body: some View {
        ZStack {
            Theme.canvas
            RadialGradient(colors: [Self.glowTop, .clear], center: .topLeading, startRadius: 0, endRadius: 650)
            RadialGradient(colors: [Self.glowBottom, .clear], center: .bottomTrailing, startRadius: 0, endRadius: 700)
        }.ignoresSafeArea()
    }
}

/// The title line every destination shares: name, one muted line, and that screen's actions on the right.
struct ScreenHeader<Actions: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            Text(title).font(.scaled(.title, weight: .semibold))
            Text(subtitle).font(.scaled(.body)).foregroundStyle(Theme.textMuted).lineLimit(1)
            Spacer(minLength: 0)
            HStack(spacing: Theme.Space.s2) { actions }
        }
    }
}

