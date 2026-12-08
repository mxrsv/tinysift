import AppKit
import SwiftUI

/// One sidebar row: the screen's symbol and name, a short reading when it has one, a dot when its reading is not normal. A
/// CLEAN row also carries its feature's work (`SidebarMark`, status-display SR1). The chosen row takes the info tone, the
/// app's one blue outside data. It only navigates, never scans.
struct SidebarRow: View {
    let state: AppState
    let screen: AppState.Screen
    @State private var hovering = false

    var body: some View {
        let selected = state.screen == screen
        let alerts = Self.alerts(state, screen: screen)
        // Overview's badge (UG-P2, FU69): the count of active warnings in the value's place, the dot in the most severe one's colour.
        let severity = alerts?.worst ?? state.severity(of: screen)
        let value = alerts.map { String($0.count) } ?? state.sidebarValue(of: screen)
        let title = state.title(of: screen)
        let mark = Self.mark(state, screen: screen)
        Button { state.screen = screen } label: {
            SidebarRowFace(glyph: screen.glyph, title: title, value: value, mark: mark, severity: severity, selected: selected,
                           hovered: hovering, tone: Theme.Look.pageTile(screen), criticalValue: screen == .storage && severity == .critical)
        }
        .buttonStyle(.handPlain)
        .onHover { hovering = $0 }
        .accessibilityLabel(Self.spoken(title, severity: severity, screen: screen, value: alerts.map(Self.spoken) ?? value, mark: mark))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .help("Show \(title)")
    }

    /// The row's mark (spec section 5, SC-U05; mock `smartSideFig`): Smart Clean's item reads the selection's figure on
    /// Results, on its own page too, a spinner while a scan or a clean runs, nothing on idle and after Done (`SmartCleanSidebar`).
    private static func mark(_ state: AppState, screen: AppState.Screen) -> SidebarMark? {
        if screen == state.cleanRow { return SmartCleanSidebar.mark(in: state) }
        return state.sidebarMark(of: screen)
    }

    /// Overview's active warnings while the alert count is on (`AlertCountSwitch`); `nil` for every other row and with none active.
    private static func alerts(_ state: AppState, screen: AppState.Screen) -> ActiveWarnings? {
        guard AlertCountSwitch.built, screen == .overview else { return nil }
        let alerts = state.activeWarnings(now: Date(), locked: false)
        return alerts.count == 0 ? nil : alerts
    }

    private static func spoken(_ alerts: ActiveWarnings) -> String { alerts.count == 1 ? "1 alert" : "\(alerts.count) alerts" }

    /// The row's name, then its short value and what is wrong, so VoiceOver reads what the eye sees.
    private static func spoken(_ title: String, severity: Severity, screen: AppState.Screen, value: String?, mark: SidebarMark?) -> String {
        [title, mark?.spoken, value, severity == .normal ? nil : severity.word(for: screen)].compactMap { $0 }.joined(separator: ", ")
    }
}

/// A sidebar row's drawing, apart from its click: the window's `SidebarRow`, and the welcome page's picture of the window.
struct SidebarRowFace: View {
    let glyph: Glyph
    let title: String
    let value: String?
    let mark: SidebarMark?
    let severity: Severity
    let selected: Bool
    /// The pointer is over the row, which lifts it (mock `.nnav:hover`).
    var hovered = false
    /// The page's tile tone (`Theme.Look.pageTile`); nil draws a plain glyph (a picture of a row with no page).
    var tone: Color?
    /// The figure reads in the critical colour (Storage's free space on a disk that is nearly full).
    var criticalValue = false
    @Environment(\.lookMaterial) private var material

    /// Mock `.nnav`, mock diff S8: an icon column at the row-mark size (15 pt until 2026-12-03), the name in the `base` step
    /// Regular (Medium picked), the figure in quiet `second`; the name keeps its room and the figure gives way; a picked row takes
    /// the neutral fill and the 2 pt bar.
    private var resultFigure: Bool { if case .result = mark { true } else { false } }

