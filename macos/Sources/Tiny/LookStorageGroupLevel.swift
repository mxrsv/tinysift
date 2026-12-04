import SwiftUI
import TinyEngine

// A measured group's largest items and the reasons behind unmeasured space.

struct LookStorageGroupLevel: View {
    let state: AppState
    let group: FfiDiskGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StorageLevelToolbar(state: state) { EmptyView() }
            Group {
                if let found = state.breakdown.result?.report.groups.first(where: { $0.group == group }) {
                    card(found)
                } else {
                    LookMessageCard(symbol: "internaldrive", tint: Theme.Look.ink3, title: "Nothing measured yet",
                                    text: "Measure the disk on Storage to see what \(LookDiskGroups.name(group)) holds.", actions: []) { EmptyView() }
                }
            }
            .padding(.top, LookFrame.gap)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
    }

    private func card(_ found: FfiDiskGroupReport) -> some View {
        let items = LookDiskItems.items(of: found)
        let whole = Double(max(found.bytes, 1))
        return VStack(spacing: 0) {
            HStack(spacing: Theme.Space.s2) {
                LookStorageGroupIcon(kind: .group(group))
                Text(LookDiskGroups.name(group)).font(.scaled(.label, .value)).lineLimit(1)
                Spacer(minLength: Theme.Space.s2)
                Text(ResourceFormat.fileBytes(found.bytes)).font(.scaled(.label)).foregroundStyle(Theme.Look.ink3).numerals()
            }
            .frame(height: Theme.LookSize.smallControl + Theme.Space.s2)
            .padding(.horizontal, Theme.Space.s2)
            LookStorageColumns()
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            LookStorageItemRow(state: state, item: item, share: Double(item.bytes) / whole, striped: index.isMultiple(of: 2))
                                .id(item.path ?? item.id)
                        }
                    }
                    .padding(.vertical, Theme.Space.s1)
                }
                .scrollIndicators(.automatic)
                .onChange(of: state.storageLevels.lit) { _, lit in
                    if let lit, items.contains(where: { $0.path == lit.row }) { proxy.scrollTo(lit.row) }
                }
            }
            Text(LookDiskGroups.blurb(group)).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s2)
        }
        .padding(.horizontal, Theme.Space.s2).padding(.bottom, Theme.Space.s1)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityLabel(LookDiskGroups.name(group))
    }
}

