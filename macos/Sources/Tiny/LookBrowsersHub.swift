import AppKit
import SwiftUI

// The Browsers page with no list, as a hub (SH4, SH5, SH9, SH10; mock
// `dir=b`, `page=browsers`): the ring with the page's hero, the title, the
// scan's figure or a failed scan's sentence, and the state's one action, centred over the page with no card, as Large Files' hub
// (`LookLargeFilesHub`). What each state shows is `LookBrowsersHubModel`'s; this draws it and calls the page's own scan and cancel.
// The block is one fixed height laid out from its top, so the ring and the title keep their place in every state. Stop sits under the
// figure, lower than Start Scan was, and ignores the second click of the double-click that started the scan, as Large Files' does.
//
// Public API
//   LookBrowsersHub(model:scan:stop:)   the page's body while it shows no list; `scan` answers whether a scan started
//   LookHubStartButton(title:symbol:held:hovering:action:)   a hub's one filled button, as Smart Clean's and Large Files' Start Scan

struct LookBrowsersHub: View {
    let model: LookBrowsersHubModel
    let scan: () -> Bool
    let stop: () -> Void
    /// When this hub last started a scan (`systemUptime`), so the second click of a double-click on Start Scan is not taken as Stop.
    @State private var startedAt: TimeInterval?
    /// Start Scan is under the pointer: the hero's glow brightens (SH6).
    @State private var hovering = false

    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            LookRingHub(phase: model.phase, spoken: BrowsersCopy.title, value: model.value, hero: model.hero, lit: hovering, symbol: model.mark)
                .padding(.bottom, Theme.Space.s1)
            Text(model.title).font(.scaled(LookScanHeroLayout.titleStep, .title)).lineLimit(1).accessibilityAddTraits(.isHeader)
            if let sentence = model.sentence {
                // Core's message has no length limit: three lines at most, the whole text in the tooltip and for VoiceOver.
                Text(sentence).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2)
                    .lineLimit(LookLargeFilesHub.sentenceLines).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
                    .help(sentence)
                    .accessibilityLabel(sentence)
            }
            if let figure = model.figure { LookHubFigure(figure: figure) }
            HStack(spacing: Theme.Space.s2) {
                ForEach(model.actions, id: \.self) { button($0) }
            }
            .padding(.top, Theme.Space.s1)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(height: LookScanHeroLayout.blockHeight, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { shortcuts }
        // Start Scan leaves when a scan starts and never says the pointer left it.
        .onChange(of: model.actions) { _, _ in hovering = false }
    }

    @ViewBuilder private func button(_ action: LookBrowsersHubModel.Action) -> some View {
        switch action {
        case .start:
            LookHubStartButton(title: action.title, symbol: action.symbol, held: model.held, hovering: $hovering) { perform(action) }
        case .stop:
            LookButton(title: action.title, leading: action.symbol) { stopClicked() }
        default:
            LookButton(title: action.title, leading: action.symbol) { perform(action) }
                .disabled(!model.enabled(action)).help(model.held ?? "")
        }
    }

    private func perform(_ action: LookBrowsersHubModel.Action) {
        switch action {
        case .start, .scanAgain:
            if scan() { startedAt = ProcessInfo.processInfo.systemUptime }
        case .stop: stop()
        // R7's pair is Large Files' and Smart Clean's: Browsers never offers it.
        case .reviewPermissions, .scanWithoutAccess, .allowAccess: break
        }
    }

    /// The Stop button's click: ignored when it is the second click of the double-click that started the scan.
    private func stopClicked() {
        let since = startedAt.map { ProcessInfo.processInfo.systemUptime - $0 }
        guard LookLargeFilesHubModel.takesStopClick(sinceStart: since, interval: NSEvent.doubleClickInterval) else { return }
        perform(.stop)
    }

    /// ⌘R starts the scan before one and scans again once one has finished (`LookBrowsersHubModel.commandR`); the toolbar has no
    /// button to carry it while the hub shows.
    @ViewBuilder private var shortcuts: some View {
        if let scan = model.commandR {
            LookShortcutButton(title: scan.title, key: KeyboardShortcut("r", modifiers: .command), enabled: model.enabled(scan)) { perform(scan) }
        }
    }
}

/// A hub's one filled button (`Start Scan`), drawn as Smart Clean's and Large Files' (`LookSmartCleanHub.Idle`): off with the reason
/// as its tooltip while a scan cannot start (SH5). `hovering` follows the pointer, for the hero's glow.
struct LookHubStartButton: View {
    let title: String
    let symbol: String
    /// Why it cannot act now; nil when it can.
    var held: String?
    @Binding var hovering: Bool
    let action: () -> Void

    var body: some View {
        LookButtonFace(filled: true, lively: true, enabled: held == nil, height: LookButtonFace<EmptyView>.forwardHeight, font: .heading) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: symbol).font(.icon(.small, .value))
                Text(title)
            }
            .lineLimit(1)
        }
        .modifier(LookActivation<Int>(enabled: held == nil, cornerRadius: Theme.Radius.controlFace, offIsButton: true, filledFace: true, action: action))
        .help(held ?? "")
        .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityHint(held ?? "")
        .onHover { hovering = $0 && held == nil }
    }
}
