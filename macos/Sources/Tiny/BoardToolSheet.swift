import SwiftUI

// The blocks every board tool sheet shares (spec 2026-12-13-widget-board, track B: Large Files, Duplicates, Projects, Docker, Browsers,
// Applications; D90 to D94, D104, D106, D108, D111; render "TinySift — Large Files Sheet"). They take the Review sheet's recipe: a header
// with the scope and age, a summary card with one bar, one row of filter chips, one flat list of 32 pt rows whose details open inside
// the row, `Show N more` after ten, a footer over a 1 pt rim, and the result line. Each block is generic: it holds words and closures a
// sheet hands it, never a tool's own type.
//
// Public API
//   BoardToolHeader(title:caption:...)         the title over its scope and age, the tool's own buttons, Scan Again (⌘R) or Stop, and Close
//   BoardToolSummary(figure:...)               the card: the figure, what the figure counts, the selection's words, and the one bar
//   BoardToolChips(chips:select:...)           one row of chips, each with its count; a gray note after them, or a menu pinned at the end
//   BoardToolGroupHeader(name:note:figure:tick:)   a group's line: its tick-all, name, note and figure, in the rows' columns
//   BoardToolRow(...)                          one 32 pt row; its details open inside it, one row at a time
//   BoardRunningMark(words:)                   the green dot of what runs now, with its words or alone
//   BoardToolMoreLine(title:...)               `Show N more · <size>` in white with a chevron (D85)
//   BoardToolResult(mark:title:detail:actions:)   the result line in the summary card, or under the header (D92, D104, D361): a × only without Undo, so Undo is never dropped
//   BoardToolNotice(text:...)                  a warning line under the header: the orange triangle, a sentence, the tool's actions
//   BoardToolFooter(words:...)                 the selection's words and the blue button that names its action and size
//   BoardSheetCentred { ... }                 a body with no list, in the middle of the room under the header
//   BoardToolMessage(title:text:...)           the body of a sheet with no list: what it looks at, a scan's count, why it ended
//   BoardRowButton(title:...)                  a 20 pt capsule button for a row's hover and details
//   BoardFilePeek(quickLook:reveal:)           a file row's two looks together: Quick Look's eye, then Show in Finder
//   BoardToolList(...)                         the list's scroll: the shared row scroll with the arrow keys

/// The header (D90, D106): the title over `<scope> · <age>` (never the figure, which the card holds), the tool's own buttons first, then
/// Scan Again with ⌘R, or Stop while a scan runs, then Close, which holds Esc as every board sheet's does.
struct BoardToolHeader<Extras: View>: View {
    let title: String
    let caption: String
    /// A scan runs: Stop takes Scan Again's place.
    var scanning = false
    /// The body holds the running scan's Stop (`BoardToolScanView`), so the header has none.
    var stopsInBody = false
    /// No scan button: the body already holds the sheet's one start (a sheet never scanned).
    var offersScan = true
    /// Scan Again is the sheet's one next step (a kept list), so it takes the blue.
    var scanLeads = false
    /// Why Scan Again cannot act now; nil when it can.
    var scanHeld: String?
    let scanAgain: () -> Void
    let stop: () -> Void
    let close: () -> Void
    /// The sheets this one was opened from (D154): the crumb under the header names them, as the other sheets' do (D158).
    var trail: [BoardCrumbStep] = []
    /// Back to the sheet `steps` back in the trail.
    var trailBack: (Int) -> Void = { _ in }
    @Environment(\.boardHold) private var hold
    @ViewBuilder var extras: Extras

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleLine
            // The one crumb line, under the header (D158).
            if !trail.isEmpty {
                BoardSheetCrumb(steps: BoardSheetCrumb.trail(trail, back: trailBack), back: { trailBack(1) })
                    .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, Theme.Space.s3)
            }
        }
    }

    private var titleLine: some View {
        BoardSheetHeading(title: title) {
            // A caption, not a figure: SF Pro, never rounded numerals (Review sheet, build line (9)). Empty where the body's title
            // already says all there is (Docker not installed).
            let caption = WaitingCopy.caption(caption, queued: hold?.queued == true)
            if !caption.isEmpty {
                Text(caption).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff()
            }
        } buttons: {
            extras
            if scanning {
                if !stopsInBody { BoardSheetButton(title: "Stop", action: stop).help("Stop the scan") }
            } else if offersScan {
                BoardScanAgainButton(title: "Scan Again", held: scanHeld, leads: scanLeads, scan: scanAgain)
            }
            BoardSheetButton(symbol: "xmark", label: "Close", action: close)
                .keyboardShortcut(.cancelAction)
                .help("Close")
        }
    }
}

/// Every board sheet's header lines (owner, 2026-12-19): the title centred on its buttons' 28 pt line, so its letters sit level with the
/// buttons' middle rather than above it, then the caption under both, about `s1` under the title as before.
struct BoardSheetHeading<Caption: View, Buttons: View>: View {
    let title: String
    /// A title the app does not choose (a disk's name) may end in "…".
    var titleMayCut = false
    @ViewBuilder var caption: Caption
    @ViewBuilder var buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s4) {
                titleText
                Spacer(minLength: Theme.Space.s4)
                HStack(spacing: Theme.Space.s2) { buttons }
            }
            .frame(minHeight: BoardLayout.sheetButton)
            caption
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.top, BoardLayout.sheetInset - BoardLayout.handleTop - BoardLayout.handleHeight)
        .padding(.bottom, Theme.Space.s3)
    }

    @ViewBuilder private var titleText: some View {
        let text = Text(title).font(.scaled(.title, .title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).accessibilityAddTraits(.isHeader)
        if titleMayCut { text.mayCutOff() } else { text }
    }
}

