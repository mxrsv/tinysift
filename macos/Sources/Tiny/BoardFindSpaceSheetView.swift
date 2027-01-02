import SwiftUI

// Find space on the board (spec 2026-12-13-widget-board, D377): cards to pick from and a bar that fills to the goal. `FindSpaceSheet` says every
// word.
//
// Public API
//   BoardFindSpaceSheetView(...)   the bar, then what is safe to clean, then the person's own files
//   BoardFindSpaceSheetHost        the sheet on the window's live state
//   BoardFindSpaceContinue         the picks that wait, in the board's search field

struct BoardFindSpaceSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        var scanAgain: () -> Void = {}
        var stop: () -> Void = {}
        var pick: (FindSpaceItem) -> Void = { _ in }
        var look: (String) -> Void = { _ in }
        var clean: () -> Void = {}
        var emptyTrash: () -> Void = {}
    }

    let sheet: FindSpaceSheet
    var stopping = false
    /// The previews are built or the confirmation is open: the cards wait.
    var asking = false
    /// Why Clean is off.
    var held: String?
    /// The first scan's Full Disk Access question while it stands: nothing runs before it is answered.
    var ask: ScanAccessAsk?
    var actions = Actions()
    @State private var showsAll = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var picking: Bool { sheet.content == .picking }
    private var works: Bool {
        switch sheet.content {
        case .finding, .cleaning: true
        case .picking, .done: false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BoardToolHeader(title: ask == nil ? sheet.headline : FindSpaceSheet.title, caption: "", scanning: works && !stopping && ask == nil,
                            offersScan: ask == nil && picking && !asking, scanAgain: actions.scanAgain, stop: actions.stop, close: actions.close) { EmptyView() }
            if let ask {
                BoardSheetCentred {
                    BoardToolMessage(title: PermissionKind.fullDiskAccess.title, text: PermissionCopy.sheetScanAsk) {
                        BoardSheetButton(title: PermissionCopy.scanWithoutIt, action: ask.scanWithout).accessibilityHint(PermissionCopy.scanWithoutItHint)
                        BoardActionButton(title: PermissionCopy.allowFullDisk, action: ask.allow)
                    }
                }
            } else if case .done(let result) = sheet.content {
                done(result)
            } else {
                line
                FindSpaceBar(sheet: sheet).padding(.horizontal, BoardLayout.sheetInset).padding(.vertical, Theme.Space.s3)
                cards
                if picking {
                    BoardToolFooter(words: sheet.problem ?? sheet.pickedText, actionTitle: sheet.cleanTitle, enabled: held == nil && !asking, help: held,
                                    nothingSelected: sheet.picked == 0, action: actions.clean) { EmptyView() }
                }
            }
        }
        .animation(Theme.Motion.panel(reduceMotion: reduceMotion), value: sheet.picked)
    }

    private var line: some View {
        Text(sheet.line).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, BoardLayout.sheetInset)
    }

    private var cards: some View {
        BoardScroll(padding: BoardLayout.sheetInset) { _, _ in
            VStack(alignment: .leading, spacing: Theme.Space.s5) {
                if !sheet.safe.isEmpty { section(FindSpaceSheet.safeTitle, FindSpaceSheet.safeLine, sheet.safe) }
                if !sheet.yours.isEmpty { section(FindSpaceSheet.yoursTitle, FindSpaceSheet.yoursLine, shownYours) }
                if shownYours.count < sheet.yours.count {
                    BoardSheetButton(title: "Show \(sheet.yours.count - shownYours.count) more") { showsAll = true }
                }
                ForEach(sheet.notes, id: \.self) { note in
                    Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(!picking || asking)
    }

    /// The first cards, and every picked one past them: what Clean takes is never out of sight.
    private var shownYours: [FindSpaceItem] {
        showsAll ? sheet.yours : sheet.yours.enumerated().filter { $0.offset < BoardLayout.FindSpace.firstCards || $0.element.isPicked }.map(\.element)
    }

    private func section(_ title: String, _ line: String, _ items: [FindSpaceItem]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(title).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.Board.value).accessibilityAddTraits(.isHeader)
                Text(line).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: BoardLayout.FindSpace.card), spacing: Theme.Space.s3)], spacing: Theme.Space.s3) {
                ForEach(items) { item in
                    FindSpaceCard(item: item, pick: { actions.pick(item) }, look: item.path.map { path in { actions.look(path) } })
                }
            }
        }
    }

    private func done(_ result: FindSpaceResult) -> some View {
        BoardSheetCentred(givesWay: false) {
            BoardToolMessage(title: sheet.headline, text: sheet.line) {
                if result.trashed > 0 {
                    BoardSheetButton(title: "Done", action: actions.close)
                    BoardActionButton(title: FindSpaceSheet.emptyTrash, action: actions.emptyTrash)
                } else {
                    BoardActionButton(title: "Done", action: actions.close)
                }
            }
        }
    }
}

