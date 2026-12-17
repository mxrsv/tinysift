import SwiftUI
import TinyEngine

// The board's Startup disk sheet (spec 2026-12-13-widget-board, D31; DESIGN.md "Board › Interaction recipes"), drawn over the dimmed
// board while `WidgetBoardSwitch` is on. `BoardDiskSheet` (logic) says what it shows; this file draws it.
//
// Public API
//   BoardSheetMotion                       how a board sheet enters and leaves (D74)
//   BoardSheetFrame(close:content:)        a board sheet: the dimmed board, 85% of the window's height, the grab handle; Esc closes
//   BoardDiskSheetView(sheet:...)          the sheet's header, summary, crumb and list, from one `BoardDiskSheet`
//   BoardDiskSheetHost(state:)             the sheet on the window's live state: opening it measures nothing (AC11)

/// How a board sheet enters and leaves (DESIGN.md "Motion"; spec D74): it enters as a panel does, the dimmed board fading in while the
/// card fades in and rises `Motion.distance`, within `slow`; it leaves as one crossfade within `base`. Reduced motion keeps only the
/// fades (`base`), and a scene render shows the settled sheet from the first frame (`playsEntryMotion`).
enum BoardSheetMotion {
    static func entry(reduceMotion: Bool) -> Animation { Theme.Motion.panel(reduceMotion: reduceMotion) }
    static let exit = Theme.Motion.base
    /// A sheet that leaves fades out whole; one that enters draws its own entry, scrim and card apart (`BoardSheetFrame`).
    static var transition: AnyTransition { .asymmetric(insertion: .identity, removal: .opacity) }
}

/// A sheet over the board: the board dimmed behind it, a 760 pt card rising from the bottom edge with a grab handle, 85% of the
/// window's height. A click on the dimmed board closes it, as Esc does (the sheet's close button holds the key).
struct BoardSheetFrame<Content: View>: View {
    let close: () -> Void
    /// The sheet is as tall as its content, up to the sheets' share of the window (the Result sheet, widget-board D75); otherwise it
    /// always takes that share, as a list's sheet does.
    var hugsContent = false
    @ViewBuilder let content: () -> Content
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion

    var body: some View {
        let settled = shown || !playsEntryMotion
        GeometryReader { geometry in
            let shape = UnevenRoundedRectangle(topLeadingRadius: Theme.Look.Board.stripRadius, topTrailingRadius: Theme.Look.Board.stripRadius)
            ZStack(alignment: .bottom) {
                Theme.Look.Board.sheetScrim
                    .opacity(settled ? 1 : 0)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    // The window's top edge still drags the window; a click there does not close the sheet.
                    .overlay(alignment: .top) { LookWindowDragArea().frame(height: BoardLayout.topBar) }
                    .accessibilityHidden(true)
                VStack(spacing: 0) {
                    Capsule().fill(Theme.Look.Board.grabHandle)
                        .frame(width: BoardLayout.handleWidth, height: BoardLayout.handleHeight)
                        .padding(.top, BoardLayout.handleTop)
                        .accessibilityHidden(true)
                    content()
                }
                .frame(width: min(BoardLayout.sheetWidth, geometry.size.width - 2 * BoardLayout.sheetInset),
                       height: hugsContent ? nil : geometry.size.height * BoardLayout.sheetHeightShare, alignment: .top)
                .background(Theme.Look.Board.sheetFill, in: shape)
                .background(.ultraThinMaterial, in: shape)
                .overlay { shape.strokeBorder(Theme.Look.Board.sheetRim, lineWidth: 1) }
                .clipShape(shape)
                .shadow(color: Theme.Look.Board.sheetShadow, radius: Theme.Look.Board.sheetShadowRadius, y: Theme.Look.Board.sheetShadowY)
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .opacity(settled ? 1 : 0)
                .offset(y: settled ? 0 : BoardLayout.sheetRise(reduceMotion: reduceMotion))
                // A flexible frame would take its whole room: the gap above a hugging sheet keeps it to its share and lets it be shorter.
                .padding(.top, hugsContent ? geometry.size.height * (1 - BoardLayout.sheetHeightShare) : 0)
            }
        }
        .environment(\.colorScheme, .dark)
        .onAppear { withAnimation(BoardSheetMotion.entry(reduceMotion: reduceMotion)) { shown = true } }
    }
}

