import SwiftUI

// Look v2's summary strip for Large Files (section 5, Large Files details; LV-L5; BM7), Look v2 mock
// `.lgsum`: a full ring with the search mark, the total
// of groups 1 to 4 at hero size, `found in N files`, and a line under them for the picks. The line keeps its height when empty, so a
// pick never moves the list (FE-L1); the mock leaves it empty and carries the picks in the toolbar (LV-L4).
//
// Public API
//   LookSummaryStrip(total:files:picked:)   the strip; `total` is the figure Move to Trash could take, `files` the rows behind it

struct LookSummaryStrip: View {
    /// The groups' total, split so the unit sits smaller ("48.2", "GB", the mark `up to` before it).
    let total: CleanFigure
    /// How many files that total is.
    let files: Int
    /// The picks' line ("3 picked · 1.2 GB"); nil keeps its room empty.
    var picked: String?
    var symbol = "doc.text.magnifyingglass"

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.s4) {
            LookRingMark(share: 1, tone: Theme.Look.ink2, side: Self.ring, markShare: Self.markShare) {
                Image(systemName: symbol)
            }
            .foregroundStyle(Theme.Look.ink2)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                        if !total.lead.isEmpty { Text(total.lead).font(.scaled(.heading)).foregroundStyle(Theme.Look.ink3) }
                        Text(total.value).font(Theme.number(.hero)).foregroundStyle(Theme.Look.ink)
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                            Text(total.unit).font(.scaled(.heading))
                            if !total.trail.isEmpty { Text(total.trail).font(.scaled(.heading.plus)) }
                        }
                        .foregroundStyle(Theme.Look.ink3)
                    }
                    .lineLimit(1).fixedSize().layoutPriority(1)
                    Text(Self.found(files)).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
                }
                Text(picked ?? " ").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).lineLimit(1).numerals()
                    .opacity(picked == nil ? 0 : 1)
                    .accessibilityHidden(picked == nil)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.s5).padding(.vertical, Theme.Space.s1)
        .frame(minHeight: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Large files found")
        .accessibilityValue([total.spoken, Self.found(files), picked].compactMap { $0 }.joined(separator: ", "))
    }

    /// "found in 1 file", "found in 1,204 files".
    static func found(_ files: Int) -> String { "found in \(files.formatted()) \(files == 1 ? "file" : "files")" }

    /// The strip's ring (mock `.lgring` 56 px: the detail card's icon size) and its mark, 24 px in it.
    static let ring = Theme.LookSize.detailLogo
    static let markShare: CGFloat = 0.47
    /// The strip's least height (mock `min-height` 68 px).
    static let height: CGFloat = 68
}
