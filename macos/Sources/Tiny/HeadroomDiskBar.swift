import AppKit
import SwiftUI

private func figure(_ bytes: Int64) -> CleanFigure { CleanFigure(bytes: UInt64(max(0, bytes))) }

/// The bar and its marks. After Clean sits at the left edge of what the round button deletes, Free now at the right edge of the
/// used space, After emptying the Trash (only when part goes there) at the left edge of the Trash-bound part. All on one row: a mark
/// that would leave the bar or touch another is dropped, never stacked (`HeadroomMarks.fit`).
///
/// After a run (SM5) pass `freed`: the startup disk after the run on its real scale, with the freed part at the start of the free
/// space (data, so each screen's share in its own tone at the dimmed strength, VX1; one neutral fill when no screen is known; the
/// whole part in one neutral outline), and one mark, Free now, where used space ends.
struct HeadroomDiskBar: View {
    let reading: HeadroomReading
    var height: CGFloat = 54
    var freed: [(screen: CleanCatalog.Screen?, bytes: Int64)]?
    var showsMarks = true

    /// Smart Clean and its done view: the mock's thin bar, 8 pt with a 4 pt radius.
    static let thinHeight: CGFloat = 8
    private static let markRow: CGFloat = 22
    private static let markFont = NSFont.systemFont(ofSize: TypeScale.size(.caption))
    private static let markPadding: CGFloat = 7

    init(reading: HeadroomReading, height: CGFloat = 54, freed: [(screen: CleanCatalog.Screen?, bytes: Int64)]? = nil, showsMarks: Bool = true) {
        self.reading = reading
        self.height = height
        self.freed = freed
        self.showsMarks = showsMarks
    }

    var body: some View {
        let usedBytes = reading.segments.filter { $0.kind != .free }.reduce(Int64(0)) { $0 + $1.bytes }
        let total = Double(max(reading.capacity, reading.segments.reduce(0) { $0 + $1.bytes }, 1))
        let radius = height <= Self.thinHeight * 2 ? height / 2 : height / 4.5
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    ForEach(Array(reading.segments.enumerated()), id: \.offset) { _, segment in
                        if segment.kind == .free, let freed {
                            freedPart(freed, width: proxy.size.width, total: total)
                        } else {
                            fill(segment).frame(width: proxy.size.width * Double(segment.bytes) / total)
                        }
                    }
                }
                .frame(width: proxy.size.width, alignment: .leading)
            }
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.Hairline.border) }
            .stageAnimation(Theme.Motion.slow, value: reading)
            if showsMarks {
                GeometryReader { proxy in
                    let at = { (free: Int64) in proxy.size.width * Double(max(0, reading.capacity - free)) / total }
                    let wanted: [(text: String, x: Double, leftwards: Bool)] = freed == nil
                        ? [("After Clean", at(reading.freeAfterClean), true), ("Free now", at(reading.freeNow), false)]
                            + (reading.freeAfterEmptyingTrash.map { [("After emptying the Trash", at($0), true)] } ?? [])
                        : [("Free now", proxy.size.width * Double(usedBytes) / total, false)]
                    let placed = HeadroomMarks.fit(wanted.map { HeadroomMarks.Mark(id: $0.text, x: $0.x, width: Self.labelWidth($0.text), leftwards: $0.leftwards) },
                                                   in: proxy.size.width)
                    ZStack(alignment: .topLeading) {
                        ForEach(placed, id: \.id) { mark in
                            self.mark(mark.id, at: wanted.first { $0.text == mark.id }?.x ?? 0, leftwards: mark.leftwards)
                        }
                    }
                    .stageAnimation(Theme.Motion.slow, value: reading)
                }
                .frame(height: Self.markRow)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder private func freedPart(_ parts: [(screen: CleanCatalog.Screen?, bytes: Int64)], width: CGFloat, total: Double) -> some View {
        if !parts.isEmpty {
            HStack(spacing: 0) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    Rectangle().fill(part.screen.map { Theme.cleanTone($0, .own) } ?? Theme.text.opacity(0.14))
                        .frame(width: width * Double(part.bytes) / total)
                }
            }
            .overlay { Rectangle().strokeBorder(Theme.outline, lineWidth: 1) }
        }
    }

    @ViewBuilder private func fill(_ segment: HeadroomSegment) -> some View {
        switch segment.kind {
        case .otherUsed: Rectangle().fill(Theme.mark.opacity(0.28))
        case .free: Color.clear
        case .ownCleanOnly: Rectangle().fill(tone(segment, .own))
        case .roundButton: Rectangle().fill(tone(segment, .full))
        // Still used after Clean: the dimmed tone inside a full-tone outline, so it reads as pending, not as freed.
        case .roundButtonToTrash: Rectangle().fill(tone(segment, .own)).overlay { Rectangle().strokeBorder(tone(segment, .full), lineWidth: 1.5) }
        }
    }

    private func tone(_ segment: HeadroomSegment, _ strength: CleanToneStrength) -> Color {
        segment.screen.map { Theme.cleanTone($0, strength) } ?? Theme.textMuted
    }

    /// What a label takes on the row, measured in the font it is drawn in.
    private static func labelWidth(_ text: String) -> Double {
        ceil((text as NSString).size(withAttributes: [.font: markFont]).width) + markPadding * 2 + 1
    }

    /// A label with a one-point edge on the boundary: to the left of it (After Clean) or to the right (Free now).
    private func mark(_ text: String, at x: Double, leftwards: Bool) -> some View {
        Text(text).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).lineLimit(1).fixedSize()
            .padding(.horizontal, Self.markPadding)
            .frame(height: Self.markRow)
            .overlay(alignment: leftwards ? .trailing : .leading) { Rectangle().fill(Theme.textMuted).frame(width: 1) }
            .frame(width: leftwards ? max(x, 0) : nil, alignment: .trailing)
            .padding(.leading, leftwards ? 0 : max(x, 0))
    }

    private var spoken: String {
        if freed != nil { return "\(figure(reading.freeNow).spoken) free now" }
        var text = "\(figure(reading.freeNow).spoken) free now, \(figure(reading.freeAfterClean).spoken) after Clean"
        if let afterTrash = reading.freeAfterEmptyingTrash { text += ", \(figure(afterTrash).spoken) after emptying the Trash" }
        return text
    }
}
