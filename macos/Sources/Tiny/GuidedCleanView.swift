import SwiftUI

// The guided first clean as drawn (spec 2026-12-24-onboarding-and-tour): a welcome card over the dimmed board, then a ring and a small
// card at Smart Clean's tile and at one real control of its sheet after another, everything else dimmed. Drawn inside the window: a
// system popover closes on an outside click and sits outside the dim.
//
// Public API
//   GuidedCleanHost(state:anchors:)   the flow on the window's state
//   View.guidedTarget(_:)             the control a step points at

/// What a step points at: Smart Clean's tile, then controls of its sheet. `list` is the groups' viewport, which cuts a list longer than it.
enum GuidedTarget: Hashable { case tile, scan, groups, list, clean }

struct GuidedAnchors: PreferenceKey {
    static let defaultValue: [GuidedTarget: Anchor<CGRect>] = [:]

    static func reduce(value: inout [GuidedTarget: Anchor<CGRect>], nextValue: () -> [GuidedTarget: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct GuidedStepKey: EnvironmentKey {
    static let defaultValue: GuidedClean.Step? = nil
}

extension EnvironmentValues {
    /// The step drawn over the board or the sheet: its control reports where it is, and the sheet's own Esc waits for the step's.
    var guidedStep: GuidedClean.Step? {
        get { self[GuidedStepKey.self] }
        set { self[GuidedStepKey.self] = newValue }
    }
}

private struct GuidedTargetModifier: ViewModifier {
    let target: GuidedTarget
    @Environment(\.guidedStep) private var step

    func body(content: Content) -> some View {
        content.transformAnchorPreference(key: GuidedAnchors.self, value: .bounds) { anchors, anchor in
            // Reported only while a step shows, so an ordinary scroll of the list redraws no overlay.
            if step != nil { anchors[target] = anchor }
        }
    }
}

/// Smart Clean's tile among CLEAN's.
struct GuidedTileTarget: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.guidedTarget(.tile) } else { content }
    }
}

extension View {
    func guidedTarget(_ target: GuidedTarget) -> some View { modifier(GuidedTargetModifier(target: target)) }
}

/// The flow on the window's state, in its own view so only it redraws as the scan's phase changes.
struct GuidedCleanHost: View {
    let state: AppState
    let anchors: [GuidedTarget: Anchor<CGRect>]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let step = state.guidedStep
        GeometryReader { geometry in
            ZStack {
                switch step {
                case nil: EmptyView()
                case .welcome:
                    GuidedWelcome(skip: { state.guided.end() }, start: { state.guidedStart() }).transition(.opacity)
                case let step?:
                    GuidedStepOverlay(step: step, target: target(step, in: geometry), last: step == .clean || state.clean.selection.isEmpty,
                                      skip: { state.guided.end() }, next: { step == .choose ? state.guidedNext() : state.guided.end() })
                        .transition(.opacity)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .animation(reduceMotion ? Theme.Motion.quick : Theme.Motion.base, value: step)
        .environment(\.colorScheme, .dark)
        .onChange(of: state.clean.phase) { state.guidedPhaseChanged() }
        .onChange(of: state.boardSheet?.kind) { state.guidedSheetChanged() }
        .onChange(of: state.permissions.sheet == nil) { state.guidedPermissionChanged() }
    }

    private func target(_ step: GuidedClean.Step, in geometry: GeometryProxy) -> CGRect? {
        switch step {
        case .welcome: return nil
        case .open: return anchors[.tile].map { geometry[$0] }
        case .scan: return anchors[.scan].map { geometry[$0] }
        case .clean: return anchors[.clean].map { geometry[$0] }
        case .choose:
            guard let groups = anchors[.groups].map({ geometry[$0] }) else { return nil }
            let shown = anchors[.list].map { groups.intersection(geometry[$0]) } ?? groups
            return shown.isNull || shown.isEmpty ? nil : shown
        }
    }
}

/// The window with the pointed control left out.
private struct GuidedDim: Shape {
    let hole: CGRect?
    var radius: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        if let hole { path.addRoundedRect(in: hole, cornerSize: CGSize(width: radius, height: radius), style: .continuous) }
        return path
    }
}

/// The steps after the welcome: the dim, the ring, and the step's card under the control, or over it where there is no room under.
struct GuidedStepOverlay: View {
    let step: GuidedClean.Step
    let target: CGRect?
    /// The step's button is `Done`.
    let last: Bool
    let skip: () -> Void
    let next: () -> Void
    @State private var cardHeight: CGFloat = 0
    @AccessibilityFocusState private var titled: Bool

