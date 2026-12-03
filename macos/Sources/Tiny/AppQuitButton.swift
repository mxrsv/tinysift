import SwiftUI

/// UR-X1: the Quit control for another app, in the face of the place it sits in (mock `button('Quit …', 'xmark.circle')` on a detail
/// card, `.nc` `Quit` beside a sentence that names the app). The label is `AppQuitLabel`'s, the click is `AppQuitControl`'s; this view
/// only draws and starts it. `group` is nil while the app is not in the last process list: the control stays and cannot act.
struct AppQuitButton: View {
    /// `card`: a detail card's action, the whole width it is offered, `xmark.circle` before the label. `pill`: a quiet button at the
    /// control height, for a line of text (`namesApp`, when the sentence names the app).
    enum Face { case card, pill }

    let name: String
    let group: AppGroup?
    let actions: ActionState
    var face = Face.card
    var namesApp = false
    /// Told how the quit ended, for a caller that does something after it.
    var onResult: (AppQuitResult) -> Void = { _ in }

    var body: some View {
        let title = AppQuitLabel.title(for: name, namesApp: namesApp)
        let spoken = AppQuitLabel.spoken(for: name)
        switch face {
        case .card:
            LookButton(title: title, leading: "xmark.circle", height: Theme.LookSize.cardButton, fills: true, font: .body, action: quit)
                .disabled(group == nil)
        case .pill:
            // The face may say `Quit` alone; the tooltip and VoiceOver always name the app.
            LookButton(title: title, action: quit)
                .disabled(group == nil).help(spoken).accessibilityLabel(spoken)
        }
    }

    private func quit() {
        guard let group else { return }
        Task { onResult(await AppQuitControl.quit(group, actions: actions)) }
    }
}
