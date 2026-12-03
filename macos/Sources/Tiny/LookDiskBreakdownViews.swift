import SwiftUI
import TinyEngine

// Why the disk is full, drawn (WF9 to WF13):
// the list card of the groups under Storage Explorer's summary, and the detail card of the picked row. The logic is `LookDiskBreakdown.swift`;
// nothing here measures on its own, moves or deletes.

/// The breakdown's list card (WF10): the disk's name with the time and Measure Again (or the count and Stop while measuring), the strip of
/// `Used`, `Measured` and `Not measured`, then one row per group and `Not measured` last.
struct LookDiskList: View {
    let state: DiskBreakdownState
    let diskName: String
    /// The disk's own used reading, for the strip before a result.
    let used: UInt64?
    let rows: [LookDiskRow]
    let picked: String?
    /// The detail card shows `Measure Again` itself (access granted after a result without it): the header does not repeat it (WF12).
    let measureInDetail: Bool
    let pick: (String) -> Void
    @FocusState private var focusedRow: String?

    var body: some View {
        let measuring = state.isMeasuring
        VStack(spacing: 0) {
            header(measuring: measuring)
            LookDiskStrip(strip: LookDiskRows.strip(state.result?.report, measuring: measuring, used: used,
                                                    measuredWithAccess: state.result?.measuredWithAccess ?? false))
            // The bar's room is kept when nothing is measuring, so the rows never move (mock-review finding 6).
            LookBar(share: state.fraction ?? 0).opacity(measuring ? 1 : 0).padding(.vertical, Theme.Space.s2).accessibilityHidden(!measuring)
            HStack(spacing: Theme.Space.s3) {
                Text("Group").frame(maxWidth: .infinity, alignment: .leading)
                Text("Share of used").frame(width: Theme.LookSize.tableBarWidth, alignment: .leading)
                Text("Size").frame(width: Theme.LookSize.storageSize, alignment: .trailing)
            }
            .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            .padding(.leading, Theme.Space.s2 + LookLegend.dot + Theme.Space.s3 + Theme.LookSize.logo + Theme.Space.s2).padding(.trailing, Theme.Space.s2)
            .frame(height: Theme.LookSize.smallControl, alignment: .bottom)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    LookDiskRowView(row: row, picked: row.id == picked, striped: index.isMultiple(of: 2), focus: $focusedRow) { pick(row.id) }
                }
            }
            .padding(.top, Theme.Space.s1)
            .onMoveCommand { direction in
                guard direction == .up || direction == .down,
                      let next = LookKeyboard.row(from: picked, in: rows.map(\.id), down: direction == .down) else { return }
                pick(next)
                focusedRow = next
            }
        }
        .padding(.horizontal, Theme.Space.s2).padding(.bottom, Theme.Space.s2)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityLabel("Why \(diskName) is full")
    }

    private func header(measuring: Bool) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: "internaldrive").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
            Text(diskName).font(.scaled(.label, .value)).lineLimit(1)
            Spacer(minLength: Theme.Space.s2)
            if measuring {
                if let progress = state.progress {
                    Text(LookDiskRows.walked(progress)).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).numerals().lineLimit(1)
                }
                LookButton(title: "Stop", leading: "stop.fill", height: Theme.LookSize.smallControl) { state.cancel() }
                    .keyboardShortcut(.cancelAction)
            } else if let result = state.result {
                Text("Measured \(LookDiskRows.age(of: result.at, at: Date()))").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                if !measureInDetail {
                    LookButton(title: "Measure Again", leading: "arrow.clockwise", height: Theme.LookSize.smallControl) { state.measure() }
                        .disabled(state.blocked).help(state.heldReason ?? "")
                }
            }
        }
        .frame(height: Theme.LookSize.smallControl + Theme.Space.s2)
        .padding(.horizontal, Theme.Space.s2)
    }
}