/// The summary card (D90, D106): the figure with what it counts on one baseline, the selection's words on the right, and one bar whose
/// white part is the selection's share. The legend is the one place the selection's size shows (the footer holds no size).
struct BoardToolSummary: View {
    /// A ceiling's or floor's words before the number (`up to`), if any.
    var lead = ""
    /// The number with its unit (`11.7 GB`) and a floor's `+`.
    let figure: String
    /// What the figure counts (`in 9 files`).
    var counts: String?
    /// The legend (`3.5 GB selected`, `Nothing selected`).
    let legend: String
    /// The selection's share of the figure, 0 to 1.
    let share: Double
    /// False once a run has changed what the figure counted, so a share of it would mean nothing.
    var showsBar = true
    /// One quiet line under the bar (Docker's disk on this Mac).
    var note: String?
    /// The whole card for VoiceOver, since its pieces are one reading.
    let spoken: String
    /// The result lines at the card's foot (D361); nil with none.
    var results: AnyView?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            reading
            if let results { results.environment(\.boardResultInCard, true) }
        }
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
    }

    private var reading: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    if !lead.isEmpty { Text(lead).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption) }
                    Text(figure).font(Theme.number(.title)).foregroundStyle(Theme.Look.Board.value)
                    if let counts { Text(counts).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption) }
                }
                .lineLimit(1)
                Spacer(minLength: Theme.Space.s3)
                Text(legend).font(.scaled(.body, .value)).foregroundStyle(share > 0 ? Theme.Look.Board.value : Theme.Look.Board.caption)
                    .numerals().lineLimit(1)
            }
            if showsBar { bar }
            if let note {
                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).numerals().fixedSize(horizontal: false, vertical: true)
            }
        }
        // The rows' inset at the sides, so the figure, the bar and the legend start and end where the rows' ticks and chevrons do.
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var bar: some View {
        GeometryReader { geometry in
            let selected = geometry.size.width * min(max(share, 0), 1)
            HStack(spacing: BoardLayout.sheetBarGap) {
                if selected > 0 { Rectangle().fill(Theme.Look.Board.value).frame(width: max(selected - BoardLayout.sheetBarGap, 0)) }
                Rectangle().fill(Theme.Look.Board.free)
            }
        }
        .frame(height: BoardLayout.sheetBar)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Look.Board.barRadius))
        .accessibilityHidden(true)
    }
}

/// One choice of the pinned chip's menu.
struct BoardToolMenuItem: Identifiable {
    let id: String
    let title: String
    var checked = false
    let run: () -> Void
}

/// The chip row (D93): a chip per kind that has items, each with its count, the selected one action blue with a white label; the kinds
/// scroll sideways and the last chip, a menu (Large Files' size floor), stays pinned at the end.
struct BoardToolChips: View {
    let chips: [BoardToolChip]
    let select: (String) -> Void
    /// The pinned chips, each with its label and its menu; empty for a sheet with none.
    var pinned: [BoardToolChipMenu] = []
    /// One gray line after the chips, on their line (Projects' `Sleeping: untouched for 90 days or more`).
    var note: String?

    var body: some View {
        BoardToolChipFlow(spacing: Theme.Space.s2) {
            ForEach(chips) { chip in
                BoardToolChipButton(chip: chip) { select(chip.id) }
            }
            if let note {
                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).fixedSize()
                    .frame(height: BoardLayout.sheetChip)
            }
            if !pinned.isEmpty {
                HStack(spacing: Theme.Space.s2) { ForEach(pinned) { menu($0) } }
                    .layoutValue(key: BoardToolChipPinned.self, value: true)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func menu(_ pinned: BoardToolChipMenu) -> some View {
        Menu {
            ForEach(pinned.items) { item in
                Button { item.run() } label: {
                    if item.checked { Label(item.title, systemImage: "checkmark") } else { Text(item.title) }
                }
            }
        } label: {
            HStack(spacing: Theme.Space.s1) {
                Text(pinned.label).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).fixedSize()
                Image(systemName: "chevron.down").font(.icon(.micro, .value)).foregroundStyle(Theme.Look.Board.label)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: BoardLayout.sheetChip)
        .background(Theme.Look.Board.button, in: Capsule())
        .accessibilityLabel(pinned.accessibility)
    }
}

/// A chip that opens a menu: Large Files' size floor and age.
struct BoardToolChipMenu: Identifiable {
    let label: String
    let accessibility: String
    let items: [BoardToolMenuItem]

    var id: String { accessibility }
}

private struct BoardToolChipPinned: LayoutValueKey { static let defaultValue = false }

/// The chips from left to right, wrapping onto a second line when they do not fit (a sheet's own scroll is its list's alone); the pinned
/// chip ends the last line at the trailing edge.
private struct BoardToolChipFlow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = place(in: proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in place(in: bounds.width, subviews) {
            for item in row.items {
                subviews[item.index].place(at: CGPoint(x: bounds.minX + item.x, y: bounds.minY + row.y), proposal: .unspecified)
            }
        }
    }

    private struct Row {
        var items: [(index: Int, x: CGFloat)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
        var y: CGFloat = 0
    }

    private func place(in width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let pinned = subviews[index][BoardToolChipPinned.self]
            var row = rows[rows.count - 1]
            let x = row.items.isEmpty ? 0 : row.width + spacing
            if !row.items.isEmpty, x + size.width > width {
                rows[rows.count - 1] = row
                row = Row()
                row.y = rows[rows.count - 1].y + rows[rows.count - 1].height + spacing
                rows.append(row)
                row = rows[rows.count - 1]
            }
            let at = row.items.isEmpty ? 0 : row.width + spacing
            // The pinned chip stands at the trailing edge of its line.
            row.items.append((index, pinned && width.isFinite ? max(width - size.width, at) : at))
            row.width = at + size.width
            row.height = max(row.height, size.height)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

private struct BoardToolChipButton: View {
    let chip: BoardToolChip
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.lookMaterial) private var material

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s1) {
                Text(chip.title).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value)
                if let count = chip.count {
                    // The selected chip's count is white, as on a segmented control; the others' are caption gray.
                    Text("\(count)").font(.scaled(.body)).numerals()
                        .foregroundStyle(chip.selected ? Theme.Look.pickedCount : Theme.Look.Board.caption)
                }
                if let note = chip.note {
                    Text(note).font(.scaled(.caption)).foregroundStyle(chip.selected ? Theme.Look.pickedCount : Theme.Look.Board.caption)
                }
            }
            .lineLimit(1).fixedSize()
            .padding(.horizontal, Theme.Space.s2)
            .frame(height: BoardLayout.sheetChip)
            .background(chip.selected ? Theme.Look.pickStep(material) : (hovering ? Theme.Look.Board.buttonHover : Theme.Look.Board.button), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.handPlain)
        .focusEffectDisabled()
        .onHover { hovering = $0 }
        .accessibilityLabel(chip.spoken ?? [chip.title, chip.count.map { "\($0)" }, chip.note].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(chip.selected ? .isSelected : [])
    }
}

/// A group's own line (D91's lists): no fill; the tick-all where the group has one, its name, a note after it, and its figure ending
/// where every row's size ends, the chevron's column kept empty.
struct BoardToolGroupHeader: View {
    let name: String
    var note: String?
    /// The words of what is selected inside it, beside the note.
    var selected: String?
    /// Nil for a group with no figure (`Remove these elsewhere`).
    var figure: String?
    var tick: BoardToolTick?
    /// A group of one kind of thing (Docker): its symbol in the rows' picture column, its count after the name, and a line under the
    /// name, with a symbol of its own where the line warns. Nil keeps the plain one-line header.
    var kind: Kind?

