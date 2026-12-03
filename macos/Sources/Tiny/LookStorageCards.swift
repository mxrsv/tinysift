import AppKit
import SwiftUI
import TinyEngine
import UniformTypeIdentifiers

/// Storage's cards in the new look (NL-F51 to NL-F53): the breadcrumb, the folder list and
/// its rows, the detail card's facts, and the card that holds a state before or instead of a list (NL-F85). Logic lives in
/// `LookStorageModel.swift`; these only draw.

/// NL-F51: the breadcrumb (disk, the folders above, the folder shown). The column titles sort and the toolbar's `Search Folders` opens the
/// field; while a search is open the trail stays and the field sits at the line's trailing end (UR-E1), filtering the list as it is typed.
/// The trail is the first line of the folder list's card, not a card of its own (mock `.crumb`, index.html:415-417).
struct LookCrumbCard: View {
    let crumbs: [LookCrumb]
    @Binding var query: String
    @Binding var searching: Bool
    let reopen: (String) -> Void
    @FocusState private var fieldFocused: Bool

    var body: some View {
        line.frame(height: Theme.LookSize.smallControl).onChange(of: searching) { _, open in fieldFocused = open }
    }

    private var line: some View {
        HStack(spacing: Theme.Space.s3) {
            // UR-E1: the trail stays while a search is open; the field takes the line's trailing end and the trail shortens first.
            ViewThatFits(in: .horizontal) {
                trail(crumbs.map(Optional.some))
                // Last resort (a folder name that fills the line): the names truncate, so the trail never runs under the search field.
                trail(Self.shortened(crumbs), truncates: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if searching { field.frame(width: Theme.LookSize.crumbSearch) }
        }
    }

    private func trail(_ steps: [LookCrumb?], truncates: Bool = false) -> some View {
        HStack(spacing: Theme.Space.s2) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                if index > 0 {
                    Image(systemName: "chevron.right").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
                }
                if let step { crumb(step) } else { Text("…").font(.scaled(.label)).foregroundStyle(Theme.Look.ink3) }
            }
        }
        .fixedSize(horizontal: !truncates, vertical: false)
        .accessibilityElement(children: .contain).accessibilityLabel("Folder path")
    }

    /// The disk, `…`, then the folder shown and the one above it, when the whole trail does not fit.
    static func shortened(_ crumbs: [LookCrumb]) -> [LookCrumb?] {
        guard let first = crumbs.first, crumbs.count > 3 else { return crumbs.map(Optional.some) }
        return [first, nil] + crumbs.suffix(2).map(Optional.some)
    }

    @ViewBuilder private func crumb(_ step: LookCrumb) -> some View {
        let label = HStack(spacing: Theme.Space.s1) {
            switch step.kind {
            case .disk: Image(systemName: "internaldrive").font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
            case .volume: Image(systemName: "externaldrive").font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
            case .home: Image(systemName: "house").font(.icon(.small))
            case .folder: EmptyView()
            }
            Text(step.name).font(.scaled(.label, step.current ? .value : .text)).lineLimit(1)
        }
        .foregroundStyle(step.current ? Theme.Look.ink : Theme.Look.ink2)
        .help(step.path)
        if step.opens {
            label.statsActivatable(cornerRadius: Theme.Radius.row) { reopen(step.path) }
                .accessibilityLabel("Open \(step.name)")
        } else {
            label.accessibilityLabel(step.current ? "\(step.name), current folder" : step.name)
        }
    }

    private var field: some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: "magnifyingglass").font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
            TextField("Search in \(crumbs.last?.name ?? "this folder")", text: $query)
                .textFieldStyle(.plain).font(.scaled(.label)).focused($fieldFocused).focusEffectDisabled()
                .onExitCommand {
                    query = ""
                    searching = false
                }
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.LookSize.smallControl)
        .background(Theme.Look.field, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.Look.hairline))
    }
}

