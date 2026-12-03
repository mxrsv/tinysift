import SwiftUI

/// A large bar: an agent's session in its tool's colour, or any other reading in `lane`. The text sits on the track and
/// takes the ink where the fill passes under it. A tap opens what it names, and only then does the chevron appear.
struct LargeSessionBar: View {
    let name: String
    let detail: String
    /// `nil` shows as unavailable, with an empty track.
    let value: String?
    var unit = "%"
    let share: Double?
    var tool: AgentTool?
    var open: (() -> Void)?
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let height: CGFloat = 50
    private static let radius: CGFloat = 11

    private var clamped: CGFloat { CGFloat(min(max(share ?? 0, 0), 1)) }
    private var fill: Color { tool?.tone.fill ?? Theme.Look.data }
    private var ink: Color { tool?.tone.ink ?? Theme.laneInk }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius)
        let bar = ZStack(alignment: .leading) {
            Theme.Look.track
            GeometryReader { Rectangle().fill(fill).frame(width: $0.size.width * clamped) }
            label(Theme.text)
            label(ink).mask(alignment: .leading) { GeometryReader { Rectangle().frame(width: $0.size.width * clamped) } }
            if hovering, open != nil { Theme.Soft.hover }
        }
        .frame(height: Self.height).clipShape(shape)
        .animation(reduceMotion ? nil : Theme.Motion.base, value: clamped)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(detail), \(value.map { $0 + unit + (tool == nil ? "" : " of one core") } ?? "unavailable")")
        if let open { bar.statsActivatable(cornerRadius: Self.radius, action: open) } else { bar }
    }

    private func label(_ color: Color) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.scaled(.body, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                // The tool's logo before its name, in the label's own colour so it reads on the fill and on the track alike.
                HStack(spacing: Theme.Space.s1) {
                    if let tool { ToolLogo(tool: tool, size: 12, tinted: false, brand: true) }
                    Text(detail).font(.scaled(.caption)).lineLimit(1)
                }
                .opacity(0.9)
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value ?? "—").font(Theme.number(.title))
                if value != nil { Text(unit).font(.scaled(.body, weight: .medium)) }
            }
            Image(systemName: "chevron.right").font(.icon(.micro, weight: .semibold)).frame(width: 8)
                .opacity(hovering && open != nil ? 1 : 0)
        }
        .foregroundStyle(color).padding(.leading, Theme.Space.s3).padding(.trailing, 10)
    }
}

/// One cell per core. The popover heats each cell toward data blue and shows no numbers; the window groups Performance
/// and Efficiency, keeps cells neutral below the hot load, and writes each load. Overview's board (`board`) heats each cell like
/// the popover, writes its load at the foot and names the group below. An unread core stays empty track.
struct CoreGrid: View {
    enum Style { case heat, calm, board }
    struct Group: Identifiable {
        var title: String?
        let loads: [Double?]
        var id: String { title ?? "" }
    }

    /// The load at which a calm cell takes the screen's one blue.
    static let hotLoad = 70.0
    /// The top of a board cell the level never reaches, so its figure always sits on the track.
    static let boardFigureRoom: CGFloat = 22
    let groups: [Group]
    var style = Style.calm
    var columns = 4
    var cellHeight: CGFloat = 45
    /// Overview's CPU tile heats its cells toward CPU's hue (OV11); elsewhere toward system Blue.
    @Environment(\.readingHue) private var hue
    private static let gap: CGFloat = 3