/// The tall bar: one part per pick, green for what the Mac makes again and blue for the person's own, up to the goal's line.
private struct FindSpaceBar: View {
    let sheet: FindSpaceSheet

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            GeometryReader { box in
                let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius)
                ZStack(alignment: .leading) {
                    Theme.Look.Board.barTrack
                    HStack(spacing: 0) {
                        ForEach(sheet.segments) { part in
                            let width = part.share * box.size.width
                            Rectangle().fill(part.isSafe ? Theme.Look.Board.cleanable : Theme.Look.Board.action)
                                .overlay {
                                    if width > BoardLayout.FindSpace.symbolRoom {
                                        Image(systemName: part.symbol).font(.icon(.small)).foregroundStyle(Theme.Look.Board.onAction)
                                    }
                                }
                                .overlay(alignment: .trailing) { Theme.Look.Board.sheet.frame(width: min(1, width)) }
                                .frame(width: width)
                        }
                    }
                    if sheet.goalShare < 1 {
                        Theme.Look.Board.value.frame(width: BoardLayout.FindSpace.goalLine).offset(x: sheet.goalShare * box.size.width)
                    }
                }
                .clipShape(shape)
            }
            .frame(height: BoardLayout.FindSpace.bar)
            HStack {
                Text(sheet.pickedText)
                Spacer(minLength: Theme.Space.s3)
                Text(sheet.goalText)
            }
            .font(.scaled(.body)).numerals().foregroundStyle(Theme.Look.Board.caption)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sheet.spokenBar)
    }
}

/// One thing to pick: its picture, size and name. A click anywhere picks it; the eye opens Quick Look.
private struct FindSpaceCard: View {
    let item: FindSpaceItem
    let pick: () -> Void
    let look: (() -> Void)?
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius)
        Button(action: pick) {
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                picture.frame(maxWidth: .infinity).frame(height: BoardLayout.FindSpace.picture.height).padding(.bottom, Theme.Space.s2)
                Text(CleanFigure.amount(item.bytes, mark: item.mark)).font(.scaled(.lead, .title)).numerals().foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                Text(item.name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).lineLimit(1).truncationMode(.middle).mayCutOff()
                // A line of its own also where there is nothing to say, so the cards of a row keep one height.
                Text(item.caption.isEmpty ? " " : item.caption).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff()
            }
            .padding(Theme.Space.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(hovering ? Theme.Look.Board.buttonHover : Theme.Look.Board.row, in: shape)
            .overlay { if item.isPicked { shape.strokeBorder(Theme.Look.Board.action, lineWidth: BoardLayout.selectedRing) } }
            .overlay(alignment: .topLeading) { LookTickBox(mark: item.isPartly ? .mixed : item.isPicked ? .on : .off, round: true).padding(Theme.Space.s2) }
            .contentShape(shape)
        }
        .buttonStyle(.handPlain)
        .onHover { hovering = $0 }
        .help([item.name, item.caption].filter { !$0.isEmpty }.joined(separator: "\n"))
        .accessibilityLabel([item.name, CleanSizeMark.spoken(written: CleanFigure.amount(item.bytes, mark: item.mark)), item.caption]
            .filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(item.isPicked ? .isSelected : [])
        .overlay(alignment: .topTrailing) {
            if let look { BoardSheetButton(symbol: "eye", label: "Look at \(item.name)", action: look).help("Quick Look").padding(Theme.Space.s1) }
        }
    }

    @ViewBuilder private var picture: some View {
        if let path = item.path {
            let source = FilePicture.source(path), side = BoardLayout.FindSpace.icon
            let size = if case .thumbnail = source { BoardLayout.FindSpace.picture } else { CGSize(width: side, height: side) }
            ItemIcon(source: source, size: size, whole: true)
        } else {
            Image(systemName: item.symbol).font(.icon(.large)).foregroundStyle(item.isSafe ? Theme.Look.Board.cleanable : Theme.Look.Board.label)
        }
    }
}

