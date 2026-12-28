import SwiftUI

// The onboarding cards as drawn (spec 2026-12-24-onboarding-and-tour): one card over the dimmed board, its picture above, a title and a
// line or two under it. The pictures use fixed figures and only play: they read nothing and press nothing.
//
// Public API
//   GuidedCleanHost(state:)   the flow on the window's state

/// The flow on the window's state, in its own view so only it redraws as the flow moves.
struct GuidedCleanHost: View {
    let state: AppState
    @State private var relaunchOutcome: AppRelaunch.Outcome?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let card = state.guidedCard
        ZStack {
            if let card {
                GuidedCardView(card: card, cards: state.guidedCards, relaunches: relaunches, note: card == .access ? note : nil,
                               skip: { state.guidedEnd() }, next: { state.guidedNext() }, share: { state.guidedShare() }, openSettings: { state.guidedOpenSettings() },
                               reopen: reopen)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? Theme.Motion.quick : Theme.Motion.base, value: card)
        .environment(\.colorScheme, .dark)
        // Also on a window opened again: access may have come while it was closed.
        .onChange(of: state.guidedHasAccess, initial: true) { state.guidedAccessChanged() }
        .onChange(of: card) { relaunchOutcome = nil }
    }

    private var activity: AppRelaunch.Activity {
        AppRelaunch.Activity(actionRunning: state.actions.isRunning, cleanBusy: state.clean.isBusy,
                             writeElsewhere: state.clean.writeElsewhere(), scanElsewhere: state.clean.scanElsewhere())
    }

    /// As in the app's guide: offered once System Settings was opened, while access still does not read as granted.
    private var relaunches: Bool {
        state.permissions.openedSettingsFor == .fullDiskAccess && AppRelaunch.offered(for: state.permissions.observation(.fullDiskAccess))
    }

    /// What went wrong on the last card, in the place of its line.
    private var note: String? {
        if state.permissions.settingsOpenFailed == .fullDiskAccess { return PermissionCopy.openedSettingsFallback(.fullDiskAccess) }
        switch relaunchOutcome {
        case .blocked(let reason): return reason
        case .couldNotStart: return AppRelaunch.failedNote
        case .secondCopyOpen: return AppRelaunch.secondCopyNote
        case .relaunching, nil: return nil
        }
    }

    private func reopen() {
        relaunchOutcome = nil
        Task { @MainActor in relaunchOutcome = await AppRelaunch.perform({ activity }, using: SystemAppRelauncher()) }
    }
}

/// One card: the dim, the picture, the words and the buttons.
struct GuidedCardView: View {
    let card: GuidedClean.Card
    let cards: [GuidedClean.Card]
    let relaunches: Bool
    let note: String?
    let skip: () -> Void
    let next: () -> Void
    let share: () -> Void
    let openSettings: () -> Void
    let reopen: () -> Void
    @AccessibilityFocusState private var titled: Bool

    private static let size = CGSize(width: 560, height: 480)
    private static let pictureHeight: CGFloat = 288

