import SwiftUI

/// A warning pill: the line triangle and the words in the warning colour on its wash. `compact` is Overview's Storage tile's, 20 high.
struct PopoverWarningPill: View {
    let text: String
    var severity = Severity.warning
    var compact = false

    var body: some View {
        HStack(spacing: Theme.Space.s1 + Theme.Space.s1 / 2) {
            Image(systemName: "exclamationmark.triangle").font(.icon(.small)).foregroundStyle(severity.lookInk)
            Text(text).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.chipInk).lineLimit(1).truncationMode(.tail)
        }
        .padding(.horizontal, compact ? Theme.Space.s2 : Theme.Space.s2 + Theme.Space.s1 / 2)
        .frame(height: compact ? PopoverLayout.labelLine : Theme.Space.s6)
        .background(severity == .critical ? Theme.critical.fill : Theme.Look.warningWash, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
