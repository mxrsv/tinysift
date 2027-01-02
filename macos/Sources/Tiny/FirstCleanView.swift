import SwiftUI
import TinyEngine

// The first clean in the welcome as drawn (spec 2026-12-24-onboarding-and-tour, Part C): one card over the dimmed board that changes in place.
//
// Public API
//   FirstCleanHost(state:relaunches:note:reopen:)   the card on the window's state, from `GuidedCleanHost`
//   FirstCleanCardView(model:items:actions:)        the card for one moment

struct FirstCleanHost: View {
    let state: AppState
    let relaunches: Bool
    let note: String?
    let reopen: () -> Void
    @Environment(\.alertMonitor) private var alerts

    var body: some View {
        // A running clean's level is paced by the clock, as its tile's.
        TimelineView(.periodic(from: .now, by: state.firstCleanStage == .cleaning ? 0.25 : 60)) { clock in
            if let model = state.firstCleanModel(now: clock.date, relaunches: relaunches, note: note, permission: alerts?.permission) {
                FirstCleanCardView(model: model, items: { FirstCleanFound.items(of: $0, clean: state.clean) }, actions: actions)
            }
        }
        // Back from System Settings, perhaps with notifications allowed.
        .task(id: state.firstCleanStage) { if state.firstCleanStage == .done { await alerts?.refreshPermission() } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await alerts?.refreshPermission() }
        }
    }

    private var actions: FirstCleanCardView.Actions {
        let state = state
        return FirstCleanCardView.Actions(
            scan: { state.firstCleanScan() }, end: { state.firstCleanEnd() }, stop: { state.boardStopSmartClean() },
            clean: { state.boardRequestClean() }, review: { state.openReviewSheet(.top) },
            findMore: { state.firstCleanFindMore() }, back: { state.firstCleanBack() },
            openSettings: { state.firstCleanOpenSettings() }, reopen: reopen,
            details: {
                state.boardTrail = []
                state.boardSheet = .result
            },
            lowSpace: .lowSpace(state, alerts: alerts))
    }
}

struct FirstCleanCardView: View {
    struct Actions {
        var scan: () -> Void = {}
        /// Skip, Not Now and Done.
        var end: () -> Void = {}
        var stop: () -> Void = {}
        var clean: () -> Void = {}
        var review: () -> Void = {}
        var findMore: () -> Void = {}
        var back: () -> Void = {}
        var openSettings: () -> Void = {}
        var reopen: () -> Void = {}
        var details: () -> Void = {}
        var lowSpace = BoardResultSheetView.Actions()
    }

    let model: FirstCleanModel
    var items: (String) -> [FirstCleanFound.Item] = { _ in [] }
    var actions = Actions()
    /// The group whose items show under it; a scene opens one.
    @State var opened: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var titled: Bool

    private static let size = CGSize(width: 560, height: 520)
    private static let wide: CGFloat = 280
    private static let logo: CGFloat = 72

    /// The card's picture, for its fade and VoiceOver: a figure that moves changes neither.
    private var page: Int {
        switch model.body {
        case .welcome: 0
        case .scanning: 1
        case .found: 2
        case .access: 3
        case .cleaning: 4
        case .done: 5
        }
    }

    var body: some View {
        ZStack {
            Theme.Look.Board.guideScrim.contentShape(Rectangle()).onTapGesture {}
                .overlay(alignment: .top) { LookWindowDragArea().frame(height: BoardLayout.topBar) }
                .accessibilityHidden(true)
            content
                .id(page).transition(.opacity)
                .padding(Theme.Space.s6)
                .frame(width: Self.size.width, height: Self.size.height)
                .background(Theme.Look.Board.sheet)
                .clipShape(shape)
                .overlay { shape.strokeBorder(Theme.Look.Board.tileRim, lineWidth: 1) }
                .shadow(color: Theme.Look.Board.stripShadow, radius: Theme.Look.Board.stripShadowRadius, y: Theme.Look.Board.stripShadowY)
                .animation(BoardMotion.base(reduceMotion), value: page)
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
        }
        .onAppear { titled = true }
        .onChange(of: page) {
            titled = true
            opened = nil
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Look.Board.stripRadius, style: .continuous) }

    @ViewBuilder private var content: some View {
        switch model.body {
        case .welcome: welcome
        case .scanning(let work): working(work, stopsOnEsc: true)
        case .found(let found, let asksAccess, let held, let rescans): result(found, asksAccess: asksAccess, held: held, rescans: rescans)
        case .access(let relaunches): access(relaunches: relaunches)
        case .cleaning(let work): working(work, stopsOnEsc: false)
        case .done(let result, let lowSpace): done(result, lowSpace: lowSpace)
        }
    }

    // MARK: Pages