    var body: some View {
        ZStack {
            Theme.Look.Board.guideScrim.contentShape(Rectangle()).onTapGesture {}
                .overlay(alignment: .top) { LookWindowDragArea().frame(height: BoardLayout.topBar) }
                .accessibilityHidden(true)
            VStack(spacing: 0) {
                ZStack(alignment: .top) {
                    LinearGradient(colors: [Theme.Look.Board.action, Theme.Look.Board.sheet], startPoint: .top, endPoint: .bottom)
                        .accessibilityHidden(true)
                    picture.id(card).transition(.opacity)
                }
                .frame(width: Self.size.width, height: Self.pictureHeight).clipped()
                words.padding(.top, Theme.Space.s4).padding(.horizontal, BoardLayout.sheetInset)
                Spacer(minLength: Theme.Space.s2)
                bar.padding(BoardLayout.sheetInset)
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
        .onChange(of: card) { titled = true }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Look.Board.stripRadius, style: .continuous) }

    @ViewBuilder private var picture: some View {
        switch card {
        case .welcome: GuidedPicture().accessibilityHidden(true)
        case .scan: GuidedScanDemo().accessibilityHidden(true)
        case .clean: GuidedChoiceDemo().accessibilityHidden(true)
        case .share: GuidedUsageLists()
        case .access: GuidedAccessSteps()
        }
    }

    private var words: some View {
        VStack(spacing: Theme.Space.s2) {
            Text(title).font(.scaled(.title, .title)).foregroundStyle(Theme.Look.Board.value)
                .accessibilityAddTraits(.isHeader).accessibilityFocused($titled)
            if let note {
                Text(note).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.warning).fixedSize(horizontal: false, vertical: true)
                    .task(id: note) { AccessibilityNotification.Announcement(note).post() }
            } else {
                Text(line).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label)
                if let promise { Text(promise).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption) }
            }
        }
        .multilineTextAlignment(.center)
    }

    private var bar: some View {
        HStack(spacing: Theme.Space.s2) {
            GuidedDots(card: card, cards: cards)
            Spacer(minLength: 0)
            BoardSheetButton(title: card == .access || card == .share ? PermissionCopy.notNow : "Skip", action: card == .share ? next : skip)
                .keyboardShortcut(.cancelAction)
            if card == .share {
                // No Return key: pressing it through the cards must not turn sharing on.
                BoardActionButton(title: UsageSharingCopy.share, action: share)
            } else if card == .access {
                if relaunches { BoardSheetButton(title: AppRelaunch.title, action: reopen) }
                BoardActionButton(title: PermissionCopy.openSettings, action: openSettings).keyboardShortcut(.defaultAction)
            } else {
                BoardActionButton(title: card == cards.last ? "Done" : "Next", action: next).keyboardShortcut(.defaultAction)
            }
        }
    }

    private var title: String {
        switch card {
        case .welcome: "Welcome to TinySift"
        case .scan: "Scan first"
        case .clean: "Choose, then clean"
        case .share: UsageSharingCopy.cardTitle
        case .access: "Full Disk Access"
        }
    }

    private var line: String {
        switch card {
        case .welcome: "See what fills your Mac, and clear it safely."
        case .scan: "Smart Clean finds what you can clear."
        case .clean: "Uncheck anything you want to keep."
        case .share: UsageSharingCopy.cardLine
        case .access: "Without it, some folders are left out of the scan."
        }
    }

    private var promise: String? {
        switch card {
        case .welcome: "Nothing is deleted until you confirm."
        case .scan: "It only reads. Nothing is removed."
        case .clean: "TinySift asks once more before it starts."
        case .share: UsageSharingCopy.cardPromise
        case .access: nil
        }
    }
}

/// One dot a card, the current one white and long.
private struct GuidedDots: View {
    let card: GuidedClean.Card
    let cards: [GuidedClean.Card]

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            ForEach(cards, id: \.self) { each in
                Capsule().fill(each == card ? Theme.Look.Board.value : Theme.Look.Board.tileTrack)
                    .frame(width: each == card ? Theme.Space.s4 : BoardLayout.captionDot, height: BoardLayout.captionDot)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\((cards.firstIndex(of: card) ?? 0) + 1) of \(cards.count)")
    }
}

/// The scan's demo: Smart Clean's own tile runs its bar once and ends on what it found.
private struct GuidedScanDemo: View {
    @State private var done = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsMotion

    private static let places = 40
    private static let scale: CGFloat = 1.7
    private static let names = ["App Caches", "Package Caches", "Xcode", "Test Browsers"]

    var body: some View {
        BoardTile(content: tile)
            .shadow(color: Theme.Look.Board.popoverShadow, radius: Theme.Look.Board.popoverShadowRadius, y: Theme.Look.Board.popoverShadowY)
            .scaleEffect(Self.scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(false)
            .task {
                guard !reduceMotion, playsMotion else {
                    done = Self.places
                    return
                }
                try? await Task.sleep(for: .milliseconds(500))
                while done < Self.places, !Task.isCancelled {
                    done += 1
                    try? await Task.sleep(for: .milliseconds(70))
                }
            }
    }

    private var tile: BoardTileContent {
        guard done < Self.places else {
            return BoardTileContent(id: "guide-demo", label: "Smart Clean", glyph: .broom, width: .two, state: .value("8.7 GB found"),
                                    caption: BoardTools.caption(BoardClean.reviewAndClean, age: "just now"), graphic: .go, valueTone: .cleanable,
                                    emphasis: .ready, shortCaption: BoardClean.reviewAndClean, segments: [0.47, 0.37, 0.16], barLane: true)
        }
        let name = Self.names[min(done * Self.names.count / Self.places, Self.names.count - 1)]
        return BoardTileContent(id: "guide-demo", label: "Smart Clean", glyph: .broom, width: .two, state: .scanning,
                                caption: "\(name) · \(done) of \(Self.places)", graphic: .stop,
                                progress: Double(done) / Double(Self.places), barLane: true)
    }
}

/// The groups' demo: a pointer unticks a group to keep, the Clean button's figure follows, and the pointer ends on Clean.
private struct GuidedChoiceDemo: View {
    private enum Spot: Hashable { case rest, tick, clean }

