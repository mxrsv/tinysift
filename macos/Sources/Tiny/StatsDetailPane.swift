import SwiftUI

/// The pane beside Table B's list, always visible: a big number, what it is a share of, its facts, and Quit and Force
/// Quit. The buttons only ask: a page passes `ActionState.request`, which shows `ConfirmDialog` before anything runs.
struct StatsDetailPane: View {
    let detail: StatsDetail
    /// `nil` disables the button; `unavailable` says why, from `ActionCopy.eligibility`.
    var requestQuit: (() -> Void)?
    var requestForceQuit: (() -> Void)?
    var unavailable: String?
    private static let factLabelWidth: CGFloat = 72

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                StatsRowIconView(icon: detail.icon, size: 24)
                Text(detail.title).font(.scaled(.lead, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            }
            UnitNumber(number: detail.number ?? "—", unit: detail.number == nil ? "" : detail.unit, mark: detail.number == nil ? .exact : detail.mark, size: .total).padding(.top, Theme.Space.s3)
            if !detail.unitLine.isEmpty {
                Text(detail.unitLine).font(.scaled(.caption)).foregroundStyle(Theme.textMuted).padding(.top, 2)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.s2) {
                    ForEach(detail.facts) { fact in
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                            Text(fact.label).font(.scaled(.caption)).foregroundStyle(Theme.textMuted).frame(width: Self.factLabelWidth, alignment: .leading)
                            Text(fact.value).font(fact.isPath ? .scaled(.caption, design: .monospaced) : .scaled(.body)).monospacedDigit()
                                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 14)
            Spacer(minLength: Theme.Space.s3)
            HStack(spacing: Theme.Space.s2) {
                StatsPaneButton(title: "Quit…", target: detail.title, color: Theme.text, action: requestQuit)
                StatsPaneButton(title: "Force Quit…", target: detail.title, color: Theme.critical.text, action: requestForceQuit)
            }
            .help(unavailable ?? "")
        }
        .foregroundStyle(Theme.text)
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .statsSurface()
    }
}

private struct StatsPaneButton: View {
    let title: String
    /// What VoiceOver says the button acts on; the pane's heading is out of reach once the button has focus.
    let target: String
    let color: Color
    let action: (() -> Void)?
    @State private var hovering = false
    private static let radius = Theme.Radius.control

    var body: some View {
        lookFace
    }

    /// The new look's quiet face, in the pane's own colour while it can act.
    private var lookFace: some View {
        LookButtonFace(ink: color, lively: true, enabled: action != nil, fills: true) { Text(title).lineLimit(1) }
            .modifier(LookActivation<Int>(enabled: action != nil, action: { action?() }))
            .accessibilityElement(children: .ignore).accessibilityLabel("\(title) \(target)")
    }
}
