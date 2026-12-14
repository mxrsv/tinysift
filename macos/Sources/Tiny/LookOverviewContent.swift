import SwiftUI

// The Overview page's frame and toolbar. The card dashboard (`LookOverviewDashboard`) draws what sits inside the frame;
// `LookOverviewPage` owns the detail panel.
//
// Public API
//   LookOverviewScrollPage   the toolbar over one padded, capped vertical scroll
//   LookOverviewToolbar      the attention status, the range control and `⋯`
//   LookOverviewRange        `Since HH:MM` and the range control

/// The width the side columns of the card pages share.
enum LookOverviewGridLayout {
    static let sideWidth: CGFloat = 288
}

/// The Overview page's frame, used by the card dashboard: the toolbar over one vertical
/// scroll, the content padded and capped. `maxWidth` is the widest the padded content grows; it is centred in a wider window.
struct LookOverviewScrollPage<Content: View>: View {
    let state: AppState
    var showsRange = true
    var maxWidth = LookFrame.contentCap + 2 * LookFrame.side
    let openMonitorSettings: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LookOverviewToolbar(state: state, showsRange: showsRange, openMonitorSettings: openMonitorSettings)
                .padding(.horizontal, LookFrame.side).frame(maxWidth: maxWidth).frame(maxWidth: .infinity)
            ScrollView(.vertical) {
                content
                    .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
                    .frame(maxWidth: maxWidth).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.automatic).scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

struct LookOverviewToolbar: View {
    let state: AppState
    /// The 15m/1h/6h/24h control: the card dashboard leaves it out (its sparklines show the last 15 minutes).
    var showsRange = true
    let openMonitorSettings: () -> Void

    var body: some View {
        let now = state.sampledAt.map { _ in Date() } ?? Date()
        let phase: OverviewPhase = state.systemUsage != nil ? .ready : state.sampledAt == nil && state.listError == nil ? .connecting : .unavailable
        let attention = LookAttention(OverviewBoardModel.attention(state.overviewAttentionInputs(now: now), locked: false))
        let action: (() -> Void)? = attention.first.map { first in { state.performOverview(first.action) } }
        let menu = [LookMenuItem(title: "Open in Activity Monitor") { LookActivityMonitor.open() },
                    LookMenuItem(title: "Monitor Settings…", action: openMonitorSettings)]
        let status = LookOverviewStatus.make(attention: attention, phase: phase)
        LookPageToolbar(title: AppState.Screen.overview.title, menu: menu) {
            LookOverviewStatusPill(attention: attention, status: status, action: action)
        } controls: {
            if showsRange { LookOverviewLiveRange(state: state) }
        }
    }
}

/// The toolbar's status: a warning or critical line is a pill (the line triangle and the words on the state's wash, the popover's
/// warning pill) that opens what it names; anything else is the plain mark and sentence.
private struct LookOverviewStatusPill: View {
    let attention: LookAttention
    let status: LookPageStatus
    let action: (() -> Void)?

    var body: some View {
        if attention.first != nil {
            PopoverWarningPill(text: status.text, severity: attention.severity)
                .modifier(LookActivation<Int>(enabled: action != nil, cornerRadius: Theme.Radius.control, action: action ?? {}))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([status.mark.spoken, status.text].compactMap { $0 }.joined(separator: ", "))
                .accessibilityAddTraits(.isButton)
        } else {
            LookStatusLine(status: status, action: action)
        }
    }
}

private struct LookOverviewLiveRange: View {
    let state: AppState

    var body: some View {
        let history = state.machine?.lookHistory() ?? LookHistory(MachineRecord(), day: LookDayRecord())
        LookOverviewRange(state: state, history: history)
    }
}

/// `Since HH:MM` in quiet text left of the range control, only while the history is shorter than the picked range (owner item 3).
struct LookOverviewRange: View {
    let state: AppState
    let history: LookHistory

    var body: some View {
        if let since = history.since(for: state.lookRange, measures: LookOverviewModel.lanes) {
            Text("Since \(since.formatted(date: .omitted, time: .shortened))").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
        }
        LookRangeControl(range: Binding(get: { state.lookRange }, set: { state.lookRange = $0 }), covered: history.covered,
                         height: LookToolbarLayout.control)
    }
}