    private struct Spots: PreferenceKey {
        static let defaultValue: [Spot: Anchor<CGPoint>] = [:]
        static func reduce(value: inout [Spot: Anchor<CGPoint>], nextValue: () -> [Spot: Anchor<CGPoint>]) {
            value.merge(nextValue()) { _, new in new }
        }
    }

    @State private var pointer = Spot.rest
    @State private var keeps = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsMotion

    private static let width: CGFloat = 440

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text("8.7 GB").font(.scaled(.title, .title)).foregroundStyle(Theme.Look.Board.cleanable)
                Text("found").font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
            }
            .anchorPreference(key: Spots.self, value: .trailing) { [.rest: $0] }
            row("Package Caches", "Downloads again", "4.1 GB", ticked: true)
            row("App Caches", "Rebuilds itself", "3.2 GB", ticked: !keeps, spot: .tick)
            row("Old Downloads", "Your files", "1.4 GB", ticked: false)
            HStack {
                Spacer(minLength: 0)
                BoardActionButton(title: keeps ? "Clean 4.1 GB…" : "Clean 7.3 GB…", action: {}).focusable(false)
                    .anchorPreference(key: Spots.self, value: .center) { [.clean: $0] }
            }
        }
        .padding(Theme.Space.s4)
        .frame(width: Self.width)
        .background(Theme.Look.Board.tile, in: shape)
        .overlay { shape.strokeBorder(Theme.Look.Board.tileRim, lineWidth: 1) }
        .shadow(color: Theme.Look.Board.popoverShadow, radius: Theme.Look.Board.popoverShadowRadius, y: Theme.Look.Board.popoverShadowY)
        .overlayPreferenceValue(Spots.self) { spots in
            GeometryReader { geometry in
                if let spot = spots[pointer] {
                    let point = geometry[spot]
                    // The arrow's tip, its image's top left corner, is what points.
                    Image(systemName: "cursorarrow").font(.icon(.medium, .value)).foregroundStyle(Theme.Look.Board.value)
                        .shadow(color: Theme.Look.Board.popoverShadow, radius: 2)
                        .offset(x: point.x, y: point.y)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .task {
            guard !reduceMotion, playsMotion else {
                keeps = true
                pointer = .clean
                return
            }
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(Theme.Motion.slow) { pointer = .tick }
            try? await Task.sleep(for: .milliseconds(900))
            keeps = true
            try? await Task.sleep(for: .milliseconds(900))
            withAnimation(Theme.Motion.slow) { pointer = .clean }
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Look.Board.tileRadius, style: .continuous) }

    private func row(_ name: String, _ pill: String, _ size: String, ticked: Bool, spot: Spot? = nil) -> some View {
        HStack(spacing: Theme.Space.s3) {
            LookTickBox(mark: ticked ? .on : .off)
                .anchorPreference(key: Spots.self, value: .center) { anchor in spot.map { [$0: anchor] } ?? [:] }
            Text(name).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value)
            Text(pill).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
            Spacer(minLength: 0)
            Text(size).font(.scaled(.label, .value)).foregroundStyle(ticked ? Theme.Look.Board.value : Theme.Look.Board.caption)
        }
        .lineLimit(1)
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s3)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
    }
}

/// The app's own three steps to Full Disk Access (`PermissionCopy.fullDiskSteps`), read by VoiceOver as in its guide.
private struct GuidedAccessSteps: View {
    private static let width: CGFloat = 468

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.tileRadius, style: .continuous)
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            ForEach(Array(PermissionCopy.fullDiskSteps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
                    Text("\(index + 1)").font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value)
                        .frame(width: Theme.Space.s6, height: Theme.Space.s6)
                        .background(Theme.Look.Board.row, in: Circle())
                    step.text(icon: PermissionGuideView.appIcon).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.value)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("Step \(index + 1): \(step.spoken)")
            }
        }
        .padding(Theme.Space.s6)
        .frame(width: Self.width, alignment: .leading)
        .background(Theme.Look.Board.tile, in: shape)
        .overlay { shape.strokeBorder(Theme.Look.Board.tileRim, lineWidth: 1) }
        .shadow(color: Theme.Look.Board.popoverShadow, radius: Theme.Look.Board.popoverShadowRadius, y: Theme.Look.Board.popoverShadowY)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// What sharing sends and what it never sends, side by side, over what is sent apart from it; read by VoiceOver, since it is what the person agrees to.
