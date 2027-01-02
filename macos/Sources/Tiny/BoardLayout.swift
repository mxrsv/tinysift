import AppKit
import SwiftUI

/// How large a tile is drawn. Every size here is a tile's own; `large` draws it all a quarter larger, its text, glyphs and marks too, so a
/// tile keeps its proportions (D311). Only the main window's board is `large`: the menu bar popover, the sheets and the onboarding cards
/// keep `standard`.
enum BoardTileSize: Equatable, Sendable {
    case standard, large

    var scale: CGFloat { self == .large ? 1.25 : 1 }
    /// Between a value and the line under it.
    var captionGap: CGFloat { self == .large ? 2 : 0 }
}

/// One try of a tile's caption in `ViewThatFits`: its words at a step. That view stops the app when two of its children share an id, across
/// its `ForEach`es too, so every try comes from one list.
struct BoardCaptionTry: Identifiable, Equatable {
    let id: Int
    let words: String
    let step: TypeScale.Step

    /// Each of `words`, the longest first, at each step before the next words.
    static func all(_ words: [String?], steps: [TypeScale.Step]) -> [BoardCaptionTry] {
        words.compactMap { $0 }.flatMap { words in steps.map { (words, $0) } }.enumerated()
            .map { BoardCaptionTry(id: $0.offset, words: $0.element.0, step: $0.element.1) }
    }
}

/// One try of a figure's row on a tile in grains, as `BoardCaptionTry`: one list, each with an id of its own. `whole`: with when a limit
/// resets, which is worth a figure one step smaller before it goes.
struct GrainRowTry: Hashable {
    let step: TypeScale.Step
    let whole: Bool

    static func all(_ steps: [TypeScale.Step]) -> [GrainRowTry] {
        steps.prefix(2).map { GrainRowTry(step: $0, whole: true) } + steps.map { GrainRowTry(step: $0, whole: false) }
    }
}

/// The widget board's geometry (spec 2026-12-13-widget-board, D9, D10; DESIGN.md "Board › Geometry"). A tile is always 100 pt tall
/// and one of four widths (Smart Clean's own is a fifth, D295); the widths include the 10 pt gaps they span, so tiles of any class line up in a strip. The 10 pt strip
/// padding and gap are the board's exception to Visual axes rule 3: the approved widths depend on them. A logic type: no view.
enum BoardLayout {
    /// Every tile's height: more content makes a tile wider, never taller (D9).
    static let tileHeight: CGFloat = 100
    /// The narrowest tile, and the step a wider class adds with its gap.
    static let unit: CGFloat = 100
    /// Between two tiles of a strip, and around them inside the strip.
    static let gap: CGFloat = 10
    static let stripPadding: CGFloat = 10
    /// Between two strips of a row, and between rows.
    static let stripGap: CGFloat = 20
    /// A strip's label above its own left edge, and the room it takes.
    static let labelGap: CGFloat = 8
    /// The top bar: the wordmark, `Board · Agents` and the `…` button (D2).
    static let topBar: CGFloat = 52
    /// A step of the top bar's `Board | Settings` at its least, so both are one width (D282).
    static let tabStep: CGFloat = 72
    /// The narrowest windows whose top bar has room between the app's name and the tabs for `New in 0.17.8`, and for `New`; under both the
    /// label is its gift alone (D369).
    static let whatsNewTitleRoom: CGFloat = 940, whatsNewShortRoom: CGFloat = 790
    /// The top bar's leading room for the window's close, minimise and zoom buttons.
    static let windowButtons: CGFloat = 84
    /// The close button's leading edge once the three stand on the top bar's middle (D262, `MainWindowButtons`).
    static let windowButtonInset: CGFloat = 19
    /// Every tile's one inset (D366), so labels, figures and captions start on the same line down the board. On the cells
    /// of `unit`, the words of a 1x tile, which has nothing at its trailing edge, may run past it to `wordsInset`: 84 pt of room.
    static let tileInset: CGFloat = 10
    static let wordsInset: CGFloat = 6
    /// The context row's glyph box: an SF Symbol, a ring or an app icon, one size for all (D12).
    static let glyph: CGFloat = 14
    /// What a ring or an agent's logo draws across inside that box: a `small` SF Symbol's optical size, so CPU's and Memory's rings and the
    /// logos read no larger than the symbols beside them (owner, 2026-12-19). An app's icon keeps the whole box: its art has its own margin.
    static let glyphMark: CGFloat = 12
    /// The context row: the glyph, then the label this far after it.
    static let glyphGap: CGFloat = 6
    /// The ring glyph's stroke (D18).
    static let ringLine: CGFloat = 2
    /// A CLEAN group's cleanable dot before its caption (D8; DESIGN.md "Colour roles": 6 pt).
    static let captionDot: CGFloat = 6
    /// An app's or a file's icon at the end of a figure's line (D366), and between two of them: the art has a margin of its own.
    static let mark: CGFloat = 28
    static let markGap: CGFloat = 4
    /// Smart Clean's round arrow.
    static let goButton: CGFloat = 40