    /// The popover's picture: twelve cells, two rows, no words. Cores beyond twelve add rows inside the same height, so the
    /// page never grows with the Mac.
    static func popover(_ loads: [Double?]) -> CoreGrid {
        let rows = max(1, (loads.count + 5) / 6)
        let two = 2 * 38 + gap
        let height = rows <= 2 ? 38 : max(8, (two - CGFloat(rows - 1) * gap) / CGFloat(rows))
        return CoreGrid(groups: [Group(loads: loads)], style: .heat, columns: 6, cellHeight: height)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(groups) { group in
                if style != .board, let title = group.title { Text(title).font(.scaled(.caption)).foregroundStyle(Theme.textMuted) }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.gap), count: columns), spacing: Self.gap) {
                    ForEach(group.loads.indices, id: \.self) { cell(group.loads[$0]) }
                }
                if style == .board, let title = group.title { Text(title).font(.scaled(.micro)).foregroundStyle(Theme.textMuted) }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isImage)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        groups.map { group in
            let loads = group.loads.map { $0.map { "\(Int($0)) percent" } ?? "unavailable" }.joined(separator: ", ")
            return (group.title.map { "\($0): " } ?? "") + loads
        }.joined(separator: "; ")
    }

    /// No animation: a cell changes with every two second totals read.
    private func cell(_ load: Double?) -> some View {
        SwiftUI.Group {
            if style == .board { boardCell(load) } else { RoundedRectangle(cornerRadius: 6).fill(load.map(fill) ?? Theme.Look.track) }
        }
        .frame(height: cellHeight)
            .overlay(alignment: .bottomTrailing) {
                if style == .calm, let load {
                    Text(String(Int(load))).font(.scaled(.micro, weight: .semibold)).numerals()
                        .foregroundStyle(load >= Self.hotLoad ? Theme.hotCoreInk : Theme.text)
                        .padding(.horizontal, 5).padding(.vertical, 3)
                }
            }
    }

    /// Overview's cell (owner, 2026-11-11): a neutral track with the load as a level in the full data colour, and the figure above
    /// it on the track, so neither the colour nor the figure is ever mixed down by a light load.
    private func boardCell(_ load: Double?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        return shape.fill(Theme.Look.track)
            .overlay(alignment: .bottom) {
                GeometryReader { proxy in
                    let room = max(0, proxy.size.height - Self.boardFigureRoom)
                    UnevenRoundedRectangle(bottomLeadingRadius: 6, bottomTrailingRadius: 6).fill(hue.data)
                        .frame(height: room * CGFloat(min(max(load ?? 0, 0), 100)) / 100)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .overlay(alignment: .top) {
                if let load {
                    Text(String(Int(load))).font(.scaled(.micro, weight: .semibold)).numerals().foregroundStyle(Theme.Look.ink2)
                        .padding(.top, 5)
                }
            }
            .clipShape(shape)
    }

    private func fill(_ load: Double) -> Color {
        if style == .calm && load >= Self.hotLoad { return Theme.data }
        let (share, heats) = style == .calm ? (0.06 + load * 0.0034, false) : (0.12 + load * 0.0088, true)
        // `heat` is the popover's grid, which sits on the popover's surface and not on a card.
        let darkTile = style == .heat ? Theme.popoverCellDark : Theme.tileDark
        let tint = hue?.base
        return Color(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let tile = dark ? darkTile : Theme.tileLight
            let heat = tint?.value(dark: dark) ?? Theme.resolved(.systemBlue, in: appearance)
            let target = heats ? heat : (dark ? NSColor(hex: 0xF1F3F5) : NSColor(hex: 0x0A0A0A))
            return Theme.mix(tile, toward: target, share)
        })
    }
}

/// The used-memory bar: Apps, Wired and Compressed over the whole of RAM. The window names each part below it; in the
/// popover the used figure sits elsewhere.
struct RAMBar: View {
    struct Part: Identifiable {
        enum Kind: String { case apps = "Apps", wired = "Wired", compressed = "Compressed" }
        let kind: Kind
        let bytes: Double
        let figure: String
        var id: String { kind.rawValue }

        var color: Color {
            switch kind {
            case .apps: Theme.ramApps
            case .wired: Theme.ramWired
            case .compressed: Theme.ramCompressed
            }
        }
    }