    private static let width: CGFloat = 300
    private static let gap = Theme.Space.s4

    var body: some View {
        GeometryReader { geometry in
            let hole = target.map { $0.insetBy(dx: -BoardLayout.guideRingGap, dy: -BoardLayout.guideRingGap) }
            // A button's ring is a capsule; the tile's and the list's follow a tile's corner.
            let radius = step == .choose || step == .open ? Theme.Look.Board.tileRadius + BoardLayout.guideRingGap : (hole?.height ?? 0) / 2
            GuidedDim(hole: hole, radius: radius)
                .fill(Theme.Look.Board.guideScrim, style: FillStyle(eoFill: true))
                // A click on the dim does nothing. In the last step the control takes none either: the tour never leads into a Clean.
                .contentShape(GuidedDim(hole: step == .clean ? nil : hole, radius: radius), eoFill: true)
                .onTapGesture {}
                .overlay(alignment: .top) { LookWindowDragArea().frame(height: BoardLayout.topBar) }
                .accessibilityHidden(true)
            if let hole {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Theme.Look.Board.action, lineWidth: BoardLayout.selectedRing)
                    .frame(width: hole.width, height: hole.height)
                    .position(x: hole.midX, y: hole.midY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                card
                    .frame(width: Self.width)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
                    .opacity(cardHeight > 0 ? 1 : 0)
                    .offset(place(by: hole, in: geometry.size))
            }
        }
        .onAppear { titled = true }
        .onChange(of: step) { titled = true }
    }

    private func place(by hole: CGRect, in size: CGSize) -> CGSize {
        let inset = Theme.Space.s4
        let under = hole.maxY + Self.gap, over = hole.minY - Self.gap - cardHeight
        let y = under + cardHeight + inset <= size.height ? under : max(over, inset)
        // A list with room neither under nor over it takes the card on its own foot.
        let fits = under + cardHeight + inset <= size.height || over >= BoardLayout.topBar
        return CGSize(width: min(max(hole.midX - Self.width / 2, inset), size.width - Self.width - inset),
                      height: fits ? y : size.height - cardHeight - inset)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(title).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.Board.value)
                    .accessibilityAddTraits(.isHeader).accessibilityFocused($titled)
                Text(line).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Theme.Space.s2) {
                GuidedDots(step: step)
                Spacer(minLength: 0)
                if pressesControl || !last { BoardSheetButton(title: "Skip", action: skip).keyboardShortcut(.cancelAction) }
                if !pressesControl {
                    BoardActionButton(title: last ? "Done" : "Next", action: next).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(Theme.Space.s4)
        .background(Theme.Look.Board.tile, in: shape)
        .overlay { shape.strokeBorder(Theme.Look.Board.tileRim, lineWidth: 1) }
        .shadow(color: Theme.Look.Board.popoverShadow, radius: Theme.Look.Board.popoverShadowRadius, y: Theme.Look.Board.popoverShadowY)
        // With no Skip on it, Esc ends the last step as Done does.
        .background { if !pressesControl, last { MenuShortcut(key: .escape, modifiers: [], disabled: false, action: skip) } }
        .accessibilityElement(children: .contain)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Look.Board.tileRadius, style: .continuous) }

