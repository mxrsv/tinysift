import SwiftUI

// The Monitor tab's marks (spec 2026-12-13-widget-board, D362; DESIGN.md "Board › Monitor in grains").
//
// Public API
//   GrainChart(line:tone:pitch:)   a reading over time, one drawing that stands still until its line changes
//   PickedGrainChart(line:tone:pitch:picked:pick:)   the same, and a press picks a moment
//   GrainDotRow(dots:tone:)        a count in dots
//   GrainBar(share:tone:)          a share in one thin solid bar

/// The grains of a whole chart are filled as four paths in one drawing, so SwiftUI holds one view, not hundreds; `.equatable()` at the call
/// keeps it from drawing again while the line is the same.
struct GrainChart: View, Equatable {
    let line: LookLine
    let tone: GrainTone
    let pitch: CGFloat
    /// The columns hang from the top: the second line of a chart, under the first one's floor.
    var hangs = false

    var body: some View {
        Canvas { context, size in
            let grid = GrainGrid(size: size, pitch: pitch)
            let field = GrainField(line: line, columns: grid.columns, rows: grid.rows)
            var shades = [Path](repeating: Path(), count: GrainField.shades)
            for (column, height) in field.heights.enumerated() {
                guard let height else { continue }
                for row in 0..<height {
                    shades[field.shade(row: row, height: height)].addEllipse(in: grid.frame(column: column, row: row, hangs: hangs))
                }
            }
            for (path, opacity) in zip(shades, Theme.Look.Board.Grain.shades) { context.fill(path, with: .color(tone.color.opacity(opacity))) }
            var loose = Path()
            for grain in field.loose { loose.addEllipse(in: grid.frame(column: grain.column, row: grain.row, hangs: hangs)) }
            context.fill(loose, with: .color(tone.color.opacity(Theme.Look.Board.Grain.loose)))
        }
        .accessibilityHidden(true)
    }
}

/// A chart whose moments can be picked by a press or a drag: the picked column stands on a light band (D372). The popover offers the same by
/// keyboard and to VoiceOver with a link, as a press on a picture is neither's.
struct PickedGrainChart: View {
    let line: LookLine
    let tone: GrainTone
    let pitch: CGFloat
    /// Where the picked moment stands, 0 to 1.
    let picked: Double?
    let pick: (Date?) -> Void

    var body: some View {
        GeometryReader { geometry in
            let grid = GrainGrid(size: geometry.size, pitch: pitch)
            ZStack(alignment: .topLeading) {
                if let picked, grid.columns > 1 {
                    let width = pitch * BoardLayout.Grain.pickedColumns
                    let column = min(max(Int(picked * Double(grid.columns)), 0), grid.columns - 1)
                    let middle = grid.frame(column: column, row: 0).midX
                    RoundedRectangle(cornerRadius: width / 2, style: .continuous).fill(Theme.Look.Board.Grain.raisedHover)
                        .frame(width: width, height: geometry.size.height)
                        .offset(x: min(max(middle - width / 2, 0), geometry.size.width - width))
                }
                GrainChart(line: line, tone: tone, pitch: pitch).equatable()
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                guard geometry.size.width > 0, let point = line.picked(at: value.location.x / geometry.size.width, columns: grid.columns) else { return }
                pick(point.at)
            })
        }
        .handCursor()
        .help("Click a moment to see its apps")
    }
}

struct GrainDotRow: View {
    let dots: GrainDots
    let tone: GrainTone
    var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: BoardLayout.Grain.dotGap * scale) {
            ForEach(0..<dots.shown, id: \.self) { index in
                Circle().fill(index < dots.lit ? tone.color : Theme.Look.Board.Grain.track)
                    .frame(width: BoardLayout.Grain.dot * scale, height: BoardLayout.Grain.dot * scale)
            }
            if let more = dots.more {
                Text(more).font(.scaled(.micro, by: scale)).numerals().foregroundStyle(Theme.Look.Board.caption).fixedSize()
            }
        }
        .accessibilityHidden(true)
    }
}

struct GrainBar: View {
    let share: Double
    let tone: GrainTone
    var scale: CGFloat = 1

    var body: some View {
        let bar = BoardLayout.bar * scale
        GeometryReader { geometry in
            Capsule().fill(Theme.Look.Board.Grain.track)
                .overlay(alignment: .leading) {
                    // A share above zero keeps a round dot, as the green bar's smallest part does.
                    if share > 0 { Capsule().fill(tone.color).frame(width: max(geometry.size.width * min(share, 1), bar)) }
                }
        }
        .frame(height: bar)
        .accessibilityHidden(true)
    }
}

extension GrainTone {
    var color: Color {
        switch self {
        case .cpu: Theme.Look.Board.Grain.cpu
        case .memory: Theme.Look.Board.Grain.memory
        case .battery: Theme.Look.Board.Grain.battery
        case .network: Theme.Look.Board.Grain.network
        case .heat: Theme.Look.Board.Grain.heat
        case .ports: Theme.Look.Board.Grain.ports
        case .plain: Theme.Look.Board.value
        case .warning: Theme.Look.Board.Grain.warning
        case .quiet: Theme.Look.Board.caption
        }
    }
}

extension View {
    /// A Monitor popover's surface: one solid sheet with nothing boxed on it.
    func monitorPopoverSurface() -> some View {
        background(Theme.Look.Board.Grain.popover)
    }
}