struct BoardFindSpaceSheetHost: View {
    let state: AppState
    /// Stop stands where Scan Again was, and comes up under Clean's double click.
    @State private var stopGuard = StopClickGuard()

    var body: some View {
        // The goal goes as the sheet closes, which fades out with what it showed.
        BoardSheetFrame(close: close) {
            if let sheet = state.findSpaceSheet() {
                BoardFindSpaceSheetView(
                    sheet: sheet, stopping: state.findSpace.stopping || state.findSpace.scan.stopping, asking: state.findSpace.phase == .asking,
                    held: state.findSpaceHeld(sheet), ask: ask,
                    actions: .init(
                        close: close,
                        scanAgain: { if state.scanForFindSpace(again: true) != nil { stopGuard.started() } },
                        stop: {
                            guard stopGuard.takesStop(interval: NSEvent.doubleClickInterval) else { return }
                            state.stopFindSpace()
                        },
                        pick: { state.toggleFindSpace($0) },
                        look: { QuickLookPanel.shared.show($0) },
                        clean: { state.cleanFindSpace() },
                        emptyTrash: { state.emptyTrashAfterFindSpace() }))
            }
        }
    }

    private var ask: ScanAccessAsk? {
        guard state.boardScanAsks, !state.findSpace.isFinding else { return nil }
        return ScanAccessAsk.of(state.permissions, pending: .findSpace, scan: { state.scanForFindSpace() })
    }

    private func close() { state.closeFindSpace() }
}

/// The line on the window's live state, in a view of its own so a tick of its figures redraws no tile.
struct BoardFindSpaceContinueHost: View {
    let state: AppState

    var body: some View {
        if let sheet = state.findSpaceLine() {
            let putAway = { state.findSpace.putAway() }
            BoardFindSpaceContinue(sheet: sheet, putAway: !state.findSpace.isFinding && !state.findSpace.isBusy ? putAway : nil) { state.continueFindSpace() }
        } else {
            SearchFieldKeys().allowsHitTesting(false)
        }
    }
}

/// The board's line while a goal is open: how far the picks got, the way back to them, and a way to put them away.
struct BoardFindSpaceContinue: View {
    let sheet: FindSpaceSheet
    /// Nil while it runs or scans: then it cannot be put away.
    var putAway: (() -> Void)?
    var resume: () -> Void = {}

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            if !sheet.isDone {
                GeometryReader { box in
                    ZStack(alignment: .leading) {
                        Theme.Look.Board.tileTrack
                        Theme.Look.Board.action.frame(width: min(1, Double(sheet.picked) / Double(max(sheet.goal, 1))) * box.size.width)
                    }
                    .clipShape(Capsule())
                }
                .frame(width: BoardLayout.FindSpace.small.width, height: BoardLayout.FindSpace.small.height)
                // A press on the bar or the words is the field's: it opens Search.
                .allowsHitTesting(false)
            }
            Text(sheet.content == .picking ? "\(sheet.pickedText) of \(sheet.goalText)" : sheet.headline)
                .font(.scaled(.label)).numerals().foregroundStyle(Theme.Look.Board.label).lineLimit(1)
                .allowsHitTesting(false)
            BoardActionButton(title: sheet.isDone ? "See Result" : "Continue") { resume() }
            if let putAway {
                BoardSheetButton(symbol: "xmark", label: "Put away", action: putAway).help("Put away")
            }
        }
        .fixedSize()
    }
}