    /// Where the round button stands on a tile of `size`: the trailing bottom corner, inside the tile's insets; on a tile two rows high the
    /// end of the figure's row (D350). While Smart Clean runs, a
    /// click here is Stop and one on the rest of the tile opens the sheet (D280, D315).
    static func buttonFrame(in size: CGSize) -> CGRect {
        let tall = size.height > tileHeight + 1
        let x = size.width - tileInset - goButton
        let y = tall ? tileInset + tallHeader + tallHeaderGap + (tallFigure - goButton) / 2 : size.height - tileInset - goButton
        return CGRect(x: x, y: y, width: goButton, height: goButton)
    }

    /// A tile two rows high (D350): the context row, level with a small tile's, the figure's row and its one caption from the top, each at a
    /// fixed height, so every large tile keeps one rhythm; then its chart, its rows or its app icons along the foot.
    static let tallHeader: CGFloat = glyph
    static let tallHeaderGap: CGFloat = 8
    static let tallFigure: CGFloat = 40
    static let tallCaptionGap: CGFloat = 5
    static let tallChart: CGFloat = 84
    static let tallRowGap: CGFloat = 7
    static let tallIcon: CGFloat = 32
    static let tallIconGap: CGFloat = 12
    static let tallIconColumns = 4
    static let tallDotColumns = 20

    /// A limit's bar under its value: 4 pt tall, across the tile.
    static let bar: CGFloat = 4
    /// The clear tile left on each side of a limit bar's projected mark.
    static let barMarkClear: CGFloat = 1
    /// A bar along a tile's foot (a scan's, a clean's, Smart Clean's result, a limit) stands on the 10 pt bottom inset, this far under
    /// the caption, level with the arrow's foot, so its round ends clear the tile's corners (owner, 2026-12-20, D231).
    static let barGap: CGFloat = 4
    /// The room every strip of the board, and a menu bar row that can show a bar, keeps under its tiles' value groups, so the values share
    /// one baseline (D14) whether a bar shows or not: the bar and its gap.
    static let barLane: CGFloat = bar + barGap
    /// Smart Clean's green bar (D56): its parts 2 pt apart, never told apart by a falling opacity.
    static let segmentGap: CGFloat = 2