    struct Kind {
        let symbol: String
        var count: String?
        let caption: String
        var captionSymbol: String?
        let pictureWidth: CGFloat
    }

    var body: some View {
        if let kind { kindBody(kind) } else { plainBody }
    }

    private func kindBody(_ kind: Kind) -> some View {
        HStack(alignment: .top, spacing: BoardLayout.sheetRowSpace) {
            if let tick { BoardToolTickView(tick: tick) } else { Color.clear.frame(width: BoardLayout.sheetTick, height: 1) }
            Image(systemName: kind.symbol).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
                .frame(width: kind.pictureWidth, height: BoardLayout.sheetTick).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text(name).font(.scaled(.body, .title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                    if let count = kind.count {
                        Text(count).font(Theme.number(.body)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                    }
                    Spacer(minLength: Theme.Space.s3)
                    if let figure {
                        Text(figure).font(Theme.number(.body)).foregroundStyle(Theme.Look.Board.label).lineLimit(1).fixedSize()
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                    if let symbol = kind.captionSymbol {
                        Image(systemName: symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.value).accessibilityHidden(true)
                    }
                    Text(kind.caption).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
                }
            }
            // The row's chevron column, so the figure ends where every size does.
            Color.clear.frame(width: BoardLayout.rowButton, height: 1)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.top, Theme.Space.s2).padding(.bottom, Theme.Space.s1)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isHeader)
    }

    private var plainBody: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            if let tick { BoardToolTickView(tick: tick) } else { Color.clear.frame(width: BoardLayout.sheetTick, height: 1) }
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(name).font(.scaled(.body, .title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).layoutPriority(1)
                if let note {
                    Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                if let selected {
                    Text(selected).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.label).numerals().lineLimit(1).fixedSize()
                }
            }
            Spacer(minLength: Theme.Space.s3)
            if let figure {
                Text(figure).font(Theme.number(.body)).foregroundStyle(Theme.Look.Board.label).lineLimit(1).fixedSize()
            }
            // The row's chevron column, so the figure ends where every size does.
            Color.clear.frame(width: BoardLayout.rowButton, height: 1)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetItemMore)
        .padding(.top, Theme.Space.s1)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A tick box and what it does: a button named with its state (build line: the checkboxes are buttons).
struct BoardToolTick {
    var mark: SmartCleanCard.Mark
    let label: String
    var locked = false
    /// Why a locked box cannot change; nil says the Review sheet's words.
    var lockedReason: String?
    let action: () -> Void
}

/// A tick as a row, a group's line or a part inside an open row draws it.
struct BoardToolTickView: View {
    let tick: BoardToolTick

    var body: some View {
        SmartCleanRefreshTick(check: tick.mark == .on ? .on : tick.mark == .off ? .off : .mixed, label: tick.label, locked: tick.locked,
                              lockedReason: tick.lockedReason ?? CleanReviewPanelModel.lockedReason, action: tick.action)
            .frame(width: BoardLayout.sheetTick)
    }
}

/// What a row holds beside its name and size, where a tool has more: a state column of one width before the size, a size column of
/// one width (so the state words start on one edge), and where the open row's details start.
struct BoardToolRowColumns {
    var state: String?
    var sizeWidth: CGFloat?
    /// The details' leading inset; nil starts them under the name.
    var detailsLeading: CGFloat?
}

private struct BoardToolRowMarkView: View {
    let mark: BoardToolRowMark

    var body: some View {
        Group {
            switch mark {
            case .running: ProgressView().progressViewStyle(.circular).controlSize(.mini)
            case .locked: Image(systemName: "lock").font(.icon(.small)).foregroundStyle(Theme.Look.Board.label)
            case .done: Image(systemName: "checkmark").font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
            case .warning: Image(systemName: Severity.warning.symbol).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.warning)
            }
        }
        .frame(width: BoardLayout.sheetTick, height: BoardLayout.sheetTick)
        .accessibilityHidden(true)
    }
}

/// One named action of a row for VoiceOver and the context menu (a control that shows on hover is also an accessibility action).
struct BoardToolRowAction: Identifiable {
    let title: String
    let run: () -> Void
    var id: String { title }
}

/// One row (D90, D91, D352): 32 pt, its tick (or the empty room of one, so names line up), a picture (none at `pictureWidth` 0), the name and its
/// reason on one line, what shows on hover or keyboard focus, a gray figure in a fixed column where the tool has one, the size, and the
/// round button that opens its details inside the row. Opening is by a click anywhere on the line, the button or Return on the name; Space is Quick Look. The size reads
/// white when ticked and gray when not (`sizeQuiet`).
struct BoardToolRow<Picture: View, Hover: View, Details: View>: View {
    let id: String
    let name: String
    /// A quieter tail after the name (`:20-alpine`), which cuts before the name does.
    var detail: String?
    /// A red word after the name for what a tick cannot take back (a Docker volume); never cut.
    var badge: String?
    var reason: String?
    /// The end of the reason's line that is never cut (Duplicates' ` · oldest copy`): only `reason` gives way.
    var reasonTail: String?
    var reasonWarns = false
    /// The reason is one to read before a decision (a Docker volume that may hold the only copy): where the line cannot hold it, it wraps
    /// under the name and is never cut.
    var reasonWraps = false
    /// A quiet count before the size (`3 files`).
    var meta: String?
    /// Why the orange triangle before `meta` is there (a group whose copies stayed), its tooltip and part of the row's name.
    var warning: String?
    let size: String
    /// The size's fixed column, where a tool's header names it; nil lets the size take its own width.
    var sizeWidth: CGFloat?
    /// A second figure before the size, gray in a fixed column (a browser profile's cookies).
    var column: (text: String, width: CGFloat)?
    /// The size in words for VoiceOver (`up to 1.2 GB`); defaults to `size`.
    var sizeSpoken: String?
    /// A size that frees nothing from here, or an unticked row: gray.
    var sizeQuiet = false
    /// The size is being measured (D356): a small spinner in its place, and `size` in words for VoiceOver.
    var sizing = false
    /// The row is from a scan before this launch: its words are gray, its buttons are not (D353).
    var past = false
    var tick: BoardToolTick?
    /// What stands in the tick's place when there is no box.
    var mark: BoardToolRowMark?
    /// The room a tick takes when the row has none (group 5), so every name starts on one edge.
    var reservesTick = true
    /// Why the row can never be ticked: a lock in the tick's place, the reason on its hover, in place of the reason line while the row
    /// is hovered or has keyboard focus, and in the row's VoiceOver label.
    var lockReason: String?
    var open = false
    /// False for details that lay out their own columns under the row's (a Duplicates group's copies); they then get the row's full width.
    var insetsDetails = true
    /// Above and below the open details; 0 where they are only 28 pt lines, which stand on each other as the rows do (D352).
    var detailsPadding = Theme.Space.s2
    var pictureWidth: CGFloat = BoardLayout.sheetPicture
    var columns = BoardToolRowColumns()
    /// Where the open details start; nil puts them under the name of a row with a tick and a picture.
    var detailsInset: CGFloat?
    /// A quiet graphic or control after the size and before the chevron, always shown, one width in every row of a list (the Processes
    /// sheet's `Last 5 min` line and a process's `⋯`). Nil draws none.
    var accessory: AnyView?
    /// The row is lit as if under the pointer: its part of a bar is (Processes' breakdown).
    var lit = false
    /// How far a row of a tree sits in from the list's edge (a session's process tree).
    var indent: CGFloat = 0
    var focus: FocusState<String?>.Binding
    /// Space on the row; nil where the row has nothing to look at.
    var quickLook: (() -> Void)?
    /// Space on a row with no Quick Look, if the tool gives Space a job (Projects ticks the row).
    var onSpace: (() -> Void)?
    /// Show in Finder: with Quick Look's eye on hover or keyboard focus and while the row is open, in its menu and as an accessibility action.
    var reveal: (() -> Void)?
    /// What else a hover offers, also as accessibility actions.
    var actions: [BoardToolRowAction] = []
    /// Opens or closes the row's details. Nil for a row with nothing to open: no chevron (its column stays, so sizes keep one edge)
    /// and the name is not a button.
    let disclose: (() -> Void)?
    @ViewBuilder var picture: () -> Picture
    @ViewBuilder var hover: () -> Hover
    @ViewBuilder var details: () -> Details
    @State private var hovering = false
    @State private var focused = false
    @Environment(\.boardToolHold) private var hold

