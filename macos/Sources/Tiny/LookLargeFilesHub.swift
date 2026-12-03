import AppKit
import SwiftUI

// Large Files with no list in look v2 (LV-L8, LV-B1's second exception, A16): the hub centred over the
// whole page with no card, as Smart Clean's Idle (`LookSmartCleanHub`), and the list's kind chips at the foot on Idle and while scanning.
// Mock, layout `b`, foot `kinds`, arc `turn`: `.hub`, `.hubcol`, `.kinds`,
// `.nofoot`. What each state shows is `LookLargeFilesHubModel`'s; this draws it and calls what the page called before (`scan()`, `cancel()`,
// the permission guide). The block is one fixed height laid out from its top, and the foot keeps its room when it is absent, so the ring
// and the title keep their place in every state. The first action keeps its place only in the states with no sentence and no figure
// (Idle, no large files, stopped); with a sentence (unreadable, failed, busy) the actions sit under it, as the mock draws. A sentence
// is at most three lines, so it never leaves the block. Before and during a scan the ring is the page's hero
// (SH3, SH9, SH10), the title is one step larger in every state, and a scan's count sits
// under it as a figure, so Stop is under that figure, lower than Start Scan was.
//
// Public API
//   LookLargeFilesHub(files:)    the page's body while it shows no list

struct LookLargeFilesHub: View {
    let files: LargeFilesState
    @Environment(\.permissions) private var permissions
    /// When this hub last started a scan (`systemUptime`, the clock `NSEvent` times clicks on), so the second click of a double-click
    /// on Start Scan is not taken as Stop (`LookLargeFilesHubModel.takesStopClick`). Nil until it starts one.
    @State private var startedAt: TimeInterval?
    /// Start Scan is under the pointer: the hero's glow brightens (SH6).
    @State private var hovering = false