/// NL-F51: the folder list's card, its column titles over the rows, which scroll inside it (NL-U42).
struct LookFolderList<Top: View>: View {
    let rows: [StorageCell]
    let picked: String?
    /// The folder a scan is opening: its row shows the progress and `Stop`; the other rows wait.
    let opening: String?
    let storage: StorageState
    /// What the list says when it has no row: `Nothing inside this folder was counted.`, or no search match.
    let empty: String
    let otherVolumes: UInt64
    let pick: (StorageCell) -> Void
    let open: (StorageCell) -> Void
    /// Opens the grouped `N smaller items` row into its entries; nil when it folds none of them (only what the report left out).
    var showSmaller: (() -> Void)?
    /// The order the column titles set (item 22).
    let order: Binding<LookStorageOrder>
    /// The breadcrumb, above the column titles inside the card (mock `.g > .crumb`).
    @ViewBuilder var top: Top
    @FocusState private var focusedRow: String?

    var body: some View {
        VStack(spacing: 0) {
            top
            HStack(spacing: Theme.Space.s3) {
                columnTitle("Name", key: .name)
                Spacer(minLength: 0)
                columnTitle("Size", key: .size).padding(.trailing, Theme.Space.s3 + Theme.Space.s3)
            }
            // Mock `.fr.h`, index.html:420: Regular, quiet, no rule under it.
            .font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3)
            .padding(.leading, Theme.Space.s2 + LookLegend.dot + Theme.Space.s3).padding(.trailing, Theme.Space.s2)
            .frame(height: Theme.LookSize.smallControl, alignment: .bottom)
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    if rows.isEmpty {
                        Text(empty).font(.scaled(.base)).foregroundStyle(Theme.Look.ink3)
                            .frame(maxWidth: .infinity, minHeight: Theme.LookSize.folderRow * 2)
                    }
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, cell in
                        let loading = opening != nil && cell.node?.path == opening
                        LookFolderRow(cell: cell, picked: cell.id == picked, striped: index.isMultiple(of: 2), loading: loading ? storage : nil,
                                      focus: $focusedRow, pick: pick, open: open, showSmaller: showSmaller)
                            .opacity(opening == nil || loading ? 1 : LookRing.dim)
                            .allowsHitTesting(opening == nil || loading)
                    }
                }
                .padding(.top, Theme.Space.s1)
                .onMoveCommand { direction in
                    guard direction == .up || direction == .down,
                          let next = LookKeyboard.row(from: picked, in: LookStorageList.pickable(rows), down: direction == .down),
                          let cell = rows.first(where: { $0.id == next }) else { return }
                    pick(cell)
                    focusedRow = next
                }
            }
            .scrollIndicators(.automatic)
            // Mock `.g`, index.html:286: a card is its content: the list is as tall as its rows, and scrolls only past the room.
            .frame(maxHeight: Theme.Space.s1 + Theme.LookSize.folderRow * CGFloat(max(rows.count, 2)))
            if otherVolumes > 0 {
                Text("\(otherVolumes.formatted()) \(otherVolumes == 1 ? "volume is" : "volumes are") mounted inside and \(otherVolumes == 1 ? "was" : "were") not entered; \(otherVolumes == 1 ? "its size is" : "their sizes are") not counted here.")
                    .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s2)
            }
        }
        .padding(.horizontal, Theme.Space.s2)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityLabel("Folders")
    }

    /// A column title: a click sorts by it, Size largest first and Name A to Z, a second click turns it round; the sorted column's arrow
    /// is bright (the process tables' rule, `LookTable`).
    private func columnTitle(_ text: String, key: LookStorageOrder.Key) -> some View {
        let on = order.wrappedValue.key == key
        // Mock `.fr.h .srt`: the sorted title is `ink2` with its arrow, the other has none.
        let lit = Theme.Look.ink2
        return HStack(spacing: Theme.Space.s1) {
            Text(text).foregroundStyle(on ? lit : Theme.Look.ink3)
            if on {
                Image(systemName: order.wrappedValue.ascending ? "chevron.up" : "chevron.down")
                    .font(.icon(.micro, weight: .semibold)).foregroundStyle(lit)
            }
        }
        .statsActivatable(cornerRadius: Theme.Radius.small) { order.wrappedValue = order.wrappedValue.picking(key) }
        .accessibilityLabel("Sort by \(text)").accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// One row (NL-F51): a dot in the folder's hue, its icon, the name, a lock when part of it could not be read, the size (`at least` when it
/// is a floor), a chevron on a folder that opens. A click picks it; a double-click, the chevron or Return opens it (`[I 51]`); no line
/// under it (DS42).
struct LookFolderRow: View {
    let cell: StorageCell
    let picked: Bool
    /// An odd row, one step lighter (mock `.fr:nth-child(odd)`, `Theme.Look.stripe`).
    var striped = false
    /// Set while this folder is being opened by a scan.
    let loading: StorageState?
    let focus: FocusState<String?>.Binding
    let pick: (StorageCell) -> Void
    let open: (StorageCell) -> Void
    /// The grouped row only: lists the entries it folds. Nil leaves it the plain line it was.
    var showSmaller: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        let grouped = cell.node == nil
        let row = HStack(spacing: Theme.Space.s3) {
            RoundedRectangle(cornerRadius: Theme.Radius.swatch).fill(dot).frame(width: LookLegend.dot, height: LookLegend.dot)
            HStack(spacing: Theme.Space.s2) {
                icon.opacity(grouped ? LookRing.dim : 1)
                Text(cell.name).font(.scaled(.base, .text)).lineLimit(1).truncationMode(.tail)
                    .foregroundStyle(grouped ? Theme.Look.ink3 : Theme.Look.ink)
                if cell.node?.unreadable == true {
                    Image(systemName: "lock.fill").font(.icon(.micro)).foregroundStyle(Theme.Look.warning)
                        .help("Part of this folder could not be read")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            size
            trailing
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.LookSize.folderRow)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.listRow)
            if picked {
                shape.fill(LinearGradient(colors: [Theme.Look.pickRowLeading, Theme.Look.pickRowTrailing], startPoint: .leading, endPoint: .trailing))
                    .overlay(alignment: .leading) { LookPickBar() }
            } else if hovering && (!grouped || showSmaller != nil) {
                shape.fill(Theme.Look.hover)
            } else if striped {
                shape.fill(Theme.Look.stripe)
            }
        }
        .help(cell.node.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "")
        if grouped, let showSmaller {
            row.onHover { hovering = $0 }
                .statsActivatable(cornerRadius: Theme.Radius.listRow, focus: focus, id: cell.id, action: showSmaller)
                .help("Show these items")
                .accessibilityElement(children: .ignore).accessibilityLabel("\(cell.name), \(StorageText.size(of: cell))")
                .accessibilityHint("Shows these items").accessibilityAddTraits(.isButton)
        } else if grouped {
            row.accessibilityElement(children: .ignore).accessibilityLabel("\(cell.name), \(StorageText.size(of: cell))")
        } else {
            row.onHover { hovering = $0 }
                .statsActivatable(cornerRadius: Theme.Radius.listRow, focus: focus, id: cell.id,
                                  onReturn: { if cell.canScanInside { open(cell) } },
                                  onDoubleClick: cell.canScanInside ? { open(cell) } : nil) { pick(cell) }
                .accessibilityElement(children: .ignore).accessibilityLabel(spoken)
                .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction(named: "Open") { if cell.canScanInside { open(cell) } }
        }
    }

    /// Mock `.fr svg`, index.html:421: a folder is the outline glyph in `ink2`; a file, the system's icon.
    @ViewBuilder private var icon: some View {
        let directory = cell.node?.isDirectory ?? true
        if directory {
            Image(systemName: "folder").font(.icon(.medium)).foregroundStyle(Theme.Look.ink2)
                .frame(width: Theme.LookSize.logo, height: Theme.LookSize.logo).accessibilityHidden(true)
        } else {
            LookItemIcon(name: cell.name, directory: directory, size: Theme.LookSize.logo)
        }
    }

    private var dot: Color {
        // Only the largest folders carry a hue, the one their part of the summary bar has (LV-C5); the other rows have no dot.
        LookFolderHues.color(rank: cell.rank) ?? .clear
    }

    private var size: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
            if cell.opaque && cell.bytes == 0 {
                Text("Could not be read").font(.scaled(.base)).foregroundStyle(Theme.Look.ink3)
            } else {
                if cell.lowerBound { Text("at least").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
                Text(ResourceFormat.fileBytes(cell.bytes)).font(.scaled(.base, .value)).numerals()
                    .foregroundStyle(cell.node == nil ? Theme.Look.ink3 : Theme.Look.ink)
            }
        }
        .lineLimit(1).fixedSize()
    }

    @ViewBuilder private var trailing: some View {
        if let loading {
            LookButton(title: "Stop", height: Theme.LookSize.smallControl) { loading.cancel() }.keyboardShortcut(.cancelAction)
            ProgressView(value: loading.dial?.fraction ?? 0).progressViewStyle(.circular).controlSize(.mini)
                .frame(width: Theme.Space.s3).accessibilityLabel("Reading folder sizes")
        } else if cell.canScanInside {
            Image(systemName: "chevron.right").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.Look.ink3)
                .frame(width: Theme.Space.s3, height: Theme.LookSize.folderRow).contentShape(Rectangle())
                .onTapGesture { open(cell) }.handCursor()
                .help("Open \(cell.name)")
        } else if cell.node == nil, showSmaller != nil {
            // The grouped row opens downwards, in place: the same quiet chevron a folder has, turned.
            Image(systemName: "chevron.down").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.Look.ink3)
                .frame(width: Theme.Space.s3, height: Theme.LookSize.folderRow).accessibilityHidden(true)
        } else {
            Color.clear.frame(width: Theme.Space.s3)
        }
    }

    /// Name, kind and size words, so a spoken row says what a seen one does (NL-U52).
    private var spoken: String {
        var parts = [cell.name, cell.node?.isDirectory == false ? "file" : "folder", StorageText.size(of: cell)]
        if cell.opaque { parts.append("could not be read") } else if cell.node?.unreadable == true { parts.append("some contents could not be read") }
        return parts.joined(separator: ", ")
    }
}