    /// Where the name starts, for the details under it: the row's inset, the tick and the picture, each with its gap.
    static var textEdge: CGFloat { textEdge(pictureWidth: BoardLayout.sheetPicture) }
    static func textEdge(pictureWidth: CGFloat) -> CGFloat {
        BoardLayout.sheetRowInset + BoardLayout.sheetTick + BoardLayout.sheetRowSpace + pictureWidth + BoardLayout.sheetRowSpace
    }

    private var showsHover: Bool { hovering || focused }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heldLine
            if open {
                VStack(alignment: .leading, spacing: 0) {
                    Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1).accessibilityHidden(true)
                    details()
                        .padding(.leading, detailsInset ?? columns.detailsLeading ?? (insetsDetails ? Self.textEdge : 0))
                        .padding(.trailing, insetsDetails ? BoardLayout.sheetRowInset : 0)
                        .padding(.vertical, detailsPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                    hold?.places.record(BoardToolHold.detailsID(id), BoardReviewPlaces.Place(y: 0, height: height, viewport: 0))
                }
                .transition(.opacity)
            }
        }
        .clipped()
        .boardRowFace(hovering || lit ? Theme.Look.Board.rowHover : Theme.Look.Board.row)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
        .contextMenu {
            lookActions
            ForEach(actions) { action in Button(action.title, action: action.run) }
        }
    }

    @ViewBuilder private var heldLine: some View {
        if let hold { line.boardReviewPlace(BoardReviewPlaces.lineID(id), in: hold.places) } else { line }
    }

    /// `disclose`, with the clicked line held in place when the row open above it closes.
    private var heldDisclose: (() -> Void)? {
        guard let disclose else { return nil }
        guard let hold, !open else { return disclose }
        return { hold.open(id, disclose) }
    }

    private var line: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            if let tick {
                BoardToolTickView(tick: tick)
            } else if let lockReason {
                Image(systemName: "lock").font(.icon(.small)).foregroundStyle(Theme.Look.Board.value)
                    .frame(width: BoardLayout.sheetTick, height: BoardLayout.sheetTick).contentShape(Rectangle())
                    .help(lockReason).accessibilityHidden(true)
            } else if let mark {
                BoardToolRowMarkView(mark: mark)
            } else if reservesTick {
                Color.clear.frame(width: BoardLayout.sheetTick, height: 1)
            }
            if let disclose = heldDisclose {
                label
                    // Focus is `statsActivatable`'s tint, never a ring; Space is Quick Look (or the tool's own), Return and a click open the details.
                    .statsActivatable(cornerRadius: Theme.Look.Board.rowRadius, focusTint: Theme.Look.Board.rowHover, focus: focus, id: id,
                                      focusShown: { focused = $0 }, onSpace: quickLook ?? onSpace, onDoubleClick: {}, action: disclose)
                    .accessibilityPress(disclose)
                    .accessibilityLabel(spoken)
                    .accessibilityValue(open ? "expanded" : "collapsed")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(open ? "Hides its details" : "Shows its details")
                    .accessibilityActions {
                        lookActions
                        ForEach(actions) { action in Button(action.title, action: action.run) }
                    }
            } else {
                label
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spoken)
            }
            if showsHover { hover() }
            if let reveal, showsHover || open {
                BoardFilePeek(quickLook: quickLook, reveal: reveal).accessibilityHidden(true)
            }
            if let warning {
                Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                    .help(warning).accessibilityHidden(true)
            }
            if let meta {
                Text(verbatim: meta).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).fixedSize()
                    .accessibilityHidden(true)
            }
            if let column {
                Text(verbatim: column.text).font(Theme.number(.body)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                    .frame(width: column.width, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            Group {
                if sizing {
                    ProgressView().controlSize(.mini)
                } else {
                    Text(verbatim: size).font(.scaled(.body, .value)).numerals().lineLimit(1).fixedSize()
                }
            }
            .frame(minWidth: sizeWidth, alignment: .trailing)
            .foregroundStyle(sizeQuiet && !past ? Theme.Look.Board.caption : Theme.Look.Board.value)
            .opacity(past ? Theme.Look.Board.dimmedFigure : 1)
            .frame(minWidth: columns.sizeWidth, alignment: .trailing)
            .accessibilityHidden(true)
            if let accessory { accessory }
            if let disclose = heldDisclose {
                BoardSheetButton(symbol: open ? "chevron.down" : "chevron.right", label: Self.discloseLabel(open: open, name: name),
                                 size: BoardLayout.rowButton, filled: false, action: disclose)
                    .help(Self.discloseLabel(open: open, name: name))
                    .accessibilityValue(open ? "expanded" : "collapsed")
            } else {
                Color.clear.frame(width: BoardLayout.rowButton, height: 1)
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetRow)
        .boardRowOpens(heldDisclose)
    }

    @ViewBuilder private var lookActions: some View {
        if let quickLook { Button("Quick Look", action: quickLook) }
        if let reveal { Button(BoardFinderButton.title, action: reveal) }
    }

    private var spoken: String {
        [name + (detail.map { Self.joiner(detail: $0) + $0 } ?? ""), badge, mark?.spoken, reason.map { $0 + (reasonTail ?? "") }, columns.state, lockReason,
         warning, meta, column?.text, sizeSpoken ?? size].compactMap { $0 }.joined(separator: ", ")
    }

    /// A tag joins its name (`node:20-alpine`); any other detail stands a space after it.
    static func joiner(detail: String) -> String { detail.hasPrefix(":") ? "" : " " }

    private var label: some View { words.opacity(past ? Theme.Look.Board.dimmedFigure : 1) }

    private var words: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            if pictureWidth > 0 {
                picture().frame(width: pictureWidth, height: BoardLayout.sheetFilePicture.height).accessibilityHidden(true).padding(.leading, indent)
            }
            // Name and reason share the line: with no priority between them, the shorter one stays whole and the longer one gives way.
            if reasonWraps, let reason {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                        nameLine
                        badgeText
                        Text(verbatim: reason)
                    }
                    .fixedSize()
                    VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                            nameLine
                            badgeText
                        }
                        Text(verbatim: reason).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                .padding(.vertical, Theme.Space.s1)
                // No spacer beside it: that would take a share of the width, which decides whether one line holds both.
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                oneLine
                Spacer(minLength: Theme.Space.s2)
            }
            if let state = columns.state {
                Text(verbatim: state).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                    .lineLimit(1).truncationMode(.tail).mayCutOff().help(state)
                    .frame(width: BoardLayout.sheetStateColumn, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var badgeText: some View {
        if let badge {
            Text(verbatim: badge).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.danger).lineLimit(1).fixedSize()
        }
    }

    private var oneLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            // A row that can never be ticked shows why under the pointer: its name comes first, so it does not move then.
            nameLine.layoutPriority(lockReason == nil ? 0 : 1)
            badgeText
            if let shown = showsHover ? lockReason ?? reason : reason {
                HStack(spacing: 0) {
                    Text(verbatim: shown).truncationMode(.middle).mayCutOff().help(shown)
                    if shown == reason, let reasonTail { Text(verbatim: reasonTail).fixedSize() }
                }
                .font(.scaled(.caption))
                .foregroundStyle(reasonWarns ? Theme.Look.Board.warning : Theme.Look.Board.caption)
                .lineLimit(1)
                // A warning is read before the end of a long name.
                .layoutPriority(reasonWarns ? 1 : 0)
            }
        }
    }

    private var nameLine: some View { nameText.help([name, detail].compactMap { $0 }.joined(separator: Self.joiner(detail: detail ?? ""))) }

    @ViewBuilder private var nameText: some View {
        if let detail, !detail.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: detail.hasPrefix(":") ? 0 : Theme.Space.s1) {
                Text(verbatim: name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                    .lineLimit(1).truncationMode(.middle).mayCutOff().layoutPriority(1)
                Text(verbatim: detail).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
                    .lineLimit(1).truncationMode(.middle).mayCutOff()
            }
        } else {
            Text(verbatim: name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                .lineLimit(1).truncationMode(.middle).mayCutOff()
        }
    }

    /// `Show details of clip.mov` closed, `Hide details of clip.mov` open.
    static func discloseLabel(open: Bool, name: String) -> String { "\(open ? "Hide" : "Show") details of \(name)" }
}