/// The Startup disk sheet (D31): the disk's name and how old its measurement is, Find Large Files, the measure button and Close; the
/// summary (free of the whole, the bar, the last day's change, the days to full, Smart Clean's found figure with Review); then the
/// crumb and the list of the level shown. A row's hover lights its part of the bar, and the bar's hover lights its row.
struct BoardDiskSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        var measure: () -> Void = {}
        var stop: () -> Void = {}
        var findLargeFiles: () -> Void = {}
        var review: () -> Void = {}
        var open: (BoardDiskSheet.Level) -> Void = { _ in }
        var grantAccess: () -> Void = {}
        var dismissNotice: () -> Void = {}
    }

    let sheet: BoardDiskSheet
    /// What holds the measure button (another scan or a write); nil when it can act.
    var measureHeld: String?
    /// A Measure Again that failed over an earlier result: the result stays, this line says why (WF13).
    var notice: String?
    var actions = Actions()
    @State private var lit: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let notice { noticeLine(notice) }
            // The summary scrolls away with the list, on the shared scroll of a list of rows (`LookTable.swift`).
            VStack(alignment: .leading, spacing: 0) {
                summary
                // The crumb names the list; the intro, the walk and a failure have none.
                if case .rows = sheet.body { crumb.padding(.top, Theme.Space.s4).padding(.bottom, Theme.Space.s2) }
                content
            }
            .padding(.horizontal, BoardLayout.sheetInset)
            .padding(.bottom, BoardLayout.sheetInset)
            .lookTableScroll(rows: rowCount)
        }
        // A row left by a click (a level opened) never gets its hover's end: its part goes dark with the list it was in.
        .onChange(of: sheet.level) { lit = nil }
    }

    private var rowCount: Int {
        if case .rows(let rows) = sheet.body { rows.count } else { 0 }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: Theme.Space.s4) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                HStack(spacing: Theme.Space.s2) {
                    Image(systemName: "internaldrive").font(.icon(.medium, .value)).foregroundStyle(Theme.Look.Board.value)
                        .accessibilityHidden(true)
                    Text(sheet.title).font(.scaled(.title, .title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).mayCutOff()
                        .accessibilityAddTraits(.isHeader)
                }
                // A held Measure's reason follows the status (D152): it wraps, never cuts.
                Text(sheet.status).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Theme.Space.s4)
            HStack(spacing: Theme.Space.s2) {
                BoardSheetButton(title: "Find Large Files", action: actions.findLargeFiles)
                switch sheet.measure {
                case .stop:
                    BoardSheetButton(title: sheet.measure.title, action: actions.stop).help("Stop measuring. Nothing partial is kept")
                case .measure, .again:
                    BoardSheetButton(title: sheet.measure.title, action: actions.measure)
                        .disabled(measureHeld != nil)
                        .help(measureHeld ?? (sheet.measure == .again ? "Measure the disk again" : "See what holds the space in use"))
                }
                BoardSheetButton(symbol: "xmark", label: "Close", action: actions.close)
                    .keyboardShortcut(.cancelAction)
                    .help("Close")
            }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.top, BoardLayout.sheetInset - BoardLayout.handleTop - BoardLayout.handleHeight)
        .padding(.bottom, Theme.Space.s4)
    }

    private func noticeLine(_ text: String) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                .accessibilityHidden(true)
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s2)
            BoardSheetButton(symbol: "xmark", label: "Dismiss", size: BoardLayout.rowButton, action: actions.dismissNotice)
                .help("Dismiss")
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, Theme.Space.s3)
    }

    // MARK: Summary

    private var summary: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(sheet.free ?? "Collecting…").font(Theme.number(.figure)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                if let total = sheet.total {
                    Text(total).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            if !sheet.parts.isEmpty { bar }
            if sheet.change != nil || sheet.fullIn != nil {
                HStack(spacing: Theme.Space.s3) {
                    if let change = sheet.change { Text(change) }
                    Spacer(minLength: 0)
                    if let fullIn = sheet.fullIn { Text(fullIn) }
                }
                .font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            }
            if let smartClean = sheet.smartClean {
                HStack(spacing: Theme.Space.s2) {
                    Circle().fill(Theme.Look.Board.cleanable).frame(width: BoardLayout.captionDot, height: BoardLayout.captionDot)
                        .accessibilityHidden(true)
                    Text(smartClean).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                    Spacer(minLength: Theme.Space.s2)
                    Button(action: actions.review) {
                        Text("Review").font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.action)
                    }
                    .buttonStyle(.handPlain)
                    .accessibilityLabel("Review Smart Clean")
                }
            }
        }
        .padding(Theme.Space.s4)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
    }

    private var bar: some View {
        let whole = Double(sheet.parts.reduce(UInt64(0)) { $0 + $1.bytes })
        return LookStackedBar(segments: sheet.parts.map { part in
            LookStackedBar.Segment(name: part.name, value: part.size, share: whole > 0 ? Double(part.bytes) / whole : 0,
                                   color: Self.color(part.fill), hatched: part.fill == .hatched)
        }, lit: $lit, gap: BoardLayout.sheetBarGap)
        .frame(height: BoardLayout.sheetBar)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Look.Board.barRadius))
    }

    static func color(_ fill: BoardDiskSheet.Part.Fill) -> Color {
        switch fill {
        case .shade(let rank): Theme.Look.Board.diskShades[min(max(rank, 0), Theme.Look.Board.diskShades.count - 1)]
        case .hatched: Theme.Look.Board.hatch
        case .free: Theme.Look.Board.free
        }
    }

    // MARK: Crumb and list

    /// Hidden at the disk's level, where it would only repeat the title; below it, Back and each step, the last one not a button.
    @ViewBuilder private var crumb: some View {
        if sheet.crumbs.isEmpty {
            Text(sheet.title).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff()
                .accessibilityHidden(true)
        } else {
            HStack(spacing: Theme.Space.s2) {
                Button { actions.open(.disk) } label: {
                    Image(systemName: "chevron.left").font(.icon(.micro, .value)).foregroundStyle(Theme.Look.Board.value)
                        .frame(width: BoardLayout.rowButton, height: BoardLayout.rowButton)
                        .background(Theme.Look.Board.button, in: Circle())
                }
                .buttonStyle(.handPlain)
                .help("Back")
                .accessibilityLabel("Back")
                ForEach(Array(sheet.crumbs.enumerated()), id: \.offset) { index, step in
                    if index > 0 {
                        Image(systemName: "chevron.right").font(.icon(.micro)).foregroundStyle(Theme.Look.Board.caption).accessibilityHidden(true)
                    }
                    // The disk's name is the user's; a group's is the app's and fits.
                    if index == sheet.crumbs.count - 1 {
                        Text(step.name).foregroundStyle(Theme.Look.Board.value).lineLimit(1).layoutPriority(1)
                    } else {
                        Button { actions.open(step.level) } label: {
                            Text(step.name).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).truncationMode(.middle).mayCutOff()
                        }
                        .buttonStyle(.handPlain)
                    }
                }
            }
            .font(.scaled(.body))
        }
    }

    @ViewBuilder private var content: some View {
        switch sheet.body {
        case .rows(let rows):
            VStack(spacing: BoardLayout.sheetRowGap) {
                ForEach(rows) { row in
                    BoardDiskRowView(row: row, lit: $lit, open: { actions.open($0) })
                }
            }
            if let footnote = sheet.footnote {
                Text(footnote).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Theme.Space.s3)
            }
            if let action = sheet.action {
                BoardActionButton(title: action.title) {
                    switch action {
                    case .grantAccess: actions.grantAccess()
                    case .measureAgain: actions.measure()
                    }
                }
                .disabled(action == .measureAgain && measureHeld != nil)
                .padding(.top, Theme.Space.s3)
            }
        case .intro(let title, let text):
            VStack(spacing: Theme.Space.s3) {
                Text(title).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.Board.value)
                Text(text).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                BoardActionButton(title: BoardDiskSheet.Measure.measure.title, action: actions.measure)
                    .disabled(measureHeld != nil).help(measureHeld ?? "See what holds the space in use")
                    .padding(.top, Theme.Space.s1)
            }
            .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.s6)
        case .measuring(let words, let share):
            // D153: the walk's words and count, then its white bar where core knows the volume's count; a small spinner beside the words
            // where it does not, never a bar the code cannot fill.
            VStack(spacing: Theme.Space.s2) {
                HStack(spacing: Theme.Space.s2) {
                    if share == nil { ProgressView().progressViewStyle(.circular).controlSize(.small) }
                    Text(words).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label).lineLimit(1)
                }
                if let share { BoardBar(share: share).frame(width: BoardLayout.sheetScanBar) }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.s6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(words)
        case .failed(let detail):
            VStack(spacing: Theme.Space.s2) {
                Text("The measurement couldn’t finish").font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value)
                Text(detail).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.s6)
        }
    }
}