    /// The green bar's parts across `width`, in order and `segmentGap` apart, filling it exactly. Each part is at least the bar's height
    /// wide, so a small group still shows as a round dot; the larger parts give up what that takes, by share. Empty shares draw nothing.
    static func segmentWidths(_ shares: [Double], width: CGFloat) -> [CGFloat] {
        let parts = shares.filter { $0 > 0 }
        let total = parts.reduce(0, +)
        guard !parts.isEmpty, total > 0 else { return [] }
        let room = width - segmentGap * CGFloat(parts.count - 1)
        guard room > 0 else { return [] }
        let minimum = min(bar, room / CGFloat(parts.count))
        var widths = parts.map { max(minimum, room * CGFloat($0 / total)) }
        let excess = widths.reduce(0, +) - room
        if excess > 0 {
            let spare = widths.reduce(0) { $0 + ($1 - minimum) }
            if spare > 0 { widths = widths.map { $0 - ($0 - minimum) * excess / spare } }
        }
        return widths
    }
    /// A tile caption's descent (`micro`), from its baseline to the foot of its line: a dot grid stops this far above the tile's inset, so
    /// its last row stands on the caption's baseline rather than in the descenders' room (owner, 2026-12-19).
    static func captionDescent(_ size: BoardTileSize) -> CGFloat { -NSFont.systemFont(ofSize: TypeScale.size(.micro)).descender * size.scale }
    /// Network's line beside its rates.
    static let line = CGSize(width: 62, height: 36)
    /// The startup disk's dot grid (3x): ten columns of five rows, one dot per 2% of the disk.
    static let dotColumns = 10
    static let dotRows = 5
    static let dot: CGFloat = 6
    static let dotGap: CGFloat = 4
    /// The 2x grid of the menu bar popover's Disk (menu bar spec, inferred): the board's fifty dots, smaller so the grid fits beside
    /// the figure.
    static let halfDot: CGFloat = 4
    static let halfDotGap: CGFloat = 2
    /// A tile whose popover is open: the 2 pt action blue ring of a selected tile (DESIGN.md "Board › Tiles").
    static let selectedRing: CGFloat = 2

    /// Edit Board (D24, D120): the `−`, `+` and row arrows' 20 pt hit area, how far a badge overhangs its tile's corner, the 2 pt
    /// insertion line, the lifted tile's scale, and the HIDDEN tray's dashed rim and line width before it wraps.
    enum Edit {
        static let hit: CGFloat = 20
        static let badgeOut: CGFloat = 6
        static let line: CGFloat = 2
        static let lift: CGFloat = 1.03
        static let dragStart: CGFloat = 4
        static let dash = StrokeStyle(lineWidth: 1, dash: [4, 4])
    }

    /// The CPU and Memory popovers (D27, the Stitch renders): 360 pt wide, a 16 pt inset and 12 pt between parts (`Theme.Space`), the
    /// header's 16 pt glyph and 28 pt close button, a 56 pt line chart, Memory's 8 pt bar with 8 pt legend swatches, 32 pt rows with
    /// 16 pt icons. In a scene the popover sits 12 pt under its tile, its arrow 14 pt square.
    enum Popover {
        static let width: CGFloat = 360
        /// What macOS adds on each side of a popover's window for its shadow, measured on macOS 27.
        static let shadow: CGFloat = 13
        static let inset = Theme.Space.s4
        static let gap = Theme.Space.s3
        static let close: CGFloat = 28
        static let chart: CGFloat = 56
        static let partsBar: CGFloat = 8
        static let partsGap: CGFloat = 2
        static let swatch: CGFloat = 8
        static let row: CGFloat = 32
        static let rowIcon: CGFloat = 16
        static let below = Theme.Space.s3
        static let arrow: CGFloat = 14
    }

    /// The Monitor tab in grains (D362). A tile's are in its own points, as every tile size here.
    enum Grain {
        /// From one grain's middle to the next: on a small tile, on CPU's large one, and on a popover.
        static let tilePitch: CGFloat = 3.4
        static let tallPitch: CGFloat = 5
        static let popoverPitch: CGFloat = 4.6
        /// How many columns wide the band behind a picked moment is.
        static let pickedColumns: CGFloat = 3
        static let dot: CGFloat = 6
        static let dotGap: CGFloat = 3
        static let chartGap: CGFloat = 5
        /// A row's bar in a popover; an energy row has no figure, so its bar is longer.
        static let rowBar: CGFloat = 44
        static let energyBar: CGFloat = 72
        static let portColumn: CGFloat = 42
        static let popoverChart: CGFloat = 56
        /// Each way of Network's chart, the upload under the download, and the floor between them.
        static let wayChart: CGFloat = 42
        static let floor: CGFloat = 3
        /// How many ports show before the list scrolls.
        static let portRows = 8
        static let inset = Theme.Space.s5
        static let button: CGFloat = 32
    }