/// What runs now (D364): a green dot, then its words in caption gray, or the dot alone after a name, which says `Running` on hover.
struct BoardRunningMark: View {
    var words: String?
    var font: Font = .scaled(.caption)

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            Circle().fill(Theme.Look.Board.running).frame(width: BoardLayout.captionDot, height: BoardLayout.captionDot)
            if let words { Text(words).font(font).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).fixedSize() }
        }
        .help(words == nil ? "Running" : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words ?? "Running")
    }
}

/// `Show 12 more · 3.4 GB` in white with a chevron, never System Blue (D85); `selected` says how many picks sit behind the fold.
struct BoardToolMoreLine: View {
    let title: String
    var selected: String?
    /// The rows stand no tick before their picture (Login Items).
    var ticks = true
    /// The rows' picture width, so the line starts where their names do.
    var pictureWidth: CGFloat = BoardLayout.sheetPicture
    let action: () -> Void

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            HStack(spacing: Theme.Space.s1) {
                Text(title).font(.scaled(.body, .value)).numerals()
                Image(systemName: "chevron.down").font(.icon(.micro, .value)).accessibilityHidden(true)
            }
            .foregroundStyle(Theme.Look.Board.value)
            .padding(.vertical, Theme.Space.s1 / 2).padding(.horizontal, Theme.Space.s1)
            .contentShape(Rectangle())
            .statsActivatable(cornerRadius: Theme.Radius.small, action: action)
            .accessibilityPress(action)
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
            if let selected {
                Text(selected).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.label).numerals().lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        // Under the names, where the rows' text starts.
        .padding(.leading, BoardToolRow<EmptyView, EmptyView, EmptyView>.textEdge(pictureWidth: pictureWidth) - Theme.Space.s1
                 - (ticks ? 0 : BoardLayout.sheetTick + BoardLayout.sheetRowSpace))
        .frame(minHeight: BoardLayout.sheetItemMore, alignment: .leading)
    }
}

private struct BoardResultInCardKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The result line stands at the foot of the summary card (D361), under a hairline and in the card's own fill.
    var boardResultInCard: Bool {
        get { self[BoardResultInCardKey.self] }
        set { self[BoardResultInCardKey.self] = newValue }
    }
}

/// The result line (D92, D104, D361): the figures and the actions the code has, and a × only when it carries no Undo. It is the last line of
/// the summary card where the sheet shows one, and a card of its own under the header elsewhere. It wraps, never cuts.
struct BoardToolResult: View {
    struct Action: Identifiable {
        let title: String
        var enabled = true
        var help: String?
        let run: () -> Void
        var id: String { title }
    }

