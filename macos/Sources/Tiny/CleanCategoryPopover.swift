import SwiftUI
import TinyEngine

/// A Clean category's detail on demand (D7): why it is listed, how it comes back, what is selected, what was left out
/// and its largest items. Read-only: ticking stays on the row checkbox and in the review sheet, where the selection
/// rules are enforced. Review Items… closes this popover before the sheet opens, so nothing stacks on it.
struct CleanCategoryPopover: View {
    let category: FfiCleanCategory
    let clean: CleanState
    let close: () -> Void
    @Environment(\.openURL) private var openURL
    private static let largestCount = 3

    var body: some View {
        PopoverCard(width: 320) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(category.label).font(.scaled(.lead, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Theme.Space.s2)
            }
            .accessibilityAddTraits(.isHeader)
            Text(reason).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            if let comesBack = category.comesBack {
                Label(CleanCopy.comesBack(comesBack), systemImage: "arrow.uturn.backward").font(.scaled(.caption))
                    .foregroundStyle(comesBack == .trashOnly || comesBack == .notRecoverable ? Theme.warning.text : Theme.textSecondary)
            }
            if open { PopoverFact("Selected", selectedSummary).padding(.top, Theme.Space.s1) }
            notes
            largestInside
            if open, clean.canInspect(category: category.id) {
                let count = category.candidates.count
                Button("Review \(count) \(count == 1 ? "Item" : "Items")…") {
                    close()
                    // On the next turn, once the popover is closing, so the sheet never opens over it.
                    Task { @MainActor in clean.openReview(category: category.id) }
                }
                .buttonStyle(PillButtonStyle(tone: .secondary)).padding(.top, Theme.Space.s1)
                .help("Inspect these items without selecting or moving them")
            }
        }
    }

    /// Can still be ticked: selectable, and not every item already cleaned by a run since the scan.
    private var open: Bool { CleanState.isSelectable(category) && clean.rowOutcome(for: category.id)?.isComplete != true }

    private var reason: String {
        category.inclusionReason.hasSuffix(".") ? String(category.inclusionReason.dropLast()) : category.inclusionReason
    }

    private var selectedSummary: String {
        let picked = category.candidates.filter { clean.selection.contains($0.id) }
        let bytes = CleanState.bytes(picked)
        return "\(picked.count) of \(category.candidates.count)"
            + (picked.isEmpty ? "" : " · \(CleanCopy.amount(bytes, uncertainty: CleanSizeUncertainty(picked)))")
    }

    /// The full wording of what the row keeps short, plus what only matters once asked about.
    @ViewBuilder private var notes: some View {
        if category.section == .buildOutput, open {
            note(CleanCopy.buildOutputSelection(idleDays: clean.idleDays(for: category.id)), symbol: "hand.raised", color: Theme.textSecondary)
        } else if category.risk != .safe, open {
            note(CleanCopy.reviewCategoryNote(rebuilt: CleanState.group(of: category) == .rebuilt, ticked: clean.checkState(of: category) != .off),
                 symbol: "hand.raised", color: Theme.textSecondary)
        }
        if category.needsAdmin { note(CleanCopy.adminNote, symbol: "lock.fill", color: Theme.textSecondary) }
        if case let .reportOnly(why) = category.desktopAction {
            note(CleanModelNames.reportOnly(categoryID: category.id) ?? CleanCopy.reportOnly(why), symbol: "eye", color: Theme.textSecondary)
            if why == .xcodeNotInstalled {
                Button(CleanCopy.openStorageSettings) { openURL(CleanCopy.storageSettingsURL) }
                    .buttonStyle(PillButtonStyle(tone: .secondary))
            }
        }
        if let refused = CleanCopy.refused(category) { note(refused, symbol: "eye.slash", color: Theme.textSecondary) }
        if let status = CleanCopy.status(of: category) { note(status, symbol: "exclamationmark.triangle", color: Theme.warning.text) }
        let sensitive = category.candidates.filter(CleanState.isSensitive).count
        if sensitive > 0 { note(CleanCopy.privateNote(sensitive), symbol: "exclamationmark.shield", color: Theme.warning.text) }
        if CleanCopy.uncertainty(category).unreadable && CleanCopy.uncertainty(category).upperBound {
            note(CleanCopy.combinedSizeExplanation, symbol: "questionmark.folder", color: Theme.textSecondary)
        } else if CleanCopy.isLowerBound(category) {
            note("Some entries could not be read, so the size is a lower bound.", symbol: "questionmark.folder", color: Theme.textSecondary)
        }
    }

    private func note(_ text: String, symbol: String, color: Color) -> some View {
        Label(text, systemImage: symbol).font(.scaled(.caption)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var largestInside: some View {
        let largest = category.candidates.sorted { $0.sizeBytes > $1.sizeBytes }.prefix(Self.largestCount)
        if let top = largest.first?.sizeBytes, top > 0 {
            PopoverSection("Largest inside")
            ForEach(Array(largest), id: \.id) { item in
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    HStack {
                        Text(CleanCopy.runtimeName(item) ?? Self.shortPath(item.path)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: Theme.Space.s2)
                        Text(CleanCopy.reviewSize(ReviewSize(item))).monospacedDigit().foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }.font(.scaled(.caption))
                    MeterBar(fraction: Double(item.sizeBytes) / Double(top), height: 3)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(CleanCopy.runtimeName(item) ?? Self.shortPath(item.path)), \(CleanCopy.spokenReviewSize(ReviewSize(item)))")
            }
        }
    }

    /// The last two path components, enough to tell items apart; the review sheet shows full paths.
    static func shortPath(_ path: String) -> String {
        path.split(separator: "/").suffix(2).joined(separator: "/")
    }
}