private struct GuidedUsageLists: View {
    private static let width: CGFloat = 492

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.tileRadius, style: .continuous)
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            HStack(alignment: .top, spacing: Theme.Space.s4) {
                list(UsageSharingCopy.sentTitle, UsageSharingCopy.sentShort, symbol: "checkmark", tone: Theme.Look.Board.cleanable)
                list(UsageSharingCopy.neverTitle, UsageSharingCopy.never, symbol: "xmark", tone: Theme.Look.Board.caption)
            }
            Text(UsageSharingCopy.sentApart).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Space.s6)
        .frame(width: Self.width, alignment: .leading)
        .background(Theme.Look.Board.tile, in: shape)
        .overlay { shape.strokeBorder(Theme.Look.Board.tileRim, lineWidth: 1) }
        .shadow(color: Theme.Look.Board.popoverShadow, radius: Theme.Look.Board.popoverShadowRadius, y: Theme.Look.Board.popoverShadowY)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func list(_ title: String, _ lines: [String], symbol: String, tone: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            Text(title).font(.scaled(.label, .title)).foregroundStyle(Theme.Look.Board.value).accessibilityAddTraits(.isHeader)
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Image(systemName: symbol).font(.icon(.micro, weight: .semibold)).foregroundStyle(tone).frame(width: Theme.Space.s3)
                        .accessibilityHidden(true)
                    Text(line).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

/// The board in the welcome, drawn by the board's own strips and tiles over fixed figures: never this Mac's, and never an old design.
private struct GuidedPicture: View {
    /// The tabs' strips are narrower than the one board's rows, so they draw larger in the same card.
    private static var scale: CGFloat { BoardTabsSwitch.isOn ? 0.8 : 0.56 }

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: BoardLayout.stripGap) {
                if BoardTabsSwitch.isOn {
                    // The Clean tab, where the window opens (D310).
                    strip(BoardSystem.storageLabel, [Self.disk, Self.trash])
                    strip(BoardClean.label, [Self.smartClean, Self.projects])
                    strip(BoardTools.label, [Self.largeFiles, Self.duplicates, Self.browsers])
                } else {
                    row(BoardSystem.storageLabel, [Self.disk, Self.trash], BoardApps.label, [Self.applications, Self.loginItems])
                    strip(BoardClean.label, [Self.smartClean, Self.projects, Self.largeFiles, Self.duplicates, Self.browsers])
                    row(BoardSystem.label, [Self.cpu, Self.memory], BoardAgents.label, [Self.claude, Self.codex, Self.sessions])
                }
            }
            .environment(\.boardBarLane, true)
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
            strip(left, leftTiles)
            strip(right, rightTiles)
        }
    }

    private func strip(_ label: String, _ tiles: [BoardTileContent]) -> some View {
        BoardStrip(label: label) { ForEach(tiles) { BoardTile(content: $0) } }
    }

    private static let disk = BoardTileContent(id: "guide-disk", label: "Disk", glyph: .symbol("internaldrive"), width: .three,
                                               state: .value("186 GB free"), caption: "of 494 GB", graphic: .dots(used: 31))
    private static let trash = BoardTileContent(id: "guide-trash", label: BoardTrash.label, glyph: .symbol("trash"), width: .one,
                                                state: .value("2.3 GB"), caption: BoardTrash.clickToEmpty)
    private static let projects = BoardTileContent(id: "guide-projects", label: "Projects", glyph: .symbol(AppState.Screen.projects.icon), width: .two,
                                                   state: .value("12.4 GB"), caption: "1 day ago")
    private static let smartClean = BoardTileContent(id: "guide-smart-clean", label: "Smart Clean", glyph: .broom, width: BoardLayout.smartCleanWidth,
                                                     state: .value("8.7 GB found"),
                                                     caption: BoardTools.caption(BoardClean.reviewAndClean, age: "just now"), graphic: .go,
                                                     valueTone: .cleanable, emphasis: .ready, shortCaption: BoardClean.reviewAndClean,
                                                     segments: [0.4, 0.37, 0.23], barLane: true)
    private static let largeFiles = BoardTileContent(id: "guide-large-files", label: "Large Files", glyph: .symbol(AppState.Screen.largeFiles.icon),
                                                     width: BoardTabsSwitch.isOn ? .two : .one, state: .value("2.1 GB"), caption: "over 100 MB")
    private static let duplicates = BoardTileContent(id: "guide-duplicates", label: "Duplicates", glyph: .symbol(AppState.Screen.duplicates.icon), width: .one,
                                                     state: .value("255 MB"), caption: "1 day ago")
    private static let browsers = BoardTileContent(id: "guide-browsers", label: "Browsers", glyph: .symbol(AppState.Screen.browsers.icon), width: .one,
                                                   state: .value("640 MB"), caption: "1 day ago")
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
