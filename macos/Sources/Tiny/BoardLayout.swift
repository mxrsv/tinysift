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
    /// The steps the line under a value tries, until one fits.
    var captionSteps: [TypeScale.Step] { self == .large ? [.body, .caption, .micro] : [.micro] }
    /// The step of words that take two lines there (`Docker isn’t on this Mac`).
    var wrappedStep: TypeScale.Step { self == .large ? .caption : .micro }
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
    /// The top bar's leading room for the window's close, minimise and zoom buttons.
    static let windowButtons: CGFloat = 84
    /// The close button's leading edge once the three stand on the top bar's middle (D262, `MainWindowButtons`).
    static let windowButtonInset: CGFloat = 19
    /// A tile's inset: the board's 10 pt unit at the top and bottom, 8 pt at the sides (84 pt of room in a 1x tile).
    static let tileInset: CGFloat = 10
    static let tileSideInset: CGFloat = 8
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
    /// A door's app icon (D251): the large symbol's box, as the 14 pt glyph box holds an app's icon beside a small symbol (D228).
    static let doorIcon: CGFloat = 24
    /// Smart Clean's round arrow.
    static let goButton: CGFloat = 40

    /// Where the round button stands on a tile of `size`: the trailing bottom corner, inside the tile's insets; on a tile two rows high the
    /// end of the figure's row (D350). While Smart Clean runs, a
    /// click here is Stop and the rest of the tile takes none (D265).
    static func buttonFrame(in size: CGSize) -> CGRect {
        let tall = size.height > tileHeight + 1
        let x = size.width - (tall ? tallInset : tileSideInset) - goButton
        let y = tall ? tallInset + tallHeader + tallHeaderGap + (tallFigure - goButton) / 2 : size.height - tileInset - goButton
        return CGRect(x: x, y: y, width: goButton, height: goButton)
    }

    /// A tile two rows high (D350): one inset on every side; the context row, the figure's row and its one caption from the top, each at a
    /// fixed height, so every large tile keeps one rhythm; then its chart, its rows or its app icons along the foot.
    static let tallInset: CGFloat = 12
    static let tallHeader: CGFloat = 16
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
    static func captionDescent(_ size: BoardTileSize) -> CGFloat {
        let font = size == .large ? NSFont.systemFont(ofSize: TypeScale.size(.body)) : NSFont.systemFont(ofSize: TypeScale.size(.micro))
        return -font.descender * size.scale
    }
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
        static var trayRoom: CGFloat { stripRoom ?? Width.four.points + gap + Width.two.points }
    }

    /// The CPU and Memory popovers (D27, the Stitch renders): 360 pt wide, a 16 pt inset and 12 pt between parts (`Theme.Space`), the
    /// header's 16 pt glyph and 28 pt close button, a 56 pt line chart, Memory's 8 pt bar with 8 pt legend swatches, 32 pt rows with
    /// 16 pt icons. In a scene the popover sits 12 pt under its tile, its arrow 14 pt square.
    enum Popover {
        static let width: CGFloat = 360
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

    /// A tile's width class (D9), and Smart Clean's own on the board (D295).
    enum Width: Equatable, Sendable {
        case one, two, three, four
        /// 2x and what a pair of strips takes between its tiles beyond a gap, so CLEAN alone in its row is as wide as the pairs.
        case wide

        /// 100, 210, 320, 430: `n` units and the `n − 1` gaps between them; 240 for `wide`.
        var points: CGFloat {
            switch self {
            case .one: Self.spanning(1)
            case .two: Self.spanning(2)
            case .three: Self.spanning(3)
            case .four: Self.spanning(4)
            case .wide: Self.spanning(2) + BoardLayout.stripGap + 2 * BoardLayout.stripPadding - BoardLayout.gap
            }
        }

        private static func spanning(_ units: CGFloat) -> CGFloat { units * BoardLayout.unit + (units - 1) * BoardLayout.gap }
    }

    /// A strip hugs its tiles (D10): their widths, the gaps between them and its padding on both sides.
    static func stripWidth(_ tiles: [Width]) -> CGFloat {
        guard !tiles.isEmpty else { return 2 * stripPadding }
        return tiles.reduce(0) { $0 + $1.points } + CGFloat(tiles.count - 1) * gap + 2 * stripPadding
    }

    /// How much wider a strip's line of tiles may be before the next tile goes under it: four units with the tabs, the widest
    /// a strip gets there (D310); nil on the one board, whose strips never wrap.
    static var stripRoom: CGFloat? { BoardTabsSwitch.isOn ? Width.four.points : nil }

    /// Where a strip's tiles stand: `gap` apart on a line, a new line where the next would pass `room` (nil: one line). `size` enlarges it all.
    static func tileFrames(_ widths: [CGFloat], room: CGFloat?, size: BoardTileSize = .standard) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0
        return widths.map { width in
            if x > 0, let room, x + width > room {
                x = 0
                y += tileHeight + gap
            }
            defer { x += width + gap }
            return CGRect(x: x * size.scale, y: y * size.scale, width: width * size.scale, height: tileHeight * size.scale)
        }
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

    /// The empty room on each side of the widest row in the window's default size (D49).
    static let windowMargin: CGFloat = 40

    /// Each strip's tiles with every page listed, Claude's and Codex's limits and a session (D258, D295): the three rows are 810 pt each.
    static let storageTiles: [Width] = [.three, .one]
    static let systemTiles: [Width] = [.one, .one]
    static let agentTiles: [Width] = [.two, .two, .one]
    /// CLEAN's for the pages a build lists: Smart Clean, then the tools.
    static func cleanTiles(listed: [AppState.Screen]) -> [Width] {
        [smartCleanWidth] + toolScreens.filter(listed.contains).map { toolWidth(for: $0, listed: listed) }
    }

    /// The screens with a scan of their own in display order, and each one's width class: 1x, and Projects 2x where Docker's page is not
    /// listed, so CLEAN fills its row either way (D295).
    static let toolScreens: [AppState.Screen] = [.projects, .largeFiles, .duplicates, .docker, .browsers]
    /// With the tabs Projects is 2x beside Smart Clean, and Large Files takes Docker's room in TOOLS (D310).
    static func toolWidth(for screen: AppState.Screen, listed: [AppState.Screen]) -> Width {
        if BoardTabsSwitch.isOn { return screen == .projects || screen == .largeFiles && !listed.contains(.docker) ? .two : .one }
        return screen == .projects && !listed.contains(.docker) ? .two : .one
    }

    static var smartCleanWidth: Width { BoardTabsSwitch.isOn ? .two : .wide }

    /// APPS's two.
    static let appTiles: [Width] = [.two, .one]

    /// Two strips side by side; a strip with no tiles takes no room.
    static func rowWidth(_ strips: [[Width]]) -> CGFloat {
        let shown = strips.filter { !$0.isEmpty }.map(stripWidth)
        return shown.reduce(0, +) + CGFloat(max(shown.count - 1, 0)) * stripGap
    }

    /// The widest of the board's three rows: 810 pt with every page listed.
    static func widestRow(listed: [AppState.Screen]) -> CGFloat {
        max(rowWidth([storageTiles, appTiles]), rowWidth([cleanTiles(listed: listed)]), rowWidth([systemTiles, agentTiles]))
    }

    /// The room a tile's label has on one line: the tile's width inside its insets, after the glyph and its gap (64 pt in a 1x tile).
    static func labelRoom(_ width: Width) -> CGFloat { width.points - 2 * tileSideInset - glyph - glyphGap }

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

    /// The room a tile's value has: the tile's width inside its insets (84 pt in a 1x tile).
    static func valueRoom(_ width: Width) -> CGFloat { width.points - 2 * tileSideInset }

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
        /// A sheet keeps its whole 760 pt and its inset on both sides; the strips, 562.5 pt, stand in the middle.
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
        static var width: CGFloat { stripWidth([.four]) * BoardTileSize.large.scale }

        /// The results hang this far under the field, as wide as it, down to the foot of the board's four rows.
        static let drop: CGFloat = 8
        static let results: CGFloat = 582
        /// The results' foot, the list's share of their width, and the clear window left beside the field.
        static let foot: CGFloat = 40
        static let list: CGFloat = 320
        static let margin: CGFloat = 24

        /// What the field adds to a board whose strips keep `padding` clear above them; nothing while the switch is off.
        static func room(over padding: CGFloat) -> CGFloat { SearchCommandsSwitch.isOn ? top + height + gap - padding : 0 }

        /// The results in the `area` under the top bar.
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

    /// The board's own tile size: a quarter larger with the tabs (D311).
    static var boardTileSize: BoardTileSize { BoardTabsSwitch.isOn ? .large : .standard }
    /// The clear room around the strips, inside the scroll.
    static var boardPadding: CGFloat { BoardTabsSwitch.isOn ? Tabs.margin : stripGap }

    /// `BoardRowLayout`'s arithmetic: where strips of `sizes` go in `width` (nil: as much as they
    /// like), and the row's own size. Stacked strips are centred.
    static func rowFrames(_ sizes: [CGSize], width: CGFloat?) -> (frames: [CGRect], size: CGSize) {
        let shown = sizes.filter { $0.width > 0 && $0.height > 0 }
        guard !shown.isEmpty else { return (sizes.map { CGRect(origin: .zero, size: $0) }, .zero) }
        let gaps = CGFloat(shown.count - 1) * stripGap
        let across = shown.reduce(0) { $0 + $1.width } + gaps
        let beside = across <= width ?? .infinity
        let widest = shown.map(\.width).max() ?? 0
        var at: CGFloat = 0
        let frames = sizes.map { size -> CGRect in
            guard size.width > 0, size.height > 0 else { return CGRect(origin: .zero, size: size) }
            defer { at += (beside ? size.width : size.height) + stripGap }
            return CGRect(origin: beside ? CGPoint(x: at, y: 0) : CGPoint(x: (widest - size.width) / 2, y: at), size: size)
        }
        return (frames, beside ? CGSize(width: across, height: shown.map(\.height).max() ?? 0)
            : CGSize(width: widest, height: shown.reduce(0) { $0 + $1.height } + gaps))
    }

    /// Where the board's rows start in `room` (nil: at its top): in the middle of a taller window, by the rows alone, so the HIDDEN tray
    /// opening under them in Edit Board never moves them (D258, D262).
    static func boardTop(rows: CGFloat, room: CGFloat?) -> CGFloat {
        room.map { max(0, (($0 - rows) / 2).rounded()) } ?? 0
    }

    /// The rows the window has room for. The board itself takes three; the fourth's room is for the sheets, which take 85% of the
    /// window's height (D258).
    static let windowRows = 4

    /// The window's default size (D49, D258): the widest row and 40 pt each side, never under the window's own minimum width, by
    /// `windowRows` rows' height. Computed from the geometry, never typed; the user can still resize.
    static func defaultWindow(listed: [AppState.Screen]) -> CGSize {
        if BoardTabsSwitch.isOn { return CGSize(width: Tabs.width, height: Tabs.height) }
        return CGSize(width: max(widestRow(listed: listed) + 2 * windowMargin, WindowLayout.minimumWidth), height: height(rows: windowRows))
    }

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
    static let sheetNameColumn: CGFloat = 200
    /// A tool sheet's filter chip (24 pt) and the picture in its rows (18 pt; render "TinySift — Large Files Sheet").
    static let sheetChip: CGFloat = 24
    static let sheetPicture: CGFloat = 18
    /// The picture of a file (D333): wide enough to know a photo or a video by, inside the 32 pt row.
    static let sheetFilePicture = CGSize(width: 30, height: 22)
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
    /// The Applications sheet's fixed columns (render "TinySift — Applications Sheet"): Kind, Last Used, Size, and the slot its row
    /// actions keep whether they show or not; the uninstall review's tag column.
    static let appsKind: CGFloat = 84
    static let appsLastUsed: CGFloat = 58
    static let appsSize: CGFloat = 72
    static let appsActions: CGFloat = 128
    static let appsTag: CGFloat = 48
    /// The summary's bar: 10 pt tall, its parts 1 pt apart.
    static let sheetBar: CGFloat = 10
    static let sheetBarGap: CGFloat = 1
    /// The Result sheet's rule between two of the run's figures: 24 pt tall, standing on their baseline (render "Sift — Result Sheet").
    static let resultDivider: CGFloat = 24
}