    /// The step ends by pressing the control itself, so its card has only Skip.
    private var pressesControl: Bool { step == .open || step == .scan }

    private var title: String {
        switch step {
        case .welcome: ""
        case .open: "Start here"
        case .scan: "Scan first"
        case .choose: "Choose what goes"
        case .clean: "Clean when you’re ready"
        }
    }

    private var line: String {
        switch step {
        case .welcome: ""
        case .open: "Smart Clean finds what you can clear."
        case .scan: "It only reads. Nothing is removed."
        case .choose: "Uncheck anything you want to keep."
        case .clean: "TinySift asks once more before it starts."
        }
    }
}

/// The steps, the current one white.
struct GuidedDots: View {
    let step: GuidedClean.Step

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            ForEach(GuidedClean.Step.allCases, id: \.self) { each in
                Circle().fill(each == step ? Theme.Look.Board.value : Theme.Look.Board.tileTrack)
                    .frame(width: BoardLayout.captionDot, height: BoardLayout.captionDot)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(step.rawValue + 1) of \(GuidedClean.Step.allCases.count)")
    }
}

/// The welcome: a picture of the board, one title, one line, the promise about deleting, `Skip` and `Get Started`.
struct GuidedWelcome: View {
    let skip: () -> Void
    let start: () -> Void
    @AccessibilityFocusState private var titled: Bool

    private static let size = CGSize(width: 560, height: 480)
    private static let pictureHeight: CGFloat = 288

    var body: some View {
        ZStack {
            Theme.Look.Board.guideScrim.contentShape(Rectangle()).onTapGesture {}
                .overlay(alignment: .top) { LookWindowDragArea().frame(height: BoardLayout.topBar) }
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                GuidedPicture().frame(width: Self.size.width, height: Self.pictureHeight).clipped().accessibilityHidden(true)
                VStack(spacing: Theme.Space.s2) {
                    Text("Welcome to TinySift").font(.scaled(.title, .title)).foregroundStyle(Theme.Look.Board.value)
                        .accessibilityAddTraits(.isHeader).accessibilityFocused($titled)
                    Text("See what fills your Mac, and clear it safely.").font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label)
                    Text("Nothing is deleted until you confirm.").font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
                }
                .padding(.top, Theme.Space.s4)
                Spacer(minLength: Theme.Space.s4)
                HStack(spacing: Theme.Space.s2) {
                    GuidedDots(step: .welcome)
                    Spacer(minLength: 0)
                    BoardSheetButton(title: "Skip", action: skip).keyboardShortcut(.cancelAction)
                    BoardActionButton(title: "Get Started", action: start).keyboardShortcut(.defaultAction)
                }
                .padding(BoardLayout.sheetInset)
            }
            .frame(width: Self.size.width, height: Self.size.height)
            .background(Theme.Look.Board.sheet)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Theme.Look.Board.tileRim, lineWidth: 1) }
            .shadow(color: Theme.Look.Board.stripShadow, radius: Theme.Look.Board.stripShadowRadius, y: Theme.Look.Board.stripShadowY)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        .onAppear { titled = true }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Look.Board.stripRadius, style: .continuous) }
}