    var body: some View {
        // The mock's row radius 9 snaps to `control` (8): `Radius.controlFace` is a capsule in look v2, which the mock's row is not.
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        let quiet = material == .glass ? Theme.Look.ink2 : Theme.Look.ink3
        let state = LookPageStatus.severity(severity, "").mark
        return HStack(spacing: 8) {
            // Every row's icon is a tile in its page's tone, as System Settings' sidebar draws its items (DESIGN.md).
            Group {
                if let tone {
                    LookCategoryTile(glyph: Self.filled(glyph), size: Theme.LookSize.sidebarTile, icon: .medium, tone: tone)
                } else {
                    GlyphImage(glyph, icon: .medium, weight: selected ? .medium : .regular)
                        .foregroundStyle(selected ? Theme.Look.ink : Theme.Look.ink2)
                }
            }
            .frame(width: Theme.LookSize.sidebarTile)
            // The mock's grid gap (9) between the name and the figure, and no more.
            HStack(spacing: 0) {
                Text(title).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 4)
                HStack(spacing: Theme.Space.s1) {
                    // A reading that is not normal: its state icon in its state colour (mock `.nnav span.wn`).
                    if severity != .normal, let symbol = state.symbol {
                        Image(systemName: symbol).font(.icon(.small, .value)).foregroundStyle(state.color).accessibilityHidden(true)
                    }
                    switch mark {
                    case .running(let count): SidebarRunningMark(count: count)
                    case .result(let words): Text(words).foregroundStyle(quiet).fixedSize()
                    case .failed: SidebarFailedMark()
                    case nil: EmptyView()
                    }
                    if let value { SidebarFigure(value: value).foregroundStyle(criticalValue ? Theme.Look.critical : quiet) }
                }
                .font(.scaled(.label)).numerals().lineLimit(1).truncationMode(.tail)
                // UR-S2: Smart Clean's figure is never cut; the name gives way instead.
                .layoutPriority(resultFigure ? 2 : 0)
            }
        }
        .font(.scaled(.lead, weight: .medium))
        .padding(.horizontal, 6).frame(height: Theme.LookSize.sidebarRow)
        .foregroundStyle(selected ? Theme.Look.ink : Theme.Look.ink2)
        .background(selected ? Theme.Look.pickFill : hovered ? Theme.Look.hover(material) : .clear, in: shape)
        .overlay(alignment: .leading) { if selected { LookPickBar().padding(.leading, 2) } }
        .contentShape(shape)
    }
}

/// The Monitor and Clean sections (NV1): a small header that cannot be clicked above each group of rows, every row alike.
struct SidebarSectionList: View {
    let state: AppState

    var body: some View {
        SidebarSectionStack(listed: state.listedScreens) { SidebarRow(state: state, screen: $0) }
    }
}

/// The sections' drawing: each header, then a row for each of its screens that is `listed`.
struct SidebarSectionStack<Row: View>: View {
    let listed: [AppState.Screen]
    @ViewBuilder let row: (AppState.Screen) -> Row
    @Environment(\.lookMaterial) private var material

    /// Mock `.nsec`: sentence case in quiet `second`, `ink2` on Liquid Glass, 12 above and 4 under; rows 1 apart.
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            ForEach(NavigationSections.sections, id: \.title) { section in
                Text(section.title.capitalized)
                    .font(.scaled(.second)).foregroundStyle(material == .glass ? Theme.Look.ink2 : Theme.Look.ink3)
                    .padding(.horizontal, 10).padding(.top, Theme.Space.s3).padding(.bottom, Theme.Space.s1)
                    .accessibilityAddTraits(.isHeader)
                ForEach(section.screens.filter(listed.contains), id: \.self) { row($0) }
            }
        }
    }
}

/// The sidebar's search field (SB1, SP15): a button shaped like a field, reading `Search` with its `⌘F` hint. It takes no typing;
/// choosing it, or ⌘F from any page, opens the search modal. Shown only while the search region is on (`StatsPagesSwitch`).
struct SidebarSearchButton: View {
    let state: AppState

    var body: some View {
        Button { state.statsSearchOpen = true } label: { SidebarSearchFace() }
        .buttonStyle(.handPlain)
        // ⌘F belongs to the window, so it works while the sidebar is hidden (`LookWindowChrome.swift`).
        .accessibilityLabel("Search apps, sessions, ports and pages")
        .help("Search (⌘F)")
    }
}

/// The search field's drawing, apart from its click and shortcut.
struct SidebarSearchFace: View {
    @Environment(\.lookMaterial) private var material

    /// Mock `.nc.nsf`: a quiet capsule (`Radius.controlFace`) with no edge, glass on Liquid Glass where the sidebar lets
    /// controls be glass, `Search` in the `base` step.
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.controlFace)
        return HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.icon(.medium))
            Text("Search")
            Spacer(minLength: 0)
            Text("⌘F").font(.scaled(.second)).accessibilityHidden(true)
        }
        .font(.scaled(.base)).foregroundStyle(material == .glass ? Theme.Look.ink2 : Theme.Look.ink3)
        .padding(.horizontal, 11).frame(height: LookToolbarLayout.control)
        .lookSurface(.control(.flat), in: shape)
        .contentShape(shape)
    }
}

extension SidebarRowFace {
    /// A tile draws a symbol's `.fill` form where SF Symbols has one (DESIGN.md "macOS category icons are System Settings tiles"):
    /// `internaldrive.fill`, `plus.app.fill`; `globe` and `doc.text.magnifyingglass` have none and stay as they are.
    static func filled(_ glyph: Glyph) -> Glyph {
        guard case .symbol(let name) = glyph, !name.hasSuffix(".fill") else { return glyph }
        let fill = name + ".fill"
        return NSImage(systemSymbolName: fill, accessibilityDescription: nil) == nil ? glyph : .symbol(fill)
    }
}

/// A row's figure. One that ends in `free` (Storage's `248 GB free`) gives the word up when the row has no room for it, so the number never
/// truncates and the name keeps its room.
private struct SidebarFigure: View {
    let value: String
    private static let word = " free"

    var body: some View {
        if value.hasSuffix(Self.word) {
            ViewThatFits(in: .horizontal) {
                Text(value)
                Text(value.dropLast(Self.word.count))
            }
        } else {
            Text(value)
        }
    }
}