/// NL-F52, NL-F53: the picked row's detail. Its facts scroll when the window is short, its actions stay pinned (`LookDetailCard`, DS66).
struct LookFolderDetailCard: View {
    let detail: LookFolderDetail
    let actions: [LookFolderAction]
    /// Look v2's `Clean inside this folder` (FS4): with it, the first two actions (`Open in
    /// Finder`, `Quick Look`) sit side by side and the block follows the rest.
    var folderOptions: LookFolderOptions?

    var body: some View {
        // The compact panel (S10, mock `.ins`).
        LookDetailCard(compact: true) {
            LookDetailHeader(name: detail.name) {
                icon.overlay(alignment: .bottomTrailing) { if detail.locked { lock } }
            } below: {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                    if detail.lowerBound { Text("at least").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
                    Text(detail.size).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).numerals()
                }
            }
            if !detail.parts.isEmpty { parts }
            if let note = detail.note { text(note) }
            if let description = detail.description { text(description) }
        } actions: {
            if let folderOptions {
                HStack(spacing: Theme.LookSize.detailActionGap) { ForEach(actions.prefix(2)) { button($0) } }
                ForEach(actions.dropFirst(2)) { button($0) }
                folderOptions
            } else {
                ForEach(actions) { button($0) }
            }
        }
    }

    private func button(_ action: LookFolderAction) -> some View {
        LookButton(title: action.title, leading: action.symbol, leadingTint: action.tint, height: Theme.LookSize.detailAction, fills: true,
                   font: .body, action: action.perform)
            .disabled(!action.enabled).help(action.help ?? "")
    }

    /// Mock `.ins .fld`, index.html:399: a folder is the outline glyph in `ink2` in a 36 pt box; a file, the system's icon.
    @ViewBuilder private var icon: some View {
        if detail.isDirectory {
            Image(systemName: "folder").resizable().scaledToFit().frame(width: Theme.LookSize.detailGlyph, height: Theme.LookSize.detailGlyph)
                .foregroundStyle(Theme.Look.ink2).frame(width: Theme.LookSize.detailTile, height: Theme.LookSize.detailTile).accessibilityHidden(true)
        } else {
            LookItemIcon(name: detail.name, directory: detail.isDirectory, size: Theme.LookSize.detailTile)
        }
    }

    private var lock: some View {
        Image(systemName: "lock.fill").font(.icon(.small)).foregroundStyle(Theme.Look.warning)
            .frame(width: Theme.LookSize.detailIcon * Theme.LookSize.lockBadge, height: Theme.LookSize.detailIcon * Theme.LookSize.lockBadge)
            .background(Theme.Look.sunk, in: Circle())
            .accessibilityLabel("Part of this folder could not be read")
    }

    private var parts: some View {
        let whole = max(detail.whole, 1)
        return VStack(alignment: .leading, spacing: Theme.Space.s2) {
            // A bar of one unnamed grey part says nothing the line under it does not.
            if detail.parts.contains(where: { $0.slot != nil }) {
                LookStackedBar(segments: detail.parts.map { part in
                    LookStackedBar.Segment(name: part.name, value: (part.lowerBound ? "at least " : "") + ResourceFormat.fileBytes(part.bytes),
                                           share: Double(part.bytes) / Double(whole), color: color(of: part))
                }, gap: LookSteppedBar.gap, minimum: LookSteppedBar.minimum)
                .frame(height: Theme.LookSize.storageBar)
            }
            VStack(spacing: 0) {
                ForEach(detail.parts) { part in
                    // Mock `.lrow`, index.html:369-371: a round dot, the name and the size in the page's text, 26 tall.
                    HStack(spacing: Theme.Space.s2) {
                        LookSwatch(color: color(of: part), form: .dot)
                        Text(part.name).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: Theme.Space.s2)
                        if part.lowerBound { Text("at least").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
                        Text(ResourceFormat.fileBytes(part.bytes)).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).numerals()
                    }
                    .frame(height: Theme.LookSize.legendRow)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// The folders' hues, `Other` in `idle` (mock `ramp`).
    private func color(of part: LookFolderDetail.Part) -> Color { LookFolderHues.color(slot: part.slot) }

    private func text(_ line: String) -> some View { LookDetailText(text: line) }
}

/// A detail card action (NL-F53): its title, symbol, whether it can act now and why not.
struct LookFolderAction: Identifiable {
    let title: String
    let symbol: String
    var enabled = true
    var help: String?
    /// The symbol's colour in place of the title's: `Review Permissions`' lock in the warning tone
    /// (R12).
    var tint: Color?
    let perform: () -> Void
    var id: String { title }
}

/// A card that holds one state in words (NL-F85): before a scan, scanning, stopped, failed, a folder macOS refused. The app's own copy and
/// controls, in the new look's type and quiet buttons; no filled button (NL-U05).
struct LookMessageCard<Extra: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    var text: String?
    var caption: String?
    let actions: [LookFolderAction]
    @ViewBuilder var extra: Extra

    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            Image(systemName: symbol).font(.icon(.large, weight: .medium)).foregroundStyle(tint).accessibilityHidden(true)
            Text(title).font(.scaled(.heading, .title)).multilineTextAlignment(.center)
            if let text {
                Text(text).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            extra
            HStack(spacing: Theme.Space.s2) {
                ForEach(actions) { action in
                    LookButton(title: action.title, leading: action.symbol, leadingTint: action.tint, action: action.perform).disabled(!action.enabled).help(action.help ?? "")
                }
            }
            .padding(.top, Theme.Space.s1)
            if let caption { Text(caption).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: LookMessageCard.textWidth)
        .padding(Theme.Space.s5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .lookCard()
    }

    static var textWidth: CGFloat { 460 }
}

/// A file's or folder's icon by its kind (a folder, a disk image, a video): the system's icon for the type, read from the name alone, so
/// nothing on disk is touched to draw a row.
struct LookItemIcon: View {
    let name: String
    let directory: Bool
    let size: CGFloat

    var body: some View {
        Image(nsImage: LookItemIcons.icon(name: name, directory: directory)).resizable().interpolation(.high)
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

@MainActor enum LookItemIcons {
    private static var cache: [String: NSImage] = [:]

    static func icon(name: String, directory: Bool) -> NSImage {
        let type: UTType = directory ? .folder : (name.split(separator: ".").count > 1 ? UTType(filenameExtension: (name as NSString).pathExtension) : nil) ?? .data
        if let hit = cache[type.identifier] { return hit }
        let image = NSWorkspace.shared.icon(for: type)
        cache[type.identifier] = image
        return image
    }
}