    /// The gray shapes in place of what is not read yet (D356), in a small tile's points.
    enum Loading {
        static let figure: CGFloat = 50
        static let tallFigure: CGFloat = 82
        static let caption: CGFloat = 46
        static let tallCaption: CGFloat = 64
        static let icon: CGFloat = 27
        static let chartLine: CGFloat = 2
        /// A list row's name at its widest, its figure, and how high both are.
        static let name: CGFloat = 150
        static let rowFigure: CGFloat = 32
        static let line: CGFloat = 8
        /// A shape's height as a share of the type size, and its corner as a share of its height.
        static let capitals: CGFloat = 0.7
        static let corner: CGFloat = 0.28
    }

    /// A tile's width class (D9).
    enum Width: Equatable, Sendable {
        case one, two, three, four

        /// 100, 210, 320, 430: `n` units and the `n − 1` gaps between them.
        var points: CGFloat { points(unit: BoardLayout.unit) }

        func points(unit: CGFloat) -> CGFloat {
            switch self {
            case .one: Self.spanning(1, unit)
            case .two: Self.spanning(2, unit)
            case .three: Self.spanning(3, unit)
            case .four: Self.spanning(4, unit)
            }
        }

        private static func spanning(_ units: CGFloat, _ unit: CGFloat) -> CGFloat { units * unit + (units - 1) * BoardLayout.gap }
    }

    /// A strip hugs its tiles (D10): their widths, the gaps between them and its padding on both sides.
    static func stripWidth(_ tiles: [Width]) -> CGFloat {
        guard !tiles.isEmpty else { return 2 * stripPadding }
        return tiles.reduce(0) { $0 + $1.points } + CGFloat(tiles.count - 1) * gap + 2 * stripPadding
    }

    /// A strip's height: one tile and its padding.
    static var stripHeight: CGFloat { tileHeight + 2 * stripPadding }

    /// How many of `total` dots are used, rounded to the nearest dot; a disk with any space used shows at least one.
    static func usedDots(used: UInt64, total: UInt64, dots: Int = dotColumns * dotRows) -> Int {
        guard total > 0 else { return 0 }
        let share = Double(min(used, total)) / Double(total)
        let count = Int((share * Double(dots)).rounded())
        return used > 0 ? max(1, count) : count
    }

    /// A strip's label is tracked 0.04 em (Stitch), upper case.
    static let labelTracking: CGFloat = 0.04

    /// The screens with a scan of their own in display order, and each one's width class in the HIDDEN tray: on the grid `BoardGrid` sizes it.
    static let toolScreens: [AppState.Screen] = [.projects, .largeFiles, .duplicates, .docker, .browsers]
    static func toolWidth(for screen: AppState.Screen, listed: [AppState.Screen]) -> Width {
        screen == .projects || screen == .largeFiles && !listed.contains(.docker) ? .two : .one
    }

    /// Where a tile's words end; on a tab's wider cells (D373) every tile has the one inset.
    static func trailingInset(_ width: Width, unit: CGFloat = BoardLayout.unit) -> CGFloat { width == .one && unit == Self.unit ? wordsInset : tileInset }

    /// The room a tile's label has on one line: the tile's width inside its insets, after the glyph and its gap (64 pt in a 1x tile).
    static func labelRoom(_ width: Width) -> CGFloat { valueRoom(width) - glyph - glyphGap }

    /// A tile label's weight: the title weight (semibold) on the board (spec D69), the value weight (medium) in the released menu bar
    /// popover until the board is on for release.
    static let labelWeight: TypeScale.Weight = .title

    /// D136: on the board a limit's caption takes its own line under the value, naming the window and the time, and its bar the tile's
    /// bottom inset as a scan's bar does (the "TinySift — Agents Tab" render draws the bar under the caption); the released menu bar
    /// popover keeps the caption beside the value, with the bar on its line, until the board is on for release.
    static let limitCaptionUnder = true

