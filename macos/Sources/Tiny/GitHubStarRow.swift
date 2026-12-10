import SwiftUI

/// About & Support's star row. Its note says what the click will do before it is clicked.
struct GitHubStarRow: View {
    @ObservedObject var model: GitHubStar

    var body: some View {
        SettingsRow(icon: .symbol(model.state == .starred ? "star.fill" : "star",
                                  tone: model.state == .starred ? Theme.Look.warning : Theme.Look.ink3),
                    title: "Star TinySift on GitHub", note: note) {
            if model.tool == nil {
                SettingsExternalButton(title: "Star") { model.star() }
            } else {
                SettingsButton(title: model.state == .starred ? "Starred" : "Star") { model.star() }
                    .disabled(model.state == .starring || model.state == .starred)
            }
        }
    }

    private var note: String {
        switch model.state {
        case .idle: model.tool == nil ? "Opens the repository in your browser." : "Stars with your GitHub account through gh."
        case .starring: "Starring…"
        case .starred: "Thank you."
        case .openedPage: "gh couldn’t star it. Star it on the page that opened."
        }
    }
}

/// The one-time invite under a finished clean's figure (Smart Clean's Done).
struct GitHubStarInvite: View {
    @ObservedObject var model: GitHubStar
    /// This Done's own Star click keeps its line on screen for the thanks; the next Done starts over and asks nothing.
    @State private var answeredHere = false

    var body: some View {
        if !model.asked || answeredHere {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: model.state == .starred ? "star.fill" : "star").font(.icon(.small))
                    .foregroundStyle(Theme.Look.warning).accessibilityHidden(true)
                Text(model.state == .starred ? "Starred. Thank you." : model.tool == nil ? "Star TinySift on GitHub" : "Star TinySift on GitHub through gh")
                    .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2)
                if model.state != .starred {
                    LookButton(title: model.state == .starring ? "Starring…" : "Star") { answeredHere = true; model.star() }
                        .disabled(model.state == .starring)
                    if model.state == .idle {
                        LookIconButton(symbol: "xmark", label: "Don’t ask again", height: LookToolbarLayout.control) { model.dismiss() }
                            .help("Don’t ask again")
                    }
                }
            }
            .fixedSize()
            .padding(.top, Theme.Space.s2)
            .accessibilityElement(children: .contain)
        }
    }
}
