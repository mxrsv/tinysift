import SwiftUI

// The page toolbar (LV-B1, LV-B4, LV-G2; plan task 07, BM4, BM8). Look v2 mock
// every page: `.ntb` (the title `h1`, the status
// `.st`, the page's controls, `MORE`, the filled `.npri`). `LookPageHeader` draws
// it for a page that has not moved yet, so the page's name, its line and its controls carry over unchanged.
//
// Public API
//   LookToolbarLayout.height, .control      the bar's height (54: a control and `s3` above and below) and its controls' (30, mock
//                                           `.nc`, `.npri`; at least the 28 pt hit area)
//   LookPageStatus(_:_:), .severity(_:_:)   a page's status after its name (LV-B4): a state mark and a short quiet sentence
//   LookToolbarPrimary                      the page's one filled button (LV-B1): title, an optional figure in numerals, symbol,
//                                           whether it can act, why not (these three in `LookToolbarModel.swift`)
//   LookPageToolbar(title:status:statusAction:menu:primary:controls:)
//                                           the toolbar a region names: leading the name and status, which may be a button (owner
//                                           batch item 1), then the page's controls (item 3: `Since` and the range go here), the
//                                           page `⋯` (item 6) and at most one filled button at the trailing end
//   LookPageToolbar(title:menu:primary:status:controls:)
//                                           the same with a status the caller draws (`LookPageHeader`'s line): the memberwise init
//
//   EnvironmentValues.lookToolbarLeading    room at the bar's leading edge for the window buttons (the sidebar hidden)
//
// Only the controls are glass on Liquid Glass (`lookGlassControls`, LV-G2); the bar itself has no background, as the mock's.

struct LookPageToolbar<Status: View, Controls: View>: View {
    let title: String
    var menu: [LookMenuItem] = []
    var primary: LookToolbarPrimary?
    /// The folder a page lists, right of its title (FS7); nil on the whole home.
    var scope: LookScopeChip?
    @ViewBuilder var status: Status
    @ViewBuilder var controls: Controls
    @Environment(\.lookToolbarLeading) private var leading

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Text(title).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1).fixedSize()
                .accessibilityAddTraits(.isHeader)
            // The chip takes the room the status leaves, at most its widest, its path cut in the middle (FS7): a status can hold
            // controls (Large Files' `Clear`) that must not be pushed under the toolbar's own.
            if let scope { scope.padding(.leading, Theme.Space.s1).layoutPriority(-2) }
            // The status gives way first: the title and the controls never move or shrink (mock `.ntb .st`).
            status.font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                .padding(.leading, Theme.Space.s1)
                .frame(minWidth: 0, alignment: .leading)
                .layoutPriority(-1)
            Spacer(minLength: Theme.Space.s3)
            HStack(spacing: Theme.Space.s2) {
                controls
                if !menu.isEmpty { LookMenuButton(items: menu, label: "More", boxed: true, height: LookToolbarLayout.control) }
                if let primary { LookToolbarPrimaryButton(primary: primary) }
            }
            .fixedSize()
            .lookGlassGroup(spacing: Theme.Space.s2)
            .environment(\.lookGlassControls, true)
        }
        .frame(height: LookToolbarLayout.height)
        // Clear of the window buttons while the sidebar is hidden (mock `.nw[data-sb=hidden] .ntb`); 0 otherwise.
        .padding(.leading, leading)
        .padding(.bottom, LookToolbarLayout.under)
        .accessibilityElement(children: .contain)
    }
}

/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct LookToolbarLeadingKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Room the window keeps at the toolbar's leading edge: the window buttons and Show Sidebar while the sidebar is hidden
    /// (`LookWindowChrome.swift`). 0 everywhere else, scenes included.
    var lookToolbarLeading: CGFloat {
        get { self[LookToolbarLeadingKey.self] }
        set { self[LookToolbarLeadingKey.self] = newValue }
    }
}

extension LookPageToolbar where Status == LookStatusLine {
    /// The toolbar a region names. `statusAction` makes the status a button (Overview's attention line opens what it names).
    init(title: String, status: LookPageStatus?, statusAction: (() -> Void)? = nil, menu: [LookMenuItem] = [],
         primary: LookToolbarPrimary? = nil, scope: LookScopeChip? = nil, @ViewBuilder controls: () -> Controls) {
        self.title = title
        self.menu = menu
        self.primary = primary
        self.scope = scope
        self.status = LookStatusLine(status: status, action: statusAction)
        self.controls = controls()
    }
}

/// The status: the mark and the sentence, one VoiceOver element (`Warning, High load`); a button when it has an action, with the
/// hover and focus steps of every control and its 28 pt height.
struct LookStatusLine: View {
    let status: LookPageStatus?
    var action: (() -> Void)?
    /// The mark alone where the toolbar is short of room (a marked status only); the sentence moves into the tooltip and stays VoiceOver's.
    var markOnly = false

    var body: some View {
        if let status {
            let spoken = [status.mark.spoken, status.text].compactMap { $0 }.joined(separator: ", ")
            let bare = markOnly && status.mark.symbol != nil
            let line = HStack(spacing: Theme.Space.s1) {
                if let symbol = status.mark.symbol {
                    Image(systemName: symbol).font(.icon(.medium, .value)).foregroundStyle(status.mark.color).accessibilityHidden(true)
                }
                if !bare { Text(status.text).truncationMode(.tail) }
            }
            .help(bare ? [status.text, status.help].compactMap { $0 }.joined(separator: " ") : status.help ?? status.text)
            if let action {
                line.padding(.horizontal, Theme.Space.s1).frame(minHeight: LookToolbarLayout.control)
                    .modifier(LookActivation<Int>(enabled: true, action: action))
                    .accessibilityElement(children: .ignore).accessibilityLabel(spoken).accessibilityAddTraits(.isButton)
                    .accessibilityValue(status.help ?? "")
            } else {
                line.accessibilityElement(children: .ignore).accessibilityLabel(spoken).accessibilityValue(status.help ?? "")
            }
        }
    }
}

/// The filled button: `LookButtonFace`'s filled face at the toolbar's height, solid in both looks (LG-U07). Its keyboard focus is the
/// hover step (`LookActivation.filledFace`).
struct LookToolbarPrimaryButton: View {
    let primary: LookToolbarPrimary
    @State private var focusLit = false

    var body: some View {
        LookButtonFace(filled: true, lively: true, lit: focusLit, enabled: primary.enabled, height: LookToolbarLayout.control, font: .label) {
            HStack(spacing: Theme.Space.s1) {
                if let glyph = primary.drawnGlyph {
                    if let tone = primary.tile {
                        LookCategoryTile(glyph: glyph, size: LookToolbarLayout.tile, icon: .small, radius: Theme.Radius.small + 1, tone: tone)
                    } else {
                        GlyphImage(glyph, icon: .small, weight: TypeScale.weight(.value))
                    }
                }
                Text(primary.title)
                if let written = primary.written { Text(written).numerals() }
            }
            .lineLimit(1)
        }
        .modifier(LookActivation<Int>(enabled: primary.enabled, cornerRadius: Theme.Radius.controlFace, keepsPanel: primary.keepsPanel,
                                      offIsButton: true, filledFace: true,
                                      focusLit: $focusLit, action: primary.action))
        .help(primary.help ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([primary.title, primary.spoken].compactMap { $0 }.joined(separator: " "))
        .accessibilityHint(primary.enabled ? "" : primary.help ?? "")
    }
}