    let mark: BoardToolMark
    let title: String
    var detail: String?
    /// The title says what was freed: the board's green (D72).
    var titleIsCleanable = false
    var actions: [Action] = []
    /// A × at the line's end, for a line that carries no Undo (D104); nil draws none.
    var dismiss: (() -> Void)?
    @Environment(\.boardResultInCard) private var inCard

    var body: some View {
        if inCard {
            VStack(spacing: 0) {
                Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1)
                line
            }
        } else {
            line
                .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
                .padding(.horizontal, BoardLayout.sheetInset)
                .padding(.bottom, Theme.Space.s3)
        }
    }

    /// The mark, the first line of words and the buttons share one height, so they stand on one line whatever follows under it.
    private var line: some View {
        HStack(alignment: .top, spacing: Theme.Space.s2) {
            markView
                .frame(width: BoardLayout.glyph, height: BoardLayout.sheetButton)
                .accessibilityHidden(true)
            // The words take every point the buttons leave, so they wrap at the width they are drawn at and the line grows with them.
            // A spacer beside them split that room, and a detail measured on one line drew on two past the line's top and foot.
            words.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Theme.Space.s2) {
                ForEach(actions) { action in
                    BoardSheetButton(title: action.title, action: action.run).disabled(!action.enabled).help(action.help ?? "")
                }
                if let dismiss {
                    BoardSheetButton(symbol: "xmark", label: "Dismiss", size: BoardLayout.rowButton, filled: false, action: dismiss).help("Dismiss")
                }
            }
            .frame(minHeight: BoardLayout.sheetButton)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset).padding(.vertical, Theme.Space.s1)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var markView: some View {
        switch mark {
        case .running: ProgressView().progressViewStyle(.circular).controlSize(.small)
        case .symbol("checkmark") where titleIsCleanable:
            Image(systemName: "checkmark.circle.fill").font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.cleanable)
        case .symbol(let name): Image(systemName: name).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
        case .warning: Image(systemName: Severity.warning.symbol).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.warning)
        }
    }

    /// The detail stands beside the title where both fit on one line, else under it.
    @ViewBuilder private var words: some View {
        if let detail {
            if detail.contains("\n") {
                stacked(detail)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                        titleText.lineLimit(1)
                        detailText(detail).lineLimit(1)
                    }
                    .frame(minHeight: BoardLayout.sheetButton)
                    stacked(detail)
                }
            }
        } else {
            titleLine
        }
    }

    private func stacked(_ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            titleLine
            detailText(detail).fixedSize(horizontal: false, vertical: true).padding(.bottom, Theme.Space.s1)
        }
    }

    private var titleLine: some View {
        titleText.fixedSize(horizontal: false, vertical: true).frame(minHeight: BoardLayout.sheetButton)
    }

    private var titleText: some View {
        CountUpText(text: title, counts: mark == .symbol("checkmark"))
            .font(.scaled(.body, titleIsCleanable ? .value : .text))
            .foregroundStyle(titleIsCleanable ? Theme.Look.Board.cleanable : Theme.Look.Board.value)
            .numerals()
    }

    private func detailText(_ detail: String) -> some View {
        Text(detail).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).monospacedDigit()
    }
}

/// The one line over a list kept from the last scan while the next one runs (D291): what the scan is through, and a bar where the total is
/// known. Stop is the header's.
struct BoardToolRescan: View {
    let rescan: BoardRescan

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: BoardLayout.sheetRowSpace) {
                ProgressView().progressViewStyle(.circular).controlSize(.small)
                    .frame(width: BoardLayout.glyph, height: BoardLayout.glyph)
                Text(rescan.words).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).numerals()
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: BoardLayout.sheetButton, alignment: .leading)
            }
            if let share = rescan.share { BoardBar(share: share).padding(.bottom, Theme.Space.s1) }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset).padding(.vertical, Theme.Space.s1)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, Theme.Space.s3)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rescan.words)
    }
}

/// What an Empty Trash pressed on the sheet freed, in the move's place (spec 2026-12-24-empty-trash-step), with a ×.
struct BoardTrashFreedLine: View {
    let freed: TrashFreed
    let dismiss: () -> Void

    var body: some View {
        BoardToolResult(mark: .symbol("checkmark"), title: freed.title, detail: freed.detail, titleIsCleanable: true,
                        dismiss: dismiss)
    }
}

extension View {
    /// A list from the last scan while the next one runs: dimmed as a kept figure is, still to scroll and open.
    func boardKept(_ kept: Bool) -> some View { opacity(kept ? Theme.Look.Board.dimmedFigure : 1) }

    /// A sheet whose tool was scanned in an earlier launch scans again as it opens (`AppState.rescanOnOpen`), or once Full Disk Access is seen.
    func rescansOnOpen(_ own: RunningScan, _ state: AppState) -> some View {
        onChange(of: state.readsEverything, initial: true) { _, _ in state.rescanOnOpen(own) }
    }

    /// On a tool sheet's host, which stays while its faces change: a scan started there ends the freed line, as it ends the tool's own.
    func scanEndsTrashFreed(_ state: AppState, scanning: Bool) -> some View {
        onChange(of: scanning) { _, now in if now { state.emptiedTrash = nil } }
    }
}

extension AppState {
    func trashFreedLine(on place: BoardSheet.Kind) -> BoardTrashFreedLine? {
        trashFreed(on: place).map { freed in BoardTrashFreedLine(freed: freed, dismiss: { self.emptiedTrash = nil }) }
    }
}

/// A warning under the header (a folder that could not be read, a move held): the orange line triangle, a sentence that wraps, and the
/// tool's own buttons.
struct BoardToolNotice<Actions: View>: View {
    let text: String
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning).accessibilityHidden(true)
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s2)
            actions
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, Theme.Space.s3)
        .accessibilityElement(children: .contain)
    }
}

/// A footer's second action, drawn as a quiet button before the blue one.
struct BoardToolSecondAction {
    let title: String
    var enabled = true
    var help = ""
    let action: () -> Void
}