    let parts: [Part]
    /// The Mac's RAM; `nil` draws the bare track.
    let total: Double?
    /// The rest, named without a swatch, because the bar does not draw it: "Cached and free".
    var rest: (name: String, figure: String)?
    var showsLegend = false
    /// Overview's board (OV4) hatches the rest on the bar and gives it a swatch, so the whole of RAM is drawn.
    var hatchesRest = false
    /// RAM's hue and its Wired and Compressed steps (OV11, RA8); the popover keeps the blues of `Part.color`.
    @Environment(\.readingHue) private var hue
    private static let height: CGFloat = 18
    private static let hatchStep: CGFloat = 7

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SegmentBar(parts: total == nil ? [] : parts.map { (color: color($0), value: $0.bytes) }, total: total, height: Self.height,
                       cornerRadius: 6, track: Theme.Look.track)
                .overlay { if hatchesRest { restHatch } }
            if showsLegend {
                HStack(spacing: 18) {
                    ForEach(parts) { part in
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: Theme.Radius.swatch).fill(color(part)).frame(width: 8, height: 8)
                            legend(part.kind.rawValue, part.figure)
                        }
                    }
                    if let rest {
                        HStack(spacing: 5) {
                            if hatchesRest { RoundedRectangle(cornerRadius: Theme.Radius.swatch).fill(Theme.Look.track).frame(width: 8, height: 8) }
                            legend(rest.name, rest.figure)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(spoken)
    }

    private func color(_ part: Part) -> Color {
        guard let hue else { return part.color }
        switch part.kind {
        case .apps: return hue.color
        case .wired: return hue.laneColor
        case .compressed: return hue.bandColor
        }
    }

    /// Stripes over the part of the track no part reaches.
    private var restHatch: some View {
        GeometryReader { geometry in
            let sum = parts.reduce(0) { $0 + $1.bytes }
            let used = total.flatMap { $0 > 0 ? min(1, sum / $0) : nil } ?? 1
            DiagonalHatch(color: Theme.Look.hairline, lineWidth: 1.5, step: Self.hatchStep)
                .frame(width: geometry.size.width * (1 - used)).offset(x: geometry.size.width * used)
        }
    }

    private func legend(_ name: String, _ figure: String) -> some View {
        HStack(spacing: Theme.Space.s1) {
            Text(name).foregroundStyle(Theme.Look.ink2)
            Text(figure).fontWeight(.semibold).numerals().foregroundStyle(Theme.text)
        }
        .font(.scaled(.caption)).lineLimit(1)
    }

    private var spoken: String {
        let named = parts.map { "\($0.kind.rawValue) \($0.figure)" } + (rest.map { ["\($0.name) \($0.figure)"] } ?? [])
        return "Memory: " + named.joined(separator: ", ")
    }
}

/// One rail item: the page's sidebar symbol over its short name, and a corner mark for the page's state (menu bar v2 FR2,
/// FR4). The value is not drawn; VoiceOver reads the name and the value. No tooltip: the name is already on screen.
struct StatsRailItem: View {
    /// What VoiceOver calls it ("Memory pressure" for RAM, whose value is the pressure).
    let name: String
    /// The short name under the symbol.
    let label: String
    let value: String
    let symbol: String
    var selected = false
    var mark: PopoverRailMark?
    let choose: () -> Void
    @State private var hovering = false
    private static let radius: CGFloat = 9
    private static let height: CGFloat = 46

    private var ink: Color { selected ? Theme.Look.dataLight : Theme.text }
    private var labelColor: Color { selected ? Theme.Look.dataLight : hovering ? Theme.text : Theme.Look.ink2 }
    private var face: Color { selected ? Theme.Look.pickNav : hovering ? Theme.Selection.hover : .clear }

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.icon(.medium)).frame(width: 18, height: 18)
                .foregroundStyle(ink)
                .overlay(alignment: .topTrailing) { corner.offset(x: 7, y: -4) }
            Text(label).font(.scaled(.micro, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(labelColor)
        }
        .frame(maxWidth: .infinity).frame(height: Self.height)
        .background(face, in: RoundedRectangle(cornerRadius: Self.radius))
        .animation(Theme.Motion.quick, value: hovering)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .statsActivatable(cornerRadius: Self.radius, action: choose)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var corner: some View {
        switch mark {
        case .fine?: Circle().fill(Theme.normal.lit).frame(width: 6, height: 6)
        case .warning?: Image(systemName: "exclamationmark.triangle").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.warning.text)
        case .critical?: StatsGlyphView(glyph: .warning, size: 11).foregroundStyle(Theme.critical.text)
        case .scanning?: SidebarRunningMark()
        case nil: EmptyView()
        }
    }

    private var spoken: String {
        let reading = value == PopoverReadings.unavailable ? "unavailable" : value
        return "\(name), \(reading)" + (mark == .critical ? ", critical" : mark == .warning ? ", warning" : mark == .scanning ? ", scanning" : "")
    }
}