/// The board in the welcome, drawn by the board's own strips and tiles over fixed figures: never this Mac's, and never an old design.
private struct GuidedPicture: View {
    private static let scale: CGFloat = 0.56

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Theme.Look.Board.action, Theme.Look.Board.sheet], startPoint: .top, endPoint: .bottom)
            VStack(spacing: BoardLayout.stripGap) {
                row(BoardSystem.storageLabel, [Self.disk], BoardClean.label, [Self.projects, Self.smartClean])
                row(BoardTools.label, [Self.largeFiles, Self.duplicates], BoardApps.label, [Self.applications, Self.loginItems])
                row(BoardSystem.label, [Self.cpu, Self.memory], BoardAgents.label, [Self.claude, Self.codex, Self.sessions])
            }
            .padding(BoardLayout.stripGap)
            .background(Theme.Look.Board.window, in: RoundedRectangle(cornerRadius: Theme.Look.Board.stripRadius, style: .continuous))
            .fixedSize()
            .scaleEffect(Self.scale, anchor: .top)
            .frame(height: 0, alignment: .top)
            .padding(.top, Theme.Space.s6)
            // The picture runs out into the card under it.
            LinearGradient(colors: [Theme.Look.Board.sheet.opacity(0), Theme.Look.Board.sheet], startPoint: .center, endPoint: .bottom)
        }
        .allowsHitTesting(false)
    }

    private func row(_ left: String, _ leftTiles: [BoardTileContent], _ right: String, _ rightTiles: [BoardTileContent]) -> some View {
        HStack(alignment: .top, spacing: BoardLayout.stripGap) {
            BoardStrip(label: left) { ForEach(leftTiles) { BoardTile(content: $0) } }
            BoardStrip(label: right) { ForEach(rightTiles) { BoardTile(content: $0) } }
        }
    }

    private static let disk = BoardTileContent(id: "guide-disk", label: "Disk", glyph: .symbol("internaldrive"), width: .three,
                                               state: .value("186 GB free"), caption: "of 494 GB", graphic: .dots(used: 31), lead: true)
    private static let projects = BoardTileContent(id: "guide-projects", label: "Projects", glyph: .symbol(AppState.Screen.projects.icon), width: .two,
                                                   state: .value("12.4 GB"), caption: "1 day ago")
    private static let smartClean = BoardTileContent(id: "guide-smart-clean", label: "Smart Clean", glyph: .broom, width: .two,
                                                     state: .value("8.7 GB found"), caption: "scanned just now", graphic: .go,
                                                     valueTone: .cleanable, segments: [0.4, 0.37, 0.23], barLane: true)
    private static let largeFiles = BoardTileContent(id: "guide-large-files", label: "Large Files", glyph: .symbol(AppState.Screen.largeFiles.icon),
                                                     width: .two, state: .value("2.1 GB"), caption: "over 100 MB")
    private static let duplicates = BoardTileContent(id: "guide-duplicates", label: "Duplicates", glyph: .symbol(AppState.Screen.duplicates.icon), width: .two,
                                                     state: .value("255 MB"), caption: "1 day ago")
    private static let applications = BoardTileContent(id: "guide-applications", label: "Applications", glyph: .symbol(AppState.Screen.apps.icon),
                                                       width: .two, state: .value("56"), caption: "apps")
    private static let loginItems = BoardTileContent(id: "guide-login-items", label: "Login Items", glyph: .symbol(AppState.Screen.loginItems.icon), width: .one,
                                                     state: .value("12"), caption: "items on")
    private static let cpu = BoardTileContent(id: "guide-cpu", label: "CPU", glyph: .ring(.cpu, level: 0.12), width: .one,
                                              state: .value("12%"), caption: "1.4 of 12 cores")
    private static let memory = BoardTileContent(id: "guide-memory", label: "Memory", glyph: .ring(.memory, level: 0.6), width: .one,
                                                 state: .value("14.4 GB"), caption: "of 24 GB")
    private static let claude = BoardTileContent(id: "guide-claude", label: "Claude Code", glyph: .tool(.claudeCode), width: .two,
                                                 state: .value("82%"), caption: "5-hour left", graphic: .bar(0.82))
    private static let codex = BoardTileContent(id: "guide-codex", label: "Codex", glyph: .tool(.codex), width: .two,
                                                state: .value("64%"), caption: "weekly left", graphic: .bar(0.64))
    private static let sessions = BoardTileContent(id: "guide-sessions", label: "Sessions", glyph: .symbol(AppState.Screen.agents.icon),
                                                   width: .one, state: .value("3"), caption: "1 working")
}
