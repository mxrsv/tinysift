import SwiftUI
import TinyEngine

/// A tab of the list: its name and count, the selected one underlined (D3).
struct ListTab: View {
    let title: String
    let count: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(.scaled(.body, weight: .semibold))
                Text(ResourceFormat.count(count)).font(.scaled(.caption)).numerals()
            }
            .foregroundStyle(selected ? Theme.text : Theme.textMuted)
            .padding(.bottom, 6)
            .overlay(alignment: .bottom) { if selected { Rectangle().fill(Theme.text).frame(height: 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.handPlain).accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel("\(title), \(count)")
    }
}
