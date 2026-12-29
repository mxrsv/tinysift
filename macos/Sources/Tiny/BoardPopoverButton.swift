import SwiftUI

/// A popover button: the sheet's quiet 10% white capsule, or action blue with a white label. Neither is the default key: the person
/// picks one.
struct BoardPopoverButton: View {
    let title: String
    let filled: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title).font(.scaled(.body, .value))
                .foregroundStyle(filled && enabled ? Theme.Look.onFill : enabled ? Theme.Look.Board.value : Theme.Look.Board.caption).lineLimit(1)
                .fixedSize()
                .padding(.horizontal, Theme.Space.s3)
                .frame(height: BoardLayout.popoverButton)
                .background(fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.handPlain)
        .onHover { hovering = $0 }
    }

    private var fill: Color {
        // An off blue button takes the quiet face: blue reads as a press that runs (the reason popover's held retry).
        if filled && enabled { return Theme.Look.Board.action }
        if filled { return Theme.Look.Board.button }
        return hovering && enabled ? Theme.Look.Board.buttonHover : Theme.Look.Board.button
    }
}