/// One row of the sheet's list (render "Sift — Startup Disk Sheet"): the swatch of its bar part, its symbol or picture, the name over
/// one line of detail, Show in Finder on hover or keyboard focus, the size, and `›` on a row that opens a level.
private struct BoardDiskRowView: View {
    let row: BoardDiskSheet.Row
    @Binding var lit: String?
    let open: (BoardDiskSheet.Level) -> Void
    @State private var hovering = false
    /// The row that opens a level has the keyboard's focus tint (`statsActivatable`): Show in Finder shows then too, as an item's does in
    /// the Review sheet (DESIGN.md, Board: a control that appears on hover also appears on keyboard focus).
    @State private var focused = false

    var body: some View {
        let lights = hovering || (row.part != nil && lit == row.part)
        let face = HStack(spacing: Theme.Space.s3) {
            HStack(spacing: Theme.Space.s3) {
                swatch
                picture
                VStack(alignment: .leading, spacing: 2) {
                    name
                    if let detail = row.detail { detailText(detail) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let reveal = row.reveal {
                Button { Finder.existing(reveal).map(Finder.reveal) } label: {
                    Image(systemName: "folder").font(.icon(.micro, .value)).foregroundStyle(Theme.Look.Board.value)
                        .frame(width: BoardLayout.rowButton, height: BoardLayout.rowButton)
                        .background(Theme.Look.Board.button, in: Circle())
                }
                .buttonStyle(.handPlain)
                .opacity(hovering || focused ? 1 : 0)
                .help(Self.showInFinder)
                .accessibilityLabel(Self.showInFinder)
            }
            if let size = row.size {
                Text(size).font(.scaled(.label, .value)).numerals().lineLimit(1).fixedSize()
                    .foregroundStyle(row.quietSize ? Theme.Look.Board.caption : Theme.Look.Board.value)
            }
            Image(systemName: "chevron.right").font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
                .opacity(row.opens == nil ? 0 : 1).accessibilityHidden(true)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetRow)
        .background(lights ? Theme.Look.Board.rowHover : Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            if let part = row.part { lit = inside ? part : (lit == part ? nil : lit) }
        }
        .contextMenu {
            if let path = row.reveal {
                Button(Self.showInFinder) { Finder.existing(path).map(Finder.reveal) }
                Button("Copy Path") { Finder.copy(path) }
            }
        }
        if let level = row.opens {
            // One element for VoiceOver, so its Show in Finder is an action of the row rather than a button inside it.
            face.statsActivatable(cornerRadius: Theme.Look.Board.rowRadius, focusShown: { focused = $0 }) { open(level) }
                .handCursor()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([row.name, row.size].compactMap { $0 }.joined(separator: ", "))
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Opens \(row.name)")
                .accessibilityActions {
                    if let path = row.reveal { Button(Self.showInFinder) { Finder.existing(path).map(Finder.reveal) } }
                }
        } else {
            face.accessibilityElement(children: .combine)
                .accessibilityActions {
                    if let path = row.reveal { Button(Self.showInFinder) { Finder.existing(path).map(Finder.reveal) } }
                }
        }
    }

    /// The board's one word for Finder's action (owner, 2026-12-17), as the Review sheet's items say it.
    static let showInFinder = "Show in Finder"

    @ViewBuilder private var name: some View {
        let text = Text(row.name).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
        if row.mayCut { text.truncationMode(.middle).mayCutOff() } else { text }
    }

    @ViewBuilder private func detailText(_ detail: String) -> some View {
        let text = Text(detail).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
        if row.mayCut { text.truncationMode(.middle).mayCutOff() } else { text }
    }

    @ViewBuilder private var swatch: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.swatchRadius)
        Group {
            switch row.fill {
            case .hatched?:
                shape.fill(Theme.Look.well).overlay {
                    DiagonalHatch(color: Theme.Look.Board.hatch, lineWidth: Theme.LookSize.hatchLine, step: Theme.LookSize.hatchStep).clipShape(shape)
                }
            case let fill?:
                shape.fill(BoardDiskSheetView.color(fill))
            case nil:
                Color.clear
            }
        }
        .frame(width: BoardLayout.swatch, height: BoardLayout.swatch)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var picture: some View {
        Group {
            switch row.picture {
            case .symbol(let name):
                Image(systemName: name).font(.icon(.small, .value))
                    .foregroundStyle(row.warning ? Theme.Look.Board.warning : Theme.Look.Board.value)
            case .item(.app(let path)):
                ItemIcon(source: .app(URL(fileURLWithPath: path)), size: CGSize(width: BoardLayout.glyph, height: BoardLayout.glyph))
            case .item(.unknownApp):
                Image(systemName: ItemIcon.missingAppSymbol).font(.icon(.small)).foregroundStyle(Theme.Look.Board.label)
            case .item(.folder):
                Image(systemName: "folder").font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
            case .item(.file):
                Image(systemName: "doc").font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
            case .item(.volume):
                Image(systemName: "internaldrive").font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
            case .item(.smaller), .none:
                EmptyView()
            }
        }
        .frame(width: BoardLayout.glyph, height: BoardLayout.glyph)
        .accessibilityHidden(true)
    }
}

/// A sheet's quiet round button: a 10% white capsule with its title, or a circle with a symbol (Close).
struct BoardSheetButton: View {
    var title: String?
    var symbol: String?
    var label: String?
    var size = BoardLayout.sheetButton
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    init(title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    init(symbol: String, label: String, size: CGFloat = BoardLayout.sheetButton, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let title {
                    Text(title).font(.scaled(.body, .value)).lineLimit(1).fixedSize()
                        .padding(.horizontal, Theme.Space.s3)
                        .frame(height: BoardLayout.sheetButton)
                } else if let symbol {
                    Image(systemName: symbol).font(.icon(size < BoardLayout.sheetButton ? .micro : .small, .value))
                        .frame(width: size, height: size)
                }
            }
            .foregroundStyle(enabled ? Theme.Look.Board.value : Theme.Look.Board.caption)
            .background(hovering && enabled ? Theme.Look.Board.buttonHover : Theme.Look.Board.button, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.handPlain)
        .onHover { hovering = $0 }
        .accessibilityLabel(label ?? title ?? "")
    }
}

/// The board's blue push button (D40): System Blue with a white label.
struct BoardActionButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.onFill).lineLimit(1).fixedSize()
                .padding(.horizontal, Theme.Space.s4)
                .frame(height: BoardLayout.sheetButton)
                .background(Theme.Look.Board.action.opacity(enabled ? 1 : Theme.Look.Board.dimmed), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.handPlain)
    }
}

