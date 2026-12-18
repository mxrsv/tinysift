import SwiftUI

/// Where a 5-minute series sits in a strip, as points in a unit square: x runs from five minutes before the newest sample (0) to
/// the newest (1), y from 0 to `top` (1). Each unbroken run is its own list, so a gap is never drawn as a line.
enum StripPlot {
    /// The strip's ceiling: a tenth above the peak, and above one core when the strip draws the one-core line.
    static func top(_ series: ResourceSeries, oneCore: Bool) -> Double {
        max(oneCore ? 100 : 0, series.peak ?? 0, 1) * 1.1
    }

    /// How far a zoomed strip pads its range beyond the series' own lowest and highest value, as a share of that range.
    static let zoomPadding = 0.24

    /// The range a strip draws: from 0 to `top` by default; the series' own range, padded, when `zoomed` (RA4: a 3.5 GB app that grew
    /// 400 MB would otherwise draw flat). Additive on 2026-11-07 for RAM (plan R3); the default is unchanged.
    static func bounds(_ series: ResourceSeries, oneCore: Bool, zoomed: Bool) -> (floor: Double, top: Double) {
        guard zoomed, let low = series.measured.min(), let high = series.measured.max() else { return (0, top(series, oneCore: oneCore)) }
        let pad = high > low ? (high - low) * zoomPadding : max(abs(high) * 0.01, 1)
        return (low - pad, high + pad)
    }

    static func runs(_ series: ResourceSeries, top: Double, floor: Double = 0) -> [[CGPoint]] {
        guard let end = series.samples.last?.at, top > floor else { return [] }
        let start = end.addingTimeInterval(-ResourceSeries.window)
        return series.runs.map { run in
            run.compactMap { sample in
                sample.completeValue.map { value in
                    CGPoint(x: max(0, sample.at.timeIntervalSince(start)) / ResourceSeries.window,
                            y: min(1, max(0, (value - floor) / (top - floor))))
                }
            }
        }
        .filter { !$0.isEmpty }
    }
}

/// The last five minutes of one group's CPU or memory (PO2, CP2, RA4): a soft strip, the line in data blue over a faint area, and
/// for CPU a dashed line at one core. Recorded only while the window is visible, so a short strip starts where sampling did.
/// `card` is a suspect card's strip (CP2): the one-core line is named, the part above it takes the warning tone, and the peak is
/// marked and labelled, and it grows with the card. Off by default, so the popover's strip stays as it was.
struct FiveMinuteStrip: View {
    let series: ResourceSeries
    var oneCore = false
    var height: CGFloat = 56
    var card = false
    /// Scale to the series' own range instead of from 0 (RA4).
    var zoomed = false
    /// The left caption: `5 min ago`, or the real stretch while the series is shorter.
    var start = "5 min ago"
    /// A dot on the newest reading (RA4).
    var marksNow = false
    /// `5 min ago` and `now` inside the strip's corners; off where the page sets them under the strip so no line runs under a label (RA4).
    var insideCaptions = true
    /// CPU's or RAM's colour on their pages (CP7, RA8); data blue in the popover.
    @Environment(\.readingHue) private var hue

    /// The room a card's strip keeps at the left for `1 core`, and the size of its peak dot.
    private static var labelRoom: CGFloat { 36 }
    private static var peakDot: CGFloat { 7 }
    private static var labelHeadroom: Double { 1.3 }