/// Name and Size headings. Folder lists can sort by either column.
struct LookStorageColumns: View {
    var order: Binding<LookStorageOrder>? = nil

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            heading("Name", key: .name).frame(maxWidth: .infinity, alignment: .leading)
            heading("Size", key: .size).frame(width: Theme.LookSize.storageSize, alignment: .trailing)
            Color.clear.frame(width: LookStorageItemRow.actionsWidth + Theme.Space.s3 + Theme.Space.s3)
        }
        .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
        .padding(.leading, Theme.Space.s2 + LookLegend.dot + Theme.Space.s3 + Theme.LookSize.rowMark + Theme.Space.s2).padding(.trailing, Theme.Space.s2)
        .frame(height: Theme.LookSize.smallControl, alignment: .bottom)
    }

    @ViewBuilder private func heading(_ title: String, key: LookStorageOrder.Key) -> some View {
        if let order {
            let selected = order.wrappedValue.key == key
            HStack(spacing: Theme.Space.s1) {
                Text(title)
                if selected {
                    Image(systemName: order.wrappedValue.ascending ? "chevron.up" : "chevron.down")
                        .font(.icon(.micro, weight: .semibold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(selected ? Theme.Look.ink2 : Theme.Look.ink3)
            .statsActivatable(cornerRadius: Theme.Radius.small) { order.wrappedValue = order.wrappedValue.picking(key) }
            .accessibilityLabel("Sort by \(title)")
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        } else {
            Text(title)
        }
    }
}

/// One item of a group (WF11, A12): its hue, its picture, the name, its share of the group, the size, Reveal in Finder on hover, and `›`
/// on a folder, which opens the folder's level. While that folder is scanned its row shows the progress and Stop.
struct LookStorageItemRow: View {
    let state: AppState
    let item: LookDiskItem
    let share: Double
    let striped: Bool
    @State private var hovering = false

    var body: some View {
        let storage = state.storage
        let loading = item.opensFolder && state.storagePendingFolder == item.path && storage.isScanning
        let held = state.breakdown.isMeasuring || storage.scanBlocked || (storage.isScanning && !loading)
        let face = HStack(spacing: Theme.Space.s3) {
            LookSwatch(color: item.picture == .smaller ? Theme.Look.idle : LookFolderHues.color(slot: item.slot), form: .dot)
            HStack(spacing: Theme.Space.s2) {
                picture.frame(width: Theme.LookSize.rowMark, height: Theme.LookSize.rowMark)
                Text(item.name).font(.scaled(.base)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(item.picture == .smaller ? Theme.Look.ink3 : Theme.Look.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The bar's room is kept on the smaller items' row, so every size sits in one column.
            LookBar(share: share, color: LookFolderHues.color(slot: item.slot)).frame(width: Theme.LookSize.tableBarWidth)
                .opacity(item.picture == .smaller ? 0 : 1)
            Text(ResourceFormat.fileBytes(item.bytes)).font(.scaled(.base, .value)).numerals().lineLimit(1).fixedSize()
                .foregroundStyle(item.picture == .smaller ? Theme.Look.ink3 : Theme.Look.ink)
                .frame(minWidth: Theme.LookSize.storageSize, alignment: .trailing)
            // The slot keeps its width on every row, the smaller items' row included, so the sizes stay in one column.
            Color.clear.frame(width: LookStorageItemRow.actionsWidth, height: 1).overlay(alignment: .trailing) { actions(loading: loading) }
            Image(systemName: "chevron.right").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.Look.ink3)
                .frame(width: Theme.Space.s3).opacity(item.opensFolder ? (held ? LookRing.dim : 1) : 0).accessibilityHidden(true)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.LookSize.folderRow)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.listRow)
            if hovering && item.opensFolder && !held { shape.fill(Theme.Look.hover) } else if striped { shape.fill(Theme.Look.stripe) }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .storageLit(state.storageLevels, id: item.path ?? item.id)
        .help(item.path.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? item.name)
        .contextMenu { if let path = item.path { menu(path) } }
        if item.opensFolder, let path = item.path, !loading {
            face.statsActivatable(cornerRadius: Theme.Radius.listRow) { if !held { state.openStorageFolder(path) } }
                .handCursor(!held)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.name), \(ResourceFormat.fileBytes(item.bytes))")
                .accessibilityAddTraits(.isButton).accessibilityHint(held ? "Wait for the scan or the measurement to finish" : "Opens \(item.name)")
        } else {
            face.accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private func actions(loading: Bool) -> some View {
        if loading {
            HStack(spacing: Theme.Space.s2) {
                ProgressView(value: state.storage.dial?.fraction ?? 0).progressViewStyle(.circular).controlSize(.mini)
                    .accessibilityLabel("Reading folder sizes")
                LookButton(title: "Stop", height: Theme.LookSize.smallControl) { state.storage.cancel() }.keyboardShortcut(.cancelAction)
            }
        } else if let path = item.path {
            LookRowIcon(symbol: "folder", label: "Reveal in Finder") { Finder.existing(path).map(Finder.reveal) }
                .opacity(hovering ? 1 : 0)
        }
    }

    @ViewBuilder private func menu(_ path: String) -> some View {
        if item.opensFolder { Button("Open in Finder") { Finder.existing(path).map(Finder.open(folder:)) } }
        if item.picture == .file { Button("Quick Look") { Finder.existing(path).map { QuickLookPanel.shared.show($0) } } }
        Button("Reveal in Finder") { Finder.existing(path).map(Finder.reveal) }
        Button("Copy Path") { Finder.copy(path) }
    }

    @ViewBuilder private var picture: some View {
        switch item.picture {
        case .app(let path): ItemIcon(source: .app(URL(fileURLWithPath: path)), size: CGSize(width: Theme.LookSize.rowMark, height: Theme.LookSize.rowMark))
        case .unknownApp: Image(systemName: ItemIcon.missingAppSymbol).font(.icon(.medium)).foregroundStyle(Theme.Look.ink2)
        case .folder: LookItemIcon(name: item.name, directory: true, size: Theme.LookSize.rowMark)
        case .file: LookItemIcon(name: item.name, directory: false, size: Theme.LookSize.rowMark)
        case .volume: LookCategoryMark(disk: item.path)
        case .smaller: Color.clear
        }
    }

    /// Room for the hover icons (two) or a running scan's progress and Stop, kept on every row so nothing shifts (A13, A14).
    static let actionsWidth: CGFloat = Theme.LookSize.iconButton * 2 + Theme.Space.s2 * 3
}

/// A small icon on a row's hover (A13): no box, a soft fill under the pointer only, its name as a tooltip.
struct LookRowIcon: View {
    let symbol: String
    let label: String
    var tint: Color?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Image(systemName: symbol).font(.icon(.small)).foregroundStyle(tint ?? Theme.Look.ink2)
            .frame(width: Theme.LookSize.iconButton, height: Theme.LookSize.iconButton)
            .background(hovering ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            .onHover { hovering = $0 }
            .statsActivatable(cornerRadius: Theme.Radius.row, action: action)
            .handCursor()
            .help(label)
            .accessibilityLabel(label)
    }
}

/// `Not measured`'s level (WF7, WF12, A9): what the walk could not read, sorted by why, with the paths, and the one action that would
/// shrink it.
struct LookStorageGapLevel: View {
    let state: AppState
    @Environment(\.permissions) private var permissions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StorageLevelToolbar(state: state) { EmptyView() }
            Group {
                if let result = state.breakdown.result {
                    card(LookDiskGap(report: result.report, accessObserved: accessObserved, measuredWithAccess: result.measuredWithAccess))
                } else {
                    LookMessageCard(symbol: "internaldrive", tint: Theme.Look.ink3, title: "Nothing measured yet",
                                    text: "Measure the disk on Storage to see what it could not read.", actions: []) { EmptyView() }
                }
            }
            .padding(.top, LookFrame.gap)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
    }

    private var accessObserved: Bool {
        guard let permissions else { return false }
        if case .observed = permissions.observation(.fullDiskAccess) { return true }
        return false
    }

    private func card(_ gap: LookDiskGap) -> some View {
        let breakdown = state.breakdown
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s2) {
                LookStorageGroupIcon(kind: .gap, warning: gap.warning, complete: gap.bytes == 0)
                Text("Not measured").font(.scaled(.label, .value)).lineLimit(1)
                Spacer(minLength: Theme.Space.s2)
                Text(ResourceFormat.fileBytes(gap.bytes)).font(.scaled(.label)).foregroundStyle(Theme.Look.ink3).numerals()
            }
            .frame(height: Theme.LookSize.smallControl + Theme.Space.s2)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Theme.Space.s4) {
                    ForEach(gap.causes) { found in causeView(found) }
                    Text(gap.line).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Theme.Space.s2)
            }
            .scrollIndicators(.automatic)
            HStack(spacing: Theme.Space.s2) {
                switch gap.action {
                case .grantAccess?:
                    LookButton(title: "Grant Full Disk Access", kind: .filled, leading: "lock.shield", height: Theme.LookSize.detailAction) {
                        permissions?.showGuide(.fullDiskAccess)
                    }
                case .measureAgain?:
                    LookButton(title: "Measure Again", kind: .filled, leading: "arrow.clockwise", height: Theme.LookSize.detailAction) {
                        // The walk runs on the breakdown, where its rows read `Calculating…`.
                        state.storageLevels.reset(to: nil)
                        breakdown.measure()
                    }
                    .disabled(breakdown.blocked).help(breakdown.heldReason ?? "")
                case nil:
                    EmptyView()
                }
            }
            .padding(.vertical, gap.action == nil ? 0 : Theme.Space.s2)
        }
        .padding(.horizontal, Theme.Space.s4).padding(.bottom, Theme.Space.s2)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityLabel("Not measured")
    }

    private func causeView(_ cause: LookDiskGap.Cause) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: cause.symbol).font(.icon(.small)).foregroundStyle(cause.warning ? Theme.Look.warning : Theme.Look.ink3)
                    .accessibilityHidden(true)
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
                    Text("and \(cause.more.formatted()) more \(cause.more == 1 ? "folder" : "folders")").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                }
            }
            .padding(.leading, Theme.Space.s5)
        }
        .accessibilityElement(children: .combine)
    }
}
