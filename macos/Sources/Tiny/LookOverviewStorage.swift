import SwiftUI

// Overview's Storage block (LV-O2, LV-C2, LV-C4, LV-C7;
// owner item 9). Mock, `nOverview` `.ovr` first card: the
// disk's name with its state icon and total, the used figure in the state's colour, the stepped bar of Apps, System, Files and Free in
// Storage's ramp, and its legend. The Disk reading is folded in here: the disk's figure appears once on the page. Until Apps and System
// are read the bar is used and free only (`LookStorage.parts`), never a guessed split.
//
// Public API
//   LookOverviewStorage(storage:severity:)   the card; `storage` is nil while the disk's capacity is unread

struct LookOverviewStorage: View {
    let storage: LookStorage?
    /// The disk's state (`LookOverviewModel.disk`): it colours the figure and shows beside the name, never on the bar (LV-C7).
    let severity: Severity
    /// The disk's capacity has not been read yet (`AppState.awaitsDiskReading`), as opposed to: it could not be read.
    var collecting = false
    @State private var lit: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: "internaldrive").font(.icon(.medium)).foregroundStyle(Theme.Look.ink2).accessibilityHidden(true)
                Text("Storage").font(.scaled(.groupTitle, .title)).lineLimit(1)
                LookStateIcon(severity: severity)
                Spacer(minLength: 0)
                Text(storage?.total ?? "").font(.scaled(.label)).foregroundStyle(Theme.Look.ink2).numerals().lineLimit(1)
            }
            .frame(height: LookCardMetrics.titleLine)
            if let storage {
                let segments = Self.segments(storage)
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text(storage.used).font(Theme.number(.subfigure)).foregroundStyle(severity.lookInk).lineLimit(1).fixedSize()
                    Text("used · \(storage.percent)").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                }
                .padding(.top, Theme.Space.s1)
                LookStackedBar(segments: segments, swatch: .dot, lit: $lit, gap: LookSteppedBar.gap, minimum: LookSteppedBar.minimum)
                    .frame(height: Theme.LookSize.storageBar)
                    .padding(.top, Theme.Space.s2)
                LookLegend(items: segments.map { LookLegend.Item(name: $0.name, value: $0.value, color: $0.legend ?? $0.color) }, columns: true, lit: $lit)
                    .padding(.top, Theme.Space.s2)
            } else {
                Text(collecting ? LookRegionStatus.collecting : "Unavailable").font(.scaled(.base)).foregroundStyle(Theme.Look.ink3).padding(.top, Theme.Space.s2)
            }
        }
        .padding(.vertical, Theme.Space.s2).padding(.horizontal, Theme.Space.s3)
        .lookCard()
        .accessibilityElement(children: .combine)
    }

    /// The disk's parts, as the bar and its legend draw them: Apps, System, Files and Free, or used and free only until Apps and System
    /// have been read.
    static func segments(_ storage: LookStorage) -> [LookStackedBar.Segment] {
        guard let parts = storage.parts else {
            return [.init(name: "Used", value: storage.used, share: storage.usedShare, color: storagePart(0)),
                    .init(name: "Free", value: storage.free, share: 1 - storage.usedShare, color: Theme.Look.idle,
                          legend: Theme.Look.idle)]
        }
        return parts.map { part in
            let share = Double(part.drawn) / Double(storage.totalBytes)
            switch part.kind {
            case .apps: return .init(name: part.name, value: part.text, share: share, color: storagePart(0))
            case .system: return .init(name: part.name, value: part.text, share: share, color: storagePart(1))
            case .files: return .init(name: part.name, value: part.text, share: share, color: storagePart(2))
            case .free: return .init(name: part.name, value: part.text, share: share, color: Theme.Look.idle,
                                     legend: Theme.Look.idle)
            }
        }
    }

    /// The disk's parts are steps of Storage's ramp (LV-C2, mock `PART('stor')`).
    private static func storagePart(_ slot: Int) -> Color { Theme.Look.part(slot, of: .storage) }
}