    var body: some View {
        let range = StripPlot.bounds(series, oneCore: oneCore, zoomed: zoomed)
        // A card's strip leaves room above its peak for the peak's label.
        let top = range.top * (card ? Self.labelHeadroom : 1)
        let runs = StripPlot.runs(series, top: top, floor: range.floor)
        let level = 100 / top
        ZStack {
            ForEach(runs.indices, id: \.self) { index in
                StripShape(points: runs[index], closed: true).fill(hue.data.opacity(0.14))
                StripShape(points: runs[index], closed: false).stroke(hue.data, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                // Above one core the line turns orange; no wash under it, which turned every hue brown (owner, 2026-11-11).
                if card && oneCore {
                    StripShape(points: runs[index], closed: false).stroke(Theme.warning.lit, style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
                        .clipShape(StripAbove(level: level))
                }
            }
            if oneCore {
                StripRule(level: level).stroke(Theme.Look.hairline, style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
            if card { peak(runs) }
        }
        .padding(.leading, card ? Self.labelRoom : 0)
        // A card's strip takes the room its card leaves, never less than `height`.
        .frame(height: card ? nil : height)
        .frame(minHeight: card ? height : nil, maxHeight: card ? .infinity : nil)
        .background(Theme.Soft.sunk, in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .topLeading) { if card && oneCore { oneCoreLabel(level: level) } }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay { if marksNow, let last = runs.last?.last { NowDot(point: last) } }
        .overlay(alignment: .bottomLeading) { if insideCaptions { caption(start).padding(.leading, card ? Self.labelRoom : 0) } }
        .overlay(alignment: .bottomTrailing) { if insideCaptions { caption("now") } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last 5 minutes" + (series.peak.map { ", peak \(Int($0.rounded())) percent" } ?? ""))
    }

    /// The highest point, a dot with its figure above it (CP2).
    @ViewBuilder private func peak(_ runs: [[CGPoint]]) -> some View {
        if let point = runs.joined().max(by: { $0.y < $1.y }), let value = series.peak {
            GeometryReader { geometry in
                let x = point.x * geometry.size.width, y = (1 - point.y) * geometry.size.height
                Circle().fill(Theme.text).frame(width: Self.peakDot, height: Self.peakDot).position(x: x, y: y)
                Text(verbatim: "\(Int(value.rounded()))%").font(.scaled(.micro, weight: .semibold)).numerals()
                    .foregroundStyle(Theme.text).fixedSize().position(x: min(max(x, 16), geometry.size.width - 16), y: max(y - 12, 6))
            }
            .accessibilityHidden(true)
        }
    }

    private func oneCoreLabel(level: Double) -> some View {
        GeometryReader { geometry in
            Text(verbatim: "1 core").font(.scaled(.micro)).foregroundStyle(Theme.textMuted).lineLimit(1).fixedSize()
                .offset(x: Theme.Space.s2 - 2, y: (1 - min(1, max(0, level))) * geometry.size.height - 6)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func caption(_ text: String) -> some View {
        Text(verbatim: text).font(.scaled(.micro)).foregroundStyle(Theme.textMuted).padding(.horizontal, Theme.Space.s2).padding(.bottom, Theme.Space.s1)
    }
}

/// The part of the strip above a level: where a card tints what is over one core.
private struct StripAbove: Shape {
    let level: Double

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * (1 - min(1, max(0, level)))))
    }
}

/// A run's line, or its area down to the strip's floor, scaled from the unit square.
private struct StripShape: Shape {
    let points: [CGPoint]
    let closed: Bool

    func path(in rect: CGRect) -> Path {
        let scaled = points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.maxY - $0.y * rect.height) }
        return Path { path in
            guard let first = scaled.first, let last = scaled.last else { return }
            path.addLines(scaled)
            if closed {
                path.addLine(to: CGPoint(x: last.x, y: rect.maxY))
                path.addLine(to: CGPoint(x: first.x, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}

/// A level across the strip, `level` of the way up.
private struct StripRule: Shape {
    let level: Double

    func path(in rect: CGRect) -> Path {
        let y = rect.maxY - min(1, max(0, level)) * rect.height
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
    }
}

/// The newest reading, marked on the strip: the mock's 7 pt dot, set back from the right edge so it stays inside.
private struct NowDot: View {
    let point: CGPoint

    var body: some View {
        GeometryReader { geometry in
            Circle().fill(Theme.text).frame(width: 7, height: 7)
                .position(x: geometry.size.width * point.x - 8, y: geometry.size.height * (1 - point.y))
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