/// `Used`, `Measured`, `Not measured` (WF10): the reconciliation the user compares with System Settings. While measuring the strip keeps
/// its place; the figures it cannot know yet wait.
struct LookDiskStrip: View {
    let strip: LookDiskRows.Strip

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            cell("Used", strip.used, mark: AnyView(LookSwatch(color: Theme.Look.idle)))
            cell("Measured", strip.measured, mark: AnyView(LookSwatch(color: LookFolderHues.color(rank: 0) ?? Theme.Look.idle)), atLeast: strip.atLeast)
            cell("Not measured", strip.notMeasured, mark: strip.warning
                 ? AnyView(Image(systemName: "exclamationmark.circle").font(.icon(.micro)).foregroundStyle(Theme.Look.warning))
                 : AnyView(LookSwatch(color: Theme.Look.hatch, hatched: true)))
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
        .padding(.top, Theme.Space.s1)
    }

    private func cell(_ label: String, _ bytes: UInt64?, mark: AnyView, atLeast: Bool = false) -> some View {
        let parts = bytes.map { StorageText.split(ResourceFormat.fileBytes($0)) }
        return VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(spacing: Theme.Space.s1) {
                mark
                Text(label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                if let parts {
                    if atLeast { Text("at least").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
                    Text(parts.number).font(.scaled(.figure, .value)).numerals()
                    Text(parts.unit).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                } else {
                    ProgressView().progressViewStyle(.circular).controlSize(.small).accessibilityLabel("Measuring")
                }
            }
            .frame(height: Theme.LookSize.control, alignment: .leading)
        }
        .padding(.horizontal, Theme.Space.s3).padding(.vertical, Theme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Look.stripe)
        .accessibilityElement(children: .combine)
    }
}

/// One group, or `Not measured` (WF10): its hue, symbol, name, the share of the used space and the size. A click picks it.
struct LookDiskRowView: View {
    let row: LookDiskRow
    let picked: Bool
    let striped: Bool
    let focus: FocusState<String?>.Binding
    let pick: () -> Void
    @State private var hovering = false

    var body: some View {
        let hue = row.kind == .gap ? Theme.Look.hatch : (LookFolderHues.color(rank: row.rank) ?? Theme.Look.idle)
        HStack(spacing: Theme.Space.s3) {
            LookSwatch(color: row.pending ? Theme.Look.track : hue, form: .dot, hatched: row.kind == .gap)
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: symbol).font(.icon(.medium)).foregroundStyle(row.warning ? Theme.Look.warning : complete ? Theme.Look.ok : Theme.Look.ink2)
                    .frame(width: Theme.LookSize.logo, height: Theme.LookSize.logo).accessibilityHidden(true)
                Text(row.name).font(.scaled(.base)).lineLimit(1).foregroundStyle(row.pending ? Theme.Look.ink3 : Theme.Look.ink)
                if row.warning { Text("Needs Full Disk Access").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LookBar(share: row.pending ? 0 : row.share, color: row.kind == .gap ? Theme.Look.hatch : hue)
                .frame(width: Theme.LookSize.tableBarWidth).opacity(row.pending ? 0 : 1)
            Group {
                if let bytes = row.bytes {
                    Text(ResourceFormat.fileBytes(bytes)).font(.scaled(.base, .value)).numerals().lineLimit(1).fixedSize()
                } else {
                    ProgressView().progressViewStyle(.circular).controlSize(.mini).accessibilityLabel("Measuring")
                }
            }
            .frame(width: Theme.LookSize.storageSize, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.LookSize.folderRow)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.listRow)
            if picked {
                shape.fill(LinearGradient(colors: [Theme.Look.pickRowLeading, Theme.Look.pickRowTrailing], startPoint: .leading, endPoint: .trailing))
                    .overlay(alignment: .leading) { LookPickBar() }
            } else if hovering {
                shape.fill(Theme.Look.hover)
            } else if striped {
                shape.fill(Theme.Look.stripe)
            }
        }
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Radius.listRow, focus: focus, id: row.id, action: pick)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([row.name, row.bytes.map(ResourceFormat.fileBytes) ?? "measuring", row.warning ? "needs Full Disk Access" : nil]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    }

    /// Nothing left unmeasured: the ok state, as the detail card's tile.
    private var complete: Bool { row.kind == .gap && row.bytes == 0 }

    private var symbol: String {
        switch row.kind {
        case .group(let group): LookDiskGroups.symbol(group)
        case .gap: row.warning ? "exclamationmark.circle" : complete ? "checkmark.circle" : "lock"
        }
    }
}