    private var welcome: some View {
        VStack(spacing: Theme.Space.s6) {
            Spacer(minLength: 0)
            PermissionGuideView.appIcon.resizable().interpolation(.high).frame(width: Self.logo, height: Self.logo).accessibilityHidden(true)
            heading(FirstCleanCopy.welcomeTitle, FirstCleanCopy.promise)
            Spacer(minLength: 0)
            buttons(FirstCleanCopy.scan, actions.scan, FirstCleanCopy.skip, actions.end)
        }
    }

    private func working(_ work: FirstCleanModel.Work, stopsOnEsc: Bool) -> some View {
        VStack(spacing: Theme.Space.s6) {
            Spacer(minLength: 0)
            figure(work.figure, work.words)
            VStack(spacing: Theme.Space.s3) {
                BoardBar(share: work.share).frame(height: BoardLayout.bar)
                Text(work.line).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff()
            }
            .frame(width: Self.wide + Self.logo)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(work.line).accessibilityValue("\(Int((work.share * 100).rounded())) percent")
            Spacer(minLength: 0)
            BoardSheetButton(title: FirstCleanCopy.stop, size: BoardLayout.popoverButton, action: actions.stop)
                .keyboardShortcut(stopsOnEsc ? .cancelAction : nil).disabled(!work.stops)
        }
    }

    private func result(_ found: FirstCleanFound, asksAccess: Bool, held: String?, rescans: Bool) -> some View {
        VStack(spacing: Theme.Space.s4) {
            if found.isReady {
                figure(found.figure, model.note ?? held ?? (found.comesBack ? FirstCleanCopy.readyComesBack : FirstCleanCopy.ready),
                       warns: model.note != nil || held != nil)
                groups(found)
            } else {
                Spacer(minLength: 0)
                heading(found.findsMore ? FirstCleanCopy.pickTitle : FirstCleanCopy.nothingTitle, found.findsMore ? FirstCleanCopy.pickLine : FirstCleanCopy.nothingLine)
                Spacer(minLength: 0)
            }
            if asksAccess {
                HStack(spacing: Theme.Space.s3) {
                    Image(systemName: "lock").font(.icon(.small)).foregroundStyle(Theme.Look.Board.label).accessibilityHidden(true)
                    Text(FirstCleanCopy.moreLine).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    BoardSheetButton(title: FirstCleanCopy.findMore, action: actions.findMore)
                }
                .padding(.leading, BoardLayout.sheetRowInset)
            }
            if rescans {
                buttons(FirstCleanCopy.scanAgain, actions.scan, PermissionCopy.notNow, actions.end)
            } else if found.isReady {
                buttons(FirstCleanCopy.clean(found.figure), actions.clean, PermissionCopy.notNow, actions.end, disabled: held != nil)
            } else if found.findsMore {
                buttons(FirstCleanCopy.review, actions.review, PermissionCopy.notNow, actions.end)
            } else {
                BoardActionButton(title: FirstCleanCopy.done, height: BoardLayout.goButton, width: Self.wide, action: actions.end).keyboardShortcut(.defaultAction)
            }
        }
    }