/// The footer (D90, D106, D111): over a 1 pt rim, the selection's words (no size; the card holds it) and what else the tool offers
/// (`Show`, `Clear`), then the blue button naming its action and size. A held button says why in the words' place.
struct BoardToolFooter<Accessories: View>: View {
    let words: String
    let actionTitle: String
    var enabled = true
    /// The button's tooltip: why it waits, or what it takes.
    var help: String?
    /// A second action of its own beside the button (Projects' Move Worktrees); nil for none.
    var second: BoardToolSecondAction?
    /// A key that presses the button (Docker's Scan Again after a removal, ⌘R); nil for none.
    var shortcut: KeyboardShortcut?
    /// The button starts a scan, so a held one is left to start by itself, as the header's Scan Again is.
    var scans = false
    /// The words say that nothing is selected: they stay unless the sheet's scan waits too, since the job is not
    /// what holds the button. A sheet whose words name the hold first (D152) shows the job.
    var nothingSelected = false
    let action: () -> Void
    @Environment(\.boardHold) private var hold
    @ViewBuilder var accessories: Accessories

    var body: some View {
        // A job elsewhere takes the words' place, with its count and the way to it.
        let held = enabled || (nothingSelected && hold?.holdsScan != true) ? nil : hold
        HStack(spacing: Theme.Space.s3) {
            if let job = held?.job {
                BoardHeldLine(job: job)
            } else {
                Text(words).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).numerals().fixedSize(horizontal: false, vertical: true)
            }
            accessories
            Spacer(minLength: Theme.Space.s4)
            if let held { BoardHeldButton(hold: held) }
            if let second {
                BoardSheetButton(title: second.title, action: second.action).disabled(!second.enabled).help(second.help)
            }
            if scans, let held, held.waits {
                BoardHeldScanButton(hold: held)
            } else {
                BoardActionButton(title: actionTitle, action: action).keyboardShortcut(shortcut).disabled(!enabled).help(help ?? "")
            }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }
}

/// The body of a sheet with nothing to list (never scanned, scanning, failed, nothing found): its message in the middle of the room left
/// under the header, so the sheet keeps its height and its message keeps one place from the first Scan to the end of the scan.
/// While the sheet's scan waits for a job, the waiting body stands there instead (`BoardHold`); `givesWay` false keeps the message, for
/// one a scan would not change (Docker not installed).
struct BoardSheetCentred<Content: View>: View {
    var givesWay = true
    @Environment(\.boardHold) private var hold
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            if givesWay, let hold, hold.waits { BoardWaitingBody(hold: hold) } else { content }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The body of a sheet with no list: a title, one sentence, a scan's count over its place, and the tool's buttons.
struct BoardToolMessage<Actions: View>: View {
    let title: String
    var text: String?
    /// Sentences after `text`, each on its own lines.
    var more: [String] = []
    /// A scan in stages: its counts side by side. One not shown yet keeps its room, so nothing moves when it comes.
    var counts: [BoardToolCount] = []
    /// A scan runs: a small spinner, since the code knows no total (D153).
    var spinning = false
    /// One quiet line under the actions (`Home folder · read-only scan`).
    var quiet: String?
    /// Why the actions are off, in words under them (spec D152: a held control says why on the sheet, never in a tooltip alone).
    var held: String?
    /// A picture over the title (Docker's app icon while its runtime is off).
    var picture: AnyView?
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            if let picture { picture.accessibilityHidden(true) }
            // The title stays on the sheet's centre with the counts and buttons under it; a scan's spinner hangs `s2` before it.
            Text(title).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.Board.value).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                .overlay(alignment: .leading) {
                    if spinning {
                        ProgressView().progressViewStyle(.circular).controlSize(.small)
                            .padding(.trailing, Theme.Space.s2).fixedSize().frame(width: 0, alignment: .trailing)
                    }
                }
            if let text {
                sentence(text)
            }
            ForEach(more, id: \.self) { sentence($0) }
            if !counts.isEmpty {
                HStack(spacing: Theme.Space.s6) {
                    ForEach(counts) { count in
                        figure(count.value, count.label).opacity(count.shown ? 1 : 0).accessibilityHidden(!count.shown)
                    }
                }
            }
            HStack(spacing: Theme.Space.s2) { actions }.padding(.top, Theme.Space.s1)
            if let held {
                Text(held).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.label).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let quiet {
                Text(quiet).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).truncationMode(.middle).mayCutOff()
            }
        }
        .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Space.s6)
    }

    private func sentence(_ text: String) -> some View {
        Text(text).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label).multilineTextAlignment(.center)
            .lineLimit(3).fixedSize(horizontal: false, vertical: true).help(text)
    }

    private func figure(_ value: String, _ label: String) -> some View {
        VStack(spacing: 0) {
            Text(value).font(Theme.number(.subfigure)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
            Text(label).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(label.lowercased())")
    }
}

/// A 20 pt capsule button for a row: what shows on hover and focus, and what a row's details offer (D91; one button height per kind).
struct BoardRowButton: View {
    let title: String
    var symbol: String?
    var ink = Theme.Look.Board.value
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.s1) {
                if let symbol { Image(systemName: symbol).font(.icon(.micro, .value)).accessibilityHidden(true) }
                Text(title).font(.scaled(.caption, .value)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(ink)
            .padding(.horizontal, BoardLayout.sheetRowSpace)
            .frame(height: BoardLayout.rowButton)
            .background(hovering ? Theme.Look.Board.buttonHover : Theme.Look.Board.button, in: Capsule())
            .contentShape(Capsule())
            .animation(BoardMotion.quick(reduceMotion), value: hovering)
        }
        .buttonStyle(.boardButton)
        .onHover { hovering = $0 }
    }
}

/// Quick Look, where the row has it, then Show in Finder: what a file's row offers on hover or keyboard focus and while it is open.
struct BoardFilePeek: View {
    var quickLook: (() -> Void)?
    let reveal: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            if let quickLook {
                BoardSheetButton(symbol: "eye", label: "Quick Look", size: BoardLayout.rowButton, filled: false, action: quickLook)
                    .help("Quick Look")
            }
            BoardFinderButton(action: reveal)
        }
    }
}

/// Holds the clicked line where it is on screen when the row open above it closes, as the Review sheet does (`BoardReviewPlaces`; the
/// clicked line never moves, owner 2026-12-17). The swap is drawn at once: a slide would move the line under the pointer. The scroll can
/// only give back what the list is scrolled by: nearer its top than the closing details are tall, the rows slide up as they always did.
@MainActor struct BoardToolHold {
    struct Pin: Equatable {
        let line: String
        let anchor: UnitPoint
    }

    let places: BoardReviewPlaces
    /// The list's row ids in drawing order, and the one open.
    let ids: [String]
    let openRow: String?
    let pin: (Pin) -> Void