/// The picked row's card (WF11, WF12): a group's items with their logos, or what `Not measured` holds and the one action that shrinks it.
struct LookDiskDetailCard: View {
    enum Content {
        case group(FfiDiskGroupReport)
        case gap(LookDiskGap)
        /// Nothing to show yet: `Nothing measured yet`, or measuring.
        case waiting(String)
    }

    let content: Content
    /// Opens a folder item in Storage Explorer; nil while measuring (one Storage scan slot).
    let openFolder: ((String) -> Void)?
    /// Why Measure Again waits (a folder scan, a write elsewhere); nil when it can run.
    var measureHeld: String?
    let grantAccess: () -> Void
    let measureAgain: () -> Void

    var body: some View {
        switch content {
        case .waiting(let text):
            VStack(spacing: Theme.Space.s2) {
                Image(systemName: "internaldrive").font(.icon(.large)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
                Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            }
            .frame(maxWidth: .infinity, minHeight: LookDiskDetailCard.waitingHeight)
            .lookCard()
        case .group(let group):
            LookDiskGroupDetail(group: group, items: LookDiskItems.items(of: group), openFolder: openFolder)
        case .gap(let gap):
            LookDiskGapDetail(gap: gap, measureHeld: measureHeld, grantAccess: grantAccess, measureAgain: measureAgain)
        }
    }

    static let waitingHeight: CGFloat = 200
}

private struct LookDiskGroupDetail: View {
    let group: FfiDiskGroupReport
    let items: [LookDiskItem]
    let openFolder: ((String) -> Void)?

    var body: some View {
        let whole = Double(max(group.bytes, 1))
        LookDetailCard(compact: true) {
            LookDetailHeader(name: LookDiskGroups.name(group.group)) {
                LookDiskTile(symbol: LookDiskGroups.symbol(group.group), tint: Theme.Look.ink2)
            } below: {
                LookDiskFigure(bytes: group.bytes)
            }
            LookStackedBar(segments: items.map { item in
                LookStackedBar.Segment(name: item.name, value: ResourceFormat.fileBytes(item.bytes), share: Double(item.bytes) / whole,
                                       color: LookFolderHues.color(slot: item.slot))
            }, gap: LookSteppedBar.gap, minimum: LookSteppedBar.minimum)
            .frame(height: Theme.LookSize.storageBar)
            .padding(.top, Theme.Space.s2)
            VStack(spacing: 0) {
                ForEach(items) { item in LookDiskItemRow(item: item, openFolder: openFolder) }
            }
            LookDetailText(text: LookDiskGroups.blurb(group.group))
        } actions: {
            EmptyView()
        }
    }
}

private struct LookDiskItemRow: View {
    let item: LookDiskItem
    let openFolder: ((String) -> Void)?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            LookSwatch(color: item.picture == .smaller ? Theme.Look.idle : LookFolderHues.color(slot: item.slot), form: .dot)
            picture.frame(width: Theme.LookSize.logo, height: Theme.LookSize.logo)
            Text(item.name).font(.scaled(.base)).foregroundStyle(item.picture == .smaller ? Theme.Look.ink3 : Theme.Look.ink)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: Theme.Space.s2)
            Text(ResourceFormat.fileBytes(item.bytes)).font(.scaled(.base)).numerals()
                .foregroundStyle(item.picture == .smaller ? Theme.Look.ink3 : Theme.Look.ink)
            trailing.frame(width: Theme.LookSize.chevron + Theme.Space.s2)
        }
        .frame(height: Theme.LookSize.legendRow)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .help(item.path.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? item.name)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var picture: some View {
        switch item.picture {
        case .app(let path): ItemIcon(source: .app(URL(fileURLWithPath: path)), size: CGSize(width: Theme.LookSize.logo, height: Theme.LookSize.logo))
        case .unknownApp: Image(systemName: ItemIcon.missingAppSymbol).font(.icon(.medium)).foregroundStyle(Theme.Look.ink2)
        case .folder: Image(systemName: "folder").font(.icon(.medium)).foregroundStyle(Theme.Look.ink2)
        case .file: LookItemIcon(name: item.name, directory: false, size: Theme.LookSize.logo)
        case .volume: Image(systemName: "internaldrive").font(.icon(.medium)).foregroundStyle(Theme.Look.ink2)
        case .smaller: Color.clear
        }
    }

    /// A folder opens in Storage Explorer (its `›`, always shown); an app or file reveals in Finder on hover; a volume and the smaller
    /// items have nothing to open (WF11).
    @ViewBuilder private var trailing: some View {
        if item.opensFolder, let path = item.path {
            Image(systemName: "chevron.right").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.Look.ink3)
                .opacity(openFolder == nil ? LookRing.dim : 1)
                .frame(maxHeight: .infinity).contentShape(Rectangle())
                .onTapGesture { openFolder?(path) }.handCursor()
                .help(openFolder == nil ? "Wait for the scan or the measurement to finish" : "Open \(item.name) in Storage Explorer")
                .accessibilityAddTraits(.isButton).accessibilityLabel("Open \(item.name)")
        } else if let path = item.path {
            Image(systemName: "magnifyingglass").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.Look.ink3)
                .opacity(hovering ? 1 : 0)
                .frame(maxHeight: .infinity).contentShape(Rectangle())
                .onTapGesture { Finder.existing(path).map(Finder.reveal) }.handCursor()
                .help("Reveal in Finder").accessibilityAddTraits(.isButton).accessibilityLabel("Reveal \(item.name) in Finder")
        } else {
            Color.clear
        }
    }
}

