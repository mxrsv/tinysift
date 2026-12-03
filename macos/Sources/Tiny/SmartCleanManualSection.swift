import SwiftUI

/// "TinySift can't remove these for you" (MN1): after the cards, one line per item with
/// its name and size in primary text, one sentence why in secondary, and one neutral action. Copy command turns into Scan again once
/// the command is on the pasteboard.
struct SmartCleanManualSection: View {
    let lines: [SmartCleanManualLine]
    let actions: SmartCleanActions
    /// Lines whose command was copied: their button now reads Scan again.
    @State private var copied: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(SmartCleanManual.title).font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.textMuted).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(lines) { line in
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    row(line)
                }
            }
        }
    }

    private func row(_ line: SmartCleanManualLine) -> some View {
        let scanAgain = copied.contains(line.id)
        return HStack(spacing: Theme.Space.s4) {
            (Text(line.lead).fontWeight(.semibold).foregroundColor(Theme.text) + Text(" " + line.sentence).foregroundColor(Theme.textSecondary))
                .font(.scaled(.body)).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(line.spoken)
            Button(scanAgain ? SmartCleanManual.scanAgainTitle : line.actionTitle) { act(line, scanAgain: scanAgain) }
                .buttonStyle(SmartCleanButtonStyle(kind: .soft)).focusEffectDisabled().fixedSize()
        }
        .padding(.vertical, 9)
    }

    private func act(_ line: SmartCleanManualLine, scanAgain: Bool) {
        if scanAgain {
            copied.remove(line.id)
            actions.scan()
            return
        }
        switch line.action {
        case .getXcode: actions.open(SmartCleanManual.xcodeStoreURL)
        case .copyCommand(let command):
            actions.copy(command)
            copied.insert(line.id)
        }
    }
}