    var body: some View {
        // R7's pair over the home folder only: that is the scan a relaunch resumes (`PendingScan.largeFilesHome`).
        let model = LookLargeFilesHubModel.of(files, reviewsPermissions: permissions != nil,
                                              asksAccess: permissions?.asksBeforeScan == true && files.root == nil)
        VStack(spacing: Theme.Space.s3) {
            column(model)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: LookScanHeroLayout.blockHeight, alignment: .top)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            foot(shows: model.showsFoot)
        }
        .background { shortcuts(model) }
        // Start Scan leaves when a scan starts and never says the pointer left it.
        .onChange(of: model.actions) { _, _ in hovering = false }
    }

    // MARK: The block (mock `.hubcol`)

    private func column(_ model: LookLargeFilesHubModel) -> some View {
        VStack(spacing: Theme.Space.s3) {
            LookRingHub(phase: model.phase, spoken: AppState.Screen.largeFiles.title, value: model.value, hero: model.hero,
                        lit: hovering && model.enabled(.start), symbol: model.mark)
                .padding(.bottom, Theme.Space.s1)
            Text(model.title).font(.scaled(LookScanHeroLayout.titleStep, .title)).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            if let sentence = model.sentence {
                // Core's message has no length limit: three lines at most, the whole text in the tooltip and for VoiceOver.
                Text(sentence).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2)
                    .lineLimit(Self.sentenceLines).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
                    .help(sentence)
                    .accessibilityLabel(sentence)
            }
            if let figure = model.figure { LookHubFigure(figure: figure) }
            if model.actions == [.scanWithoutAccess, .allowAccess], let ask = ScanAccessAsk.of(permissions, pending: .largeFilesHome, scan: start) {
                // R7: the pair where Start Scan was, drawn as Smart Clean's (`ScanAccessAskButtons`).
                ScanAccessAskButtons(ask: ask, blockedReason: model.enabled(.scanWithoutAccess) ? nil : files.scanHeldReason)
            } else {
                HStack(spacing: Theme.Space.s2) {
                    ForEach(model.actions, id: \.self) { button($0, in: model) }
                }
            }
            if let quiet = model.quiet { quietLine(quiet) }
        }
        .multilineTextAlignment(.center)
    }

    @ViewBuilder private func button(_ action: LookLargeFilesHubModel.Action, in model: LookLargeFilesHubModel) -> some View {
        let held = action.scans ? files.scanHeldReason : nil
        let enabled = model.enabled(action)
        switch action {
        case .start:
            // The page's one filled button, drawn as Smart Clean's `Start Scan` (`LookSmartCleanHub.Idle`).
            LookButtonFace(filled: true, lively: true, enabled: enabled, height: LookButtonFace<EmptyView>.forwardHeight, font: .heading) {
                HStack(spacing: Theme.Space.s2) {
                    Image(systemName: action.symbol).font(.icon(.small, .value))
                    Text(action.title)
                }
                .lineLimit(1)
            }
            .modifier(LookActivation<Int>(enabled: enabled, cornerRadius: Theme.Radius.controlFace, offIsButton: true, filledFace: true) {
                perform(action)
            })
            .help(held ?? "")
            .accessibilityElement(children: .ignore).accessibilityLabel(action.title).accessibilityHint(held ?? "")
            .onHover { hovering = $0 }
        case .stop:
            // The button's click, keys and VoiceOver go through the double-click guard; Escape does not (`shortcuts`).
            LookButton(title: action.title, leading: action.symbol) { stopClicked() }
        default:
            // R12: the permission lock draws in the warning tone, the pill's.
            LookButton(title: action.title, leading: action.symbol, leadingTint: action == .reviewPermissions ? Theme.Look.warning : nil) {
                perform(action)
            }
            .disabled(!enabled).help(held ?? "")
        }
    }

    /// Mock `.quietline`: the scope and that the scan only reads, then the folder of a folder's scan. One line; a long folder name
    /// gives way in the middle, so its start and its end stay.
    private func quietLine(_ quiet: LookLargeFilesHubModel.QuietLine) -> some View {
        HStack(spacing: Theme.Space.s1) {
            if let symbol = quiet.symbol { Image(systemName: symbol).font(.icon(.small)).accessibilityHidden(true) }
            Text(quiet.text).numerals().truncationMode(.middle)
        }
        .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
    }

    // MARK: The foot (mock `.kinds`, `.nofoot`)

    /// Always laid out, so its room stays when it is absent (finished states, the floating notice over it) and the hub never moves.
    private func foot(shows: Bool) -> some View {
        LookKindChipsShown(chips: LargeFilesLens.allCases.map { kind in
            LookKindChips<LargeFilesLens>.Chip(kind: kind, symbol: kind.symbol, name: kind.name, fullName: kind.fullName, count: nil)
        }, label: LookLargeFilesHubModel.footLabel, value: LookLargeFilesHubModel.footValue())
        .opacity(shows ? 1 : 0)
        .accessibilityHidden(!shows)
    }

    // MARK: Actions

    private func perform(_ action: LookLargeFilesHubModel.Action) {
        switch action {
        case .start, .scanAgain: start()
        case .stop: files.cancel()
        case .reviewPermissions: permissions?.showGuide(.fullDiskAccess)
        case .scanWithoutAccess:
            permissions?.scanWithoutAccess()
            start()
        case .allowAccess: permissions?.allowAccess(thenScan: .largeFilesHome)
        }
    }

    /// Starts the scan, noting when, for the double-click guard on Stop.
    private func start() {
        if files.scan() != nil { startedAt = ProcessInfo.processInfo.systemUptime }
    }

    /// The Stop button's click: ignored when it is the second click of the double-click that started the scan.
    private func stopClicked() {
        let since = startedAt.map { ProcessInfo.processInfo.systemUptime - $0 }
        guard LookLargeFilesHubModel.takesStopClick(sinceStart: since, interval: NSEvent.doubleClickInterval) else { return }
        perform(.stop)
    }

    /// The hub's keys (`LookLargeFilesHubModel.commandR`, `escapeStops`): ⌘R starts the scan on Idle and scans again once finished,
    /// Escape stops a scan at once.
    @ViewBuilder private func shortcuts(_ model: LookLargeFilesHubModel) -> some View {
        if let scan = model.commandR {
            LookShortcutButton(title: scan.title, key: KeyboardShortcut("r", modifiers: .command), enabled: model.enabled(scan)) { perform(scan) }
        }
        if model.escapeStops {
            LookShortcutButton(title: LookLargeFilesHubModel.Action.stop.title, key: .cancelAction) { perform(.stop) }
        }
    }

    /// The most lines a sentence takes; the rest is in its tooltip and VoiceOver label.
    static let sentenceLines = 3
}