/// The sheet on the window's state. It reads what is already held (the last measurement, the live disk reading, the samples kept
/// across Quit, Smart Clean's found figure) and measures only when its Measure button is pressed (AC11).
struct BoardDiskSheetHost: View {
    let state: AppState
    @State private var level: BoardDiskSheet.Level = .disk

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let breakdown = state.breakdown
            let sheet = BoardDiskSheet(inputs: state.boardDiskInputs(now: context.date), level: level)
            BoardSheetFrame(close: close) {
                BoardDiskSheetView(sheet: sheet, measureHeld: breakdown.heldReason, notice: breakdown.toast, actions: actions)
            }
        }
    }

    private func close() { state.closeDiskSheet() }

    private var actions: BoardDiskSheetView.Actions {
        let breakdown = state.breakdown
        return BoardDiskSheetView.Actions(
            close: close,
            measure: {
                level = .disk
                breakdown.measure()
            },
            stop: { breakdown.cancel() },
            findLargeFiles: {
                // The person asked for Large Files: a result that waited behind the sheet stays on the Review sheet's line (D84).
                state.closeDiskSheet(openingWaiting: false)
                state.openLargeFiles()
            },
            // The summary's Review opens the board's Review sheet in this one's place (D31, D30).
            review: { state.openReviewSheet(.top) },
            open: { level = $0 },
            grantAccess: { state.permissions.showGuide(.fullDiskAccess) },
            dismissNotice: { breakdown.dismissToast() }
        )
    }
}
