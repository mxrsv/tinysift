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
        case .idle: model.tool == nil ? "Opens the repository in your browser." : "Stars it with the GitHub account signed in on this Mac."
        case .starring: "Starring…"
        case .starred: "Thank you."
        case .openedPage: "Couldn’t star it from here. Star it on the page that opened."
        }
    }
}

extension GitHubStar {
    /// The invite's words: what the person does, never the tool it runs (owner, 2026-12-17: no `through gh`).
    static let invite = "Star TinySift on GitHub"

    /// The Star button's tooltip: where the star goes, with the technical route for who wants it.
    static func starHelp(tool: Bool) -> String {
        tool ? "Stars it with your GitHub account, through the GitHub command-line tool (gh)" : "Opens the repository in your browser"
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
                Text(model.state == .starred ? "Starred. Thank you." : GitHubStar.invite)
                    .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2)
                if model.state != .starred {
                    LookButton(title: model.state == .starring ? "Starring…" : "Star") { answeredHere = true; model.star() }
                        .disabled(model.state == .starring)
                        .help(GitHubStar.starHelp(tool: model.tool != nil))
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
