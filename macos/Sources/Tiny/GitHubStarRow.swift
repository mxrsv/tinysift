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