    private func groups(_ found: FirstCleanFound) -> some View {
        VStack(spacing: BoardLayout.sheetRowLine) {
            ForEach(found.groups) { group in
                FirstCleanGroupRow(group: group, items: opened == group.id ? items(group.id) : nil) {
                    opened = opened == group.id ? nil : group.id
                }
            }
        }
        .lookTableScroll(rows: found.groups.count)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func access(relaunches: Bool) -> some View {
        VStack(spacing: Theme.Space.s6) {
            heading(FirstCleanCopy.accessTitle, FirstCleanCopy.accessLine)
            GuidedAccessSteps()
            HStack(spacing: Theme.Space.s2) {
                if relaunches { BoardSheetButton(title: AppRelaunch.title, size: BoardLayout.goButton, action: actions.reopen) }
                BoardActionButton(title: PermissionCopy.openSettings, height: BoardLayout.goButton, width: relaunches ? nil : Self.wide, action: actions.openSettings)
                    .keyboardShortcut(.defaultAction)
            }
            quiet(FirstCleanCopy.back, actions.back)
        }
    }

    private func done(_ result: BoardResult, lowSpace: LowSpaceInviteRow?) -> some View {
        VStack(spacing: Theme.Space.s6) {
            Spacer(minLength: 0)
            if let lead = result.figures.first { figure(lead.text, lead.word, green: result.leadIsCleanable) }
            if let disk = result.disk {
                VStack(spacing: Theme.Space.s2) {
                    BoardResultBar(disk: disk)
                    HStack {
                        Text(disk.nowLine).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value)
                        Spacer(minLength: Theme.Space.s3)
                        if let was = disk.wasLine { Text(was).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption) }
                    }
                    .numerals().accessibilityElement(children: .combine)
                }
            }
            if let detail = FirstCleanModel.detail(of: result) {
                HStack(spacing: Theme.Space.s3) {
                    Text(detail).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    BoardSheetButton(title: FirstCleanCopy.details, action: actions.details)
                }
                .padding(.leading, BoardLayout.sheetRowInset)
            }
            if let lowSpace { BoardLowSpaceInvite(row: lowSpace, actions: actions.lowSpace) }
            Spacer(minLength: 0)
            BoardActionButton(title: FirstCleanCopy.done, height: BoardLayout.goButton, width: Self.wide, action: actions.end).keyboardShortcut(.defaultAction)
        }
    }

    // MARK: Parts

    private func heading(_ title: String, _ line: String) -> some View {
        VStack(spacing: Theme.Space.s2) {
            Text(title).font(.scaled(.figure, .title)).foregroundStyle(Theme.Look.Board.value)
                .accessibilityAddTraits(.isHeader).accessibilityFocused($titled)
            words(model.note ?? line, warns: model.note != nil)
        }
        .multilineTextAlignment(.center)
    }

    private func figure(_ figure: String, _ line: String, green: Bool = true, warns: Bool = false) -> some View {
        VStack(spacing: Theme.Space.s1) {
            Text(figure).font(Theme.number(.display)).foregroundStyle(green ? Theme.Look.Board.cleanable : Theme.Look.Board.value).lineLimit(1).fixedSize()
            words(line, warns: warns)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader).accessibilityFocused($titled)
    }

    private func words(_ line: String, warns: Bool) -> some View {
        Text(line).font(.scaled(.lead)).foregroundStyle(warns ? Theme.Look.Board.warning : Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
    }

    /// The card's one blue button over the quiet way out.
    private func buttons(_ title: String, _ action: @escaping () -> Void, _ other: String, _ leave: @escaping () -> Void, disabled: Bool = false) -> some View {
        VStack(spacing: Theme.Space.s2) {
            BoardActionButton(title: title, height: BoardLayout.goButton, width: Self.wide, action: action).keyboardShortcut(.defaultAction).disabled(disabled)
            quiet(other, leave)
        }
    }

    private func quiet(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.label)
                .padding(.horizontal, Theme.Space.s4).frame(height: BoardLayout.sheetButton).contentShape(Rectangle())
        }
        .buttonStyle(.boardButton)
        .keyboardShortcut(.cancelAction)
    }
}

/// One group of the result: its icon, name and size, and its items under it while it is open.
private struct FirstCleanGroupRow: View {
    let group: FirstCleanFound.Group
    /// Nil while closed.
    let items: [FirstCleanFound.Item]?
    let toggle: () -> Void
    @State private var hovering = false

    private static let limit = 5

    var body: some View {
        VStack(spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: BoardLayout.sheetRowSpace) {
                    Image(systemName: group.symbol).font(.icon(.small)).foregroundStyle(Theme.Look.Board.label).frame(width: BoardLayout.sheetRowMark)
                    Text(group.name).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                    Spacer(minLength: Theme.Space.s3)
                    Text(group.size).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value).numerals().lineLimit(1)
                    Image(systemName: items == nil ? "chevron.right" : "chevron.down").font(.icon(.micro, .value)).foregroundStyle(Theme.Look.Board.caption)
                }
                .padding(.horizontal, BoardLayout.sheetRowInset)
                .frame(height: BoardLayout.sheetGroupRow)
                .contentShape(Rectangle())
            }
            .buttonStyle(.boardButton)
            .onHover { hovering = $0 }
            .accessibilityLabel("\(group.name), \(group.size)")
            .accessibilityValue(items == nil ? "collapsed" : "expanded")
            if let items {
                ForEach(items.prefix(Self.limit)) { item in line(item.name, item.size) }
                if items.count > Self.limit { line("\(items.count - Self.limit) more", "") }
                Color.clear.frame(height: Theme.Space.s2).accessibilityHidden(true)
            }
        }
        .background(hovering ? Theme.Look.Board.rowHover : Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
    }

    private func line(_ name: String, _ size: String) -> some View {
        HStack(spacing: Theme.Space.s3) {
            Text(verbatim: name).lineLimit(1).truncationMode(.middle).mayCutOff()
            Spacer(minLength: Theme.Space.s3)
            Text(verbatim: size).numerals().lineLimit(1).fixedSize()
        }
        .font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label)
        .padding(.leading, BoardLayout.sheetRowInset + BoardLayout.sheetRowMark + BoardLayout.sheetRowSpace).padding(.trailing, BoardLayout.sheetRowInset)
        .frame(height: BoardLayout.sheetNameRow)
        .accessibilityElement(children: .combine)
    }
}
