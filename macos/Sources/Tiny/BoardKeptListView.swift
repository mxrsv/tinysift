import SwiftUI

// A tool sheet's last list after a relaunch (spec 2026-12-24-kept-lists-and-group-reasons, Part A), drawn on the shared tool-sheet blocks
// in place of the sheet's own list. Read-only: no tick and no action that changes a file. `KeptList` (logic) says what it holds.
//
// Public API
//   BoardKeptListView(list:scanning:held:problem:checksFiles:picture:now:scan:)   the rows under their headings and the footer's one line

struct BoardKeptListView: View {
    enum Picture { case file, folder, none }

    let list: KeptList
    /// A new scan runs: the rows dim until its list takes their place.
    var scanning = false
    /// Why Scan Again cannot act now: a held control says why on the sheet (D152).
    var held: String?
    /// The new scan failed: its reason stands over the rows it left as they were.
    var problem: String?
    /// Full Disk Access is on, so looking at a path raises no permission question. Without it every row stays.
    var checksFiles = false
    let picture: Picture
    let now: Date
    /// Scan Again, which the banner holds in the header's place (D353).
    let scan: () -> Void
    @State private var gone: Set<String> = []
    @State private var openRow: String?
    @FocusState private var focus: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.boardHold) private var hold

    var body: some View {
        let sections = list.sections(without: gone)
        let rows = sections.flatMap(\.rows)
        VStack(alignment: .leading, spacing: 0) {
            if banner {
                BoardLastScanBanner(age: CleanLastScan.age(of: list.finishedAt, at: now), held: held) {
                    BoardScanAgainButton(title: LastScanLook.scanAgain, held: held, leads: true, scan: scan)
                }
                .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, Theme.Space.s3)
            }
            if let problem { BoardToolNotice(text: problem) { EmptyView() } }
            if rows.isEmpty {
                BoardSheetCentred(givesWay: false) { BoardToolMessage(title: KeptList.allGone, text: KeptList.allGoneText(scanning: scanning, queued: hold?.queued == true)) {
                    EmptyView()
                } }
            } else {
                BoardToolList(ids: rows.map(Self.rowID), rows: rows.count + sections.count, lazy: true, focus: $focus,
                              path: { id in rows.first { Self.rowID($0) == id }?.path }, openRow: .some(openRow), content: {
                    ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                        if let group = section.group { BoardToolGroupHeader(name: group) }
                        BoardRows(section.rows) { row in line(row) }
                    }
                    if list.cut {
                        Text(KeptList.cutNote).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                            .padding(.horizontal, BoardLayout.sheetRowInset).padding(.top, Theme.Space.s1)
                    }
                })
                .opacity(scanning ? Theme.Look.Board.dimmed : 1)
            }
            if !banner || hold?.waits == true { footer }
        }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: openRow)
        .task(id: [String(list.finishedAt.timeIntervalSinceReferenceDate), String(checksFiles)]) {
            gone = []
            guard checksFiles else { return }
            let paths = list.rows.compactMap(\.path)
            let missing = await Task.detached { KeptList.gone(paths) }.value
            if !Task.isCancelled { gone = missing }
        }
    }

    private var banner: Bool { Self.hasBanner(scanning: scanning) }
    /// The banner says how old the list is and scans again; a running scan's words take its place.
    static func hasBanner(scanning: Bool) -> Bool { LastScanSwitch.isOn && !scanning }

    /// A heading stands past the tick's column, so its rows keep that column too.
    private var hasGroups: Bool { list.rows.contains { $0.group != nil } }

    private static func rowID(_ row: KeptList.Row) -> String { "kept-\(row.id)" }

    /// The live list's picture column, so names keep their place when the scan's own list comes.
    private var pictureWidth: CGFloat {
        switch picture {
        case .file: BoardLayout.sheetFilePicture.width
        case .folder: BoardLayout.sheetPicture
        case .none: 0
        }
    }

    private func line(_ row: KeptList.Row) -> some View {
        let id = Self.rowID(row)
        let open = openRow == id
        let path = row.path
        return BoardToolRow(id: id, name: row.name, reason: row.reason, size: KeptList.size(row), sizeSpoken: KeptList.spokenSize(row),
                            sizeQuiet: true, past: banner, reservesTick: hasGroups, open: open, pictureWidth: pictureWidth,
                            detailsInset: BoardLayout.sheetRowInset + (hasGroups ? BoardLayout.sheetTick + BoardLayout.sheetRowSpace : 0)
                                + (pictureWidth == 0 ? 0 : pictureWidth + BoardLayout.sheetRowSpace),
                            focus: $focus,
                            quickLook: picture == .file ? path.map { path in { QuickLookPanel.shared.show(path) } } : nil,
                            actions: path.map { path in [BoardToolRowAction(title: "Show in Finder") { Finder.reveal(path) }] } ?? [],
                            disclose: path == nil ? nil : { openRow = open ? nil : id },
                            picture: { pictureView(path) },
                            hover: { EmptyView() },
                            details: { if let path { details(path) } })
            .id(id)
    }

    @ViewBuilder private func pictureView(_ path: String?) -> some View {
        switch picture {
        case .file:
            // A file's own icon is read from its path, which without Full Disk Access could raise a folder permission question.
            if !checksFiles {
                Image(systemName: "doc").font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
            } else if let path {
                FilePictureView(source: FilePicture.source(path))
            }
        case .folder:
            Image(systemName: "folder").font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
        case .none:
            EmptyView()
        }
    }

    /// An open row: where it is, and the ways to look at it.
    private func details(_ path: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text(verbatim: path).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label)
                .lineLimit(1).truncationMode(.middle).mayCutOff().help(path)
            HStack(spacing: Theme.Space.s2) {
                if picture == .file { BoardRowButton(title: "Quick Look") { QuickLookPanel.shared.show(path) } }
                BoardRowButton(title: "Show in Finder") { Finder.reveal(path) }
            }
        }
    }

    private var footer: some View {
        // The job the next scan waits for, with the way to it, as a list's own footer shows it.
        let waiting = scanning || hold?.waits != true ? nil : hold
        return HStack(spacing: Theme.Space.s2) {
            if let waiting, let job = waiting.job {
                BoardHeldLine(job: job)
                Spacer(minLength: Theme.Space.s4)
                BoardHeldButton(hold: waiting)
            } else {
                if scanning { ProgressView().progressViewStyle(.circular).controlSize(.small) }
                Text(scanning ? KeptList.scanningNote : held ?? KeptList.note).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }
}