    /// How wide a label draws: `caption` in `labelWeight`, as `BoardTile`'s context row sets it.
    static func labelWidth(_ text: String) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: TypeScale.size(.caption), weight: labelWeight.appKit)]).width
    }

    /// How wide a value draws at `step`, as `BoardTile` draws it: the number in SF Pro Rounded with tabular digits at the title weight,
    /// a size's unit (` GB`) and its leading words (`up to `) at the step's unit step in the value weight.
    static func valueWidth(_ figure: String, step: TypeScale.Step) -> CGFloat {
        let base = NSFont.systemFont(ofSize: TypeScale.size(.figure), weight: TypeScale.Weight.title.appKit).withSize(TypeScale.size(step))
        let rounded = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: base.pointSize) } ?? base
        let digits = NSFont(descriptor: rounded.fontDescriptor.addingAttributes([.featureSettings: [[
            NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType, NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector,
        ]]]), size: rounded.pointSize) ?? rounded
        func width(_ text: String, _ font: NSFont) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        guard let split = BoardFigure.split(figure) else { return width(figure, digits) }
        // Every step a value tries takes `caption` for its unit (`TypeScale.Step.unit`; a check holds it).
        let unit = NSFont.systemFont(ofSize: TypeScale.size(.caption), weight: TypeScale.Weight.value.appKit)
        return width(split.lead, unit) + width(split.number, digits) + width(split.unit, unit)
    }

    /// The room a tile's value has: the tile's width inside its insets (84 pt in a 1x tile, 119.5 pt on a tab).
    static func valueRoom(_ width: Width, unit: CGFloat = BoardLayout.unit) -> CGFloat { width.points(unit: unit) - tileInset - trailingInset(width, unit: unit) }

    /// A strip's label line: the `caption` step's line height in the label's weight, rounded up.
    static var labelLine: CGFloat { labelLine(.standard) }
    static func labelLine(_ size: BoardTileSize) -> CGFloat {
        let font = NSFont.systemFont(ofSize: TypeScale.size(.caption), weight: .medium)
        return ceil((font.ascender - font.descender + font.leading) * size.scale)
    }

    /// The height of `rows` rows of strips under the top bar, with the board's padding above and below.
    static func height(rows: Int) -> CGFloat {
        let row = labelLine + labelGap + stripHeight
        return topBar + Search.room(over: stripGap) + 2 * stripGap + CGFloat(rows) * row + CGFloat(max(rows - 1, 0)) * stripGap
    }

    /// The tabs' window (D310): one size for all three, holding `rows` strips and the same clear room above and below them.
    enum Tabs {
        static let rows = 3
        static let margin: CGFloat = 40
        /// A cell's width on every tab (D373), wider than it is tall: the strip is then as wide as a sheet, 760 pt in the window, and its side
        /// margins a sheet's.
        static let unit: CGFloat = 139.5
        static var strip: CGFloat { (Width.four.points(unit: unit) + 2 * stripPadding) * BoardTileSize.large.scale }
        static let sides = sheetInset
        static var width: CGFloat { sheetWidth + 2 * sheetInset }
        static var height: CGFloat { height(rows: rows) }
        static func height(rows: Int) -> CGFloat {
            let scale = BoardTileSize.large.scale
            let row = labelLine(.large) + (labelGap + stripHeight) * scale
            return ceil(topBar + Search.room(over: margin) + 2 * margin + CGFloat(rows) * row + CGFloat(rows - 1) * stripGap * scale)
        }

        /// A window kept from the one board takes this size once: under the same middle and top edge, whole on its screen.
        static func frame(from kept: CGRect, in visible: CGRect) -> CGRect {
            let size = CGSize(width: min(width, visible.width), height: min(height, visible.height))
            let x = min(max(kept.midX - size.width / 2, visible.minX), visible.maxX - size.width)
            let y = min(max(kept.maxY - size.height, visible.minY), visible.maxY - size.height)
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }

    /// The search field over the strips and the results it opens (D340). The field is as wide as a strip of the tabs' tiles and stands still;
    /// the results hang under it, as wide as it, and give way to a smaller window.
    enum Search {
        /// Between the top bar and the field, and between the field and the strips' labels.
        static let top: CGFloat = 14
        static let gap: CGFloat = 28
        static let height: CGFloat = 54
        static var width: CGFloat { Tabs.strip }

        /// The results hang this far under the field, as wide as it, down to the foot of the board's four rows.
        static let drop: CGFloat = 8
        static let results: CGFloat = 582
        /// The results' foot, the list's share of their width, and the clear window left beside the field.
        static let foot: CGFloat = 40
        static let list: CGFloat = 320
        static let margin = Tabs.sides

        /// What the field adds to a board whose strips keep `padding` clear above them.
        static func room(over padding: CGFloat) -> CGFloat { top + height + gap - padding }

        /// The results in the `area` under the top bar, as wide as the field.
        static func results(in area: CGSize) -> CGSize {
            CGSize(width: max(0, min(width, area.width - 2 * margin)), height: max(0, min(results, area.height - 2 * top - height - drop)))
        }

        /// A window kept from before the field grows once to `needed`, from its top edge, whole on its screen; a taller one stays.
        static func frame(from kept: CGRect, needed: CGFloat, in visible: CGRect) -> CGRect {
            guard kept.height < needed else { return kept }
            let height = max(kept.height, min(needed, visible.height))
            return CGRect(x: kept.minX, y: max(kept.maxY - height, visible.minY), width: kept.width, height: height)
        }
    }

    /// The board's own tile size (D311).
    static let boardTileSize = BoardTileSize.large

    /// The window's default size (D49, D310). Computed from the geometry, never typed; the user can still resize.
    static var defaultWindow: CGSize { CGSize(width: Tabs.width, height: Tabs.height) }

    // A sheet (DESIGN.md "Board › Interaction recipes"; the Startup disk sheet's render, D31): 760 pt wide, 85% of the window's height,
    // rising from the bottom edge with its top corners at the strip's radius.
    static let sheetWidth: CGFloat = 760
    static let sheetHeightShare: CGFloat = 0.85
    /// How far below its place a sheet's card starts as it enters (D74): DESIGN.md's largest translate, none under reduced motion.
    static func sheetRise(reduceMotion: Bool) -> CGFloat { reduceMotion ? 0 : Theme.Motion.distance }
    /// Its inside: 20 pt at the sides and the header's top, a grab handle 40 by 4 pt, 10 pt from the top edge.
    static let sheetInset: CGFloat = 20
    static let handleWidth: CGFloat = 40
    static let handleHeight: CGFloat = 4
    static let handleTop: CGFloat = 10
    /// The header's round buttons, the footer's and the close button: 28 pt tall. A popover's own buttons stay 32.
    static let sheetButton: CGFloat = 28
    static let popoverButton: CGFloat = 32
    /// A sheet's scanning bar (D153): as wide as a 3x tile, whose bar it repeats.
    static let sheetScanBar = Width.three.points
    /// A list row: one line, 32 pt tall (D352) and 12 pt inside, its parts 10 pt apart, its tick 14 pt; a button in it 20 pt. Rows stand on each
    /// other as one block (`BoardRows`), and blocks stand 8 pt apart (owner: 52 pt rows showed too few, 28 pt read too small).
    static let sheetRow: CGFloat = 32
    /// A row of a list that never grows, the disk's groups and Scan Everything's tools: 40 pt, its name one step up (D330).
    static let sheetGroupRow: CGFloat = 40
    static let sheetBlockGap: CGFloat = 8
    /// Above and below what stands in a summary card and in a footer.
    static let sheetCard: CGFloat = 10
    static let sheetRowInset: CGFloat = 12
    static let sheetRowSpace: CGFloat = 10
    static let sheetTick: CGFloat = 14
    /// What Changed's columns on the Disk sheet (D345): the bar, then the change and the size now, then Review.
    static let sheetChangeBar: CGFloat = 80
    static let sheetChangeColumn: CGFloat = 72
    static let sheetReviewColumn: CGFloat = 60
    /// Two lines of one block of words: 2 pt apart.
    static let sheetRowLine: CGFloat = 2
    /// A session line in the Agents sheet sits under its repo's name, past the repo row's chevron and folder.
    static let sheetNestedIndent = 2 * (glyph + gap)
    static let swatch: CGFloat = 8
    static let rowButton: CGFloat = 20
    /// The tile that leads an item of the Startup disk sheet, the artwork of an app's icon there (D293, D331), and the box of a disk group's
    /// symbol.
    static let sheetRowMark: CGFloat = 20
    /// A line inside an open row: 28 pt tall (D352).
    static let sheetItemRow: CGFloat = 28
    /// `Show N more`, a group's line and Select all: 26 pt tall.
    static let sheetItemMore: CGFloat = 26
    /// The Smart Clean sheet's groups with nothing to clean (D256): 24 pt lines, a name's column at least 200 pt wide, so the sheet's 760 pt
    /// holds three and a narrow window two.
    static let sheetNameRow: CGFloat = 24
    /// Where the quiet words of a Smart Clean group and of its apps start, from the row's edge (D367): one column down the list.
    static let sheetNoteColumn: CGFloat = 256
    /// Where they start for a group's files and folders, and for what an app that is gone left: their names are longer.
    static let sheetFileNoteColumn: CGFloat = 320
    static let sheetNameColumn: CGFloat = 200
    /// A tool sheet's filter chip (24 pt) and the picture in its rows (18 pt; render "TinySift — Large Files Sheet").
    static let sheetChip: CGFloat = 24
    static let sheetPicture: CGFloat = 18
    /// The picture of a file (D333): wide enough to know a photo or a video by, inside the 32 pt row.
    static let sheetFilePicture = CGSize(width: 30, height: 22)
    /// Find space (D377): the bar that fills to the goal, a card and its picture, and the small bar on the board's Continue.
    enum FindSpace {
        static let bar: CGFloat = 56
        /// The room around the bar's parts and between them, and the corners of both.
        static let barInset: CGFloat = 4, barGap: CGFloat = 3
        static let barRadius: CGFloat = 16
        /// The picture on a part of the bar; a part with no room for it shows none.
        static let mark: CGFloat = 28
        static let goalLine: CGFloat = 3
        /// The goal's line stands out of the bar by this much, at both ends.
        static let goalOut: CGFloat = 5
        /// The goal's words end this far past its line, and never start over the picked size.
        static let goalWords: CGFloat = 20, goalWordsFrom: CGFloat = 200
        static let card: CGFloat = 156
        /// What is safe stands three in a row: `up to 12.34 GB` fits beside the symbol and the tick.
        static let lowCard: CGFloat = 220
        /// A card's picture fills it from edge to edge.
        static let picture: CGFloat = 96
        static let icon: CGFloat = 56
        static let tick: CGFloat = 20
        static let small = CGSize(width: 96, height: 6)
        /// Cards of yours drawn before Show more.
        static let firstCards = 24
    }
    /// The owning app at the corner of a file's picture.
    static let sheetOwnerMark: CGFloat = 8
    /// A tool sheet's state column (Projects: the page's own 130 pt) and its size column, wide enough for the worst scene's
    /// `987.65 GB of 1.08 TB`, so no size pushes its row's state off the column (owner, 2026-12-19; 104 held only `640 MB of 3.2 GB`).
    static let sheetStateColumn: CGFloat = 130
    static let sheetSizeColumn: CGFloat = 124
    /// The app icon over a tool sheet's message (40 pt; render "TinySift — Docker Sheet — Not running").
    static let sheetMessagePicture: CGFloat = 40
    /// The Browsers sheet: a browser's icon on its group line, and the slot an extension row keeps for `Remove in <browser>`.
    static let sheetGroupIcon: CGFloat = 14
    static let sheetExtensionControl: CGFloat = 196
    /// The Login Items sheet's two columns (D364): when an item starts, and the dot and word of what runs.
    static let loginStarts: CGFloat = 96
    static let loginRunning: CGFloat = 68
    /// The Applications sheet's fixed columns (D365): Kind and Last Used, whose 172 pt a row's actions take under the pointer, Size, and
    /// Update, wide enough for `Updating…` with its spinner; the uninstall review's tag column.
    static let appsKind: CGFloat = 84
    static let appsLastUsed: CGFloat = 80
    static let appsSize: CGFloat = 72
    static let appsUpdate: CGFloat = 80
    static let appsTag: CGFloat = 48
    /// The summary's bar: 10 pt tall, its parts 1 pt apart.
    static let sheetBar: CGFloat = 10
    static let sheetBarGap: CGFloat = 1
    /// The Result sheet's rule between two of the run's figures: 24 pt tall, standing on their baseline (render "Sift — Result Sheet").
    static let resultDivider: CGFloat = 24
    /// The Result sheet's disk bar (D297).
    static let resultBar: CGFloat = 8
}