private struct LookDiskGapDetail: View {
    let gap: LookDiskGap
    let measureHeld: String?
    let grantAccess: () -> Void
    let measureAgain: () -> Void

    var body: some View {
        LookDetailCard(compact: true) {
            LookDetailHeader(name: "Not measured") {
                LookDiskTile(symbol: gap.warning ? "exclamationmark.circle" : gap.bytes > 0 ? "lock" : "checkmark.circle",
                             tint: gap.warning ? Theme.Look.warning : gap.bytes > 0 ? Theme.Look.ink2 : Theme.Look.ok)
            } below: {
                LookDiskFigure(bytes: gap.bytes)
            }
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                ForEach(gap.causes) { cause in
                    VStack(alignment: .leading, spacing: Theme.Space.s1) {
                        HStack(spacing: Theme.Space.s2) {
                            Image(systemName: cause.symbol).font(.icon(.small))
                                .foregroundStyle(cause.warning ? Theme.Look.warning : Theme.Look.ink3).accessibilityHidden(true)
                            Text(cause.title).font(.scaled(.base, .value))
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(cause.paths, id: \.self) { path in
                                HStack(spacing: Theme.Space.s1) {
                                    Image(systemName: "lock").font(.icon(.micro)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
                                    Text(path).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.middle)
                                }
                            }
                            if cause.more > 0 {
                                Text("and \(cause.more.formatted()) more \(cause.more == 1 ? "folder" : "folders")")
                                    .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                            }
                        }
                        .padding(.leading, Theme.Space.s5)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, Theme.Space.s3)
            LookDetailText(text: gap.line)
        } actions: {
            switch gap.action {
            case .grantAccess?:
                LookButton(title: "Grant Full Disk Access", kind: .filled, leading: "lock.shield", height: Theme.LookSize.detailAction, fills: true,
                           font: .body, action: grantAccess)
            case .measureAgain?:
                LookButton(title: "Measure Again", kind: .filled, leading: "arrow.clockwise", height: Theme.LookSize.detailAction, fills: true,
                           font: .body, action: measureAgain)
                    .disabled(measureHeld != nil).help(measureHeld ?? "")
            case nil:
                EmptyView()
            }
        }
    }
}

/// The detail card's 36 pt tile: the group's symbol, not boxed (FE-K4).
private struct LookDiskTile: View {
    let symbol: String
    let tint: Color

    var body: some View {
        Image(systemName: symbol).resizable().scaledToFit().frame(width: Theme.LookSize.detailGlyph, height: Theme.LookSize.detailGlyph)
            .foregroundStyle(tint).frame(width: Theme.LookSize.detailTile, height: Theme.LookSize.detailTile).accessibilityHidden(true)
    }
}

/// The detail card's figure: the size larger than its unit (FE-T3).
private struct LookDiskFigure: View {
    let bytes: UInt64

    var body: some View {
        let parts = StorageText.split(ResourceFormat.fileBytes(bytes))
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
            Text(parts.number).font(.scaled(.title, .value)).numerals()
            Text(parts.unit).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
        }
    }
}