    func open(_ id: String, _ disclose: () -> Void) {
        let line = BoardReviewPlaces.lineID(id)
        // Read before the change: the close moves the line.
        guard Self.closesAbove(id, open: openRow, in: ids), let openRow, let closing = places.place(Self.detailsID(openRow))?.height,
              let top = places.place(Self.topID)?.y, -top >= closing, let anchor = places.anchor(for: line) else { return disclose() }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            disclose()
            pin(Pin(line: line, anchor: anchor))
        }
    }

    /// The list's content, whose top is how far the list is scrolled, and a row's open details.
    static let topID = "#top"
    static func detailsID(_ row: String) -> String { "\(row)#details" }

    static func closesAbove(_ id: String, open: String?, in ids: [String]) -> Bool {
        guard let open, let above = ids.firstIndex(of: open), let here = ids.firstIndex(of: id) else { return false }
        return above < here
    }
}

/// Rows inside an open row's details that open one at a time themselves (a project's worktrees, D270): a row clicked here is held against
/// the one open among them, not against the row around them, which stays open. `ids` are these rows in drawing order.
struct BoardToolNestedRows<Content: View>: View {
    let ids: [String]
    let openRow: String?
    @ViewBuilder var content: () -> Content
    @Environment(\.boardToolHold) private var hold

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .environment(\.boardToolHold, hold.map { BoardToolHold(places: $0.places, ids: ids, openRow: openRow, pin: $0.pin) })
    }
}

/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct BoardToolHoldKey: EnvironmentKey {
    static let defaultValue: BoardToolHold? = nil
}

extension EnvironmentValues {
    /// The list's hold for its rows; nil where rows open on their own.
    var boardToolHold: BoardToolHold? {
        get { self[BoardToolHoldKey.self] }
        set { self[BoardToolHoldKey.self] = newValue }
    }
}

/// The list's scroll: the shared row scroll of a list of rows (`lookTableScroll`), with ↑ and ↓ moving the focus from one row to the
/// next, and Quick Look following it. `ids` are the rows on screen, in order.
struct BoardToolList<Content: View>: View {
    let ids: [String]
    let rows: Int
    /// Rows are built as they scroll into view, for a list whose length the app does not cap (Duplicates' groups, Applications' apps: no `Show N more`, D215).
    var lazy = false
    var focus: FocusState<String?>.Binding
    /// The path Quick Look follows for the focused row.
    var path: (String) -> String?
    /// The row a focus id belongs to, for a list whose rows hold more than one focus stop (an action's id is its row's id and a suffix).
    var rowID: (String) -> String = { $0 }
    /// For a list with one row open at a time: the open row's id, or `.some(nil)` while none is. A row opened below it stays where it was
    /// clicked while the open one closes (`BoardToolHold`). Nil for a list whose rows open on their own.
    var openRow: String??
    /// What stands over the rows and scrolls away with them (the Browsers sheet's warnings and summary, D267); each part has its own inset.
    var above: AnyView?
    /// A row to bring into view and focus once the list holds it (Search's `Show in Applications`, D284); ↓ and ↑ go on from it. If it
    /// moves while this stands, the list follows it only while it still has the focus, and never takes the focus back.
    var reveal: String?
    var onRevealed: () -> Void = {}
    @ViewBuilder var content: () -> Content
    /// A lazy list scrolls the row that took the focus into view: ↓ past the rows built so far reaches the next one.
    @State private var scrollTarget: String?
    /// The row `reveal` already brought into view and focused.
    @State private var landed: String?
    /// The clicked line to put back where it was on screen; nil once the scroll is set.
    @State private var pin: BoardToolHold.Pin?
    @State private var places = BoardReviewPlaces()

    var body: some View {
        column
            .environment(\.boardToolHold, hold)
            .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .scrollView).minY }) { top in
                places.record(BoardToolHold.topID, BoardReviewPlaces.Place(y: top, height: 0, viewport: 0))
            }
            .padding(.bottom, Theme.Space.s4)
            .onChange(of: focus.wrappedValue) { _, id in QuickLookPanel.shared.follow(id.flatMap(path)) }
            .onChange(of: pin) { _, now in if now != nil { pin = nil } }
            .task(id: revealed) {
                guard let row = revealed?.id else { return }
                let first = landed != row
                guard first || focus.wrappedValue.map(rowID) == row else { return }
                scrollTarget = nil
                try? await Task.sleep(for: Self.revealStep)
                guard !Task.isCancelled else { return }
                scrollTarget = row
                if first {
                    // A lazy row exists only once the scroll reached it: focus asked for sooner goes nowhere.
                    try? await Task.sleep(for: Self.revealStep)
                    guard !Task.isCancelled else { return }
                    landed = row
                    focus.wrappedValue = row
                }
                onRevealed()
            }
            .lookTableScroll(rows: rows, target: pin?.line ?? (lazy ? scrollTarget : nil), anchor: pin?.anchor, barInInset: true)
    }

    private struct Revealed: Equatable {
        let id: String
        let index: Int
    }

    private static var revealStep: Duration { .milliseconds(60) }

    private var revealed: Revealed? {
        reveal.flatMap { id in ids.firstIndex(of: id).map { Revealed(id: id, index: $0) } }
    }

    @ViewBuilder private var column: some View {
        if let above {
            VStack(alignment: .leading, spacing: 0) {
                above
                rowStack
            }
        } else {
            rowStack
        }
    }

    /// The rows with their arrow keys: a button in `above` that has the focus takes no arrow.
    private var rowStack: some View {
        stack
            .padding(.horizontal, BoardLayout.sheetInset)
            .onKeyPress(.downArrow) { move(1) }
            .onKeyPress(.upArrow) { move(-1) }
    }

    private var hold: BoardToolHold? {
        guard let openRow else { return nil }
        return BoardToolHold(places: places, ids: ids, openRow: openRow) { held in
            // The row the arrows last scrolled to must not take the scroll back once the pin is gone.
            scrollTarget = nil
            pin = held
        }
    }

    @ViewBuilder private var stack: some View {
        if lazy {
            LazyVStack(alignment: .leading, spacing: 0) { content() }
        } else {
            VStack(alignment: .leading, spacing: 0) { content() }
        }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard !ids.isEmpty else { return .ignored }
        let index = (focus.wrappedValue ?? reveal).flatMap { ids.firstIndex(of: rowID($0)) }.map { $0 + step } ?? (step > 0 ? 0 : ids.count - 1)
        let next = ids[min(max(index, 0), ids.count - 1)]
        focus.wrappedValue = next
        scrollTarget = next
        return .handled
    }
}
