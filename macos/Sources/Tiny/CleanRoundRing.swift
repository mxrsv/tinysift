import Foundation

/// The ring of the round button when its face reads Clean (RD2, RD9): one arc per
/// card screen, as long as what the round button removes on that screen. Pure geometry in degrees clockwise from the top; the view
/// shortens an arc as its screen's items are processed and draws the gap between arcs.
enum CleanRoundRing {
    /// Hues the palette holds (`Theme.cleanHueHex`). A screen past the fifth has none and joins the Other arc.
    static let hueSlots = 5
    /// An arc shorter than this is drawn at this length; no figure follows it (RD2).
    static let minimumSweep = 8.0

    /// What one screen puts on the ring. `id` is the screen's raw value, or anything else for a synthetic screen.
    struct Source: Equatable {
        let id: String
        let bytes: UInt64
        /// Nil when the screen has no hue of its own.
        let hue: Int?
    }

    struct Arc: Equatable {
        /// The screens it stands for: one, or every hueless screen for the grey Other arc.
        let ids: [String]
        let hue: Int?
        let bytes: UInt64
        let start: Double
        let sweep: Double

        var isOther: Bool { hue == nil }
    }

    /// Screens in catalogue order, then the grey Other arc for the screens with no hue. A screen with nothing to remove has no arc,
    /// so Files & Trash, which the round button seldom touches, never shows a sliver.
    static func arcs(_ sources: [Source]) -> [Arc] {
        var groups: [(ids: [String], hue: Int?, bytes: UInt64)] = []
        var other: (ids: [String], bytes: UInt64) = ([], 0)
        for source in sources where source.bytes > 0 {
            if let hue = source.hue, (0..<hueSlots).contains(hue) {
                groups.append(([source.id], hue, source.bytes))
            } else {
                other = (other.ids + [source.id], other.bytes.addingReportingOverflow(source.bytes).partialValue)
            }
        }
        if !other.ids.isEmpty { groups.append((other.ids, nil, other.bytes)) }
        let sweeps = sweeps(of: groups.map(\.bytes))
        var start = 0.0
        return zip(groups, sweeps).map { group, sweep in
            defer { start += sweep }
            return Arc(ids: group.ids, hue: group.hue, bytes: group.bytes, start: start, sweep: sweep)
        }
    }

    /// Proportional to the bytes, the short ones raised to the minimum and the others scaled down so the ring still closes at 360.
    private static func sweeps(of bytes: [UInt64]) -> [Double] {
        let total = bytes.reduce(0.0) { $0 + Double($1) }
        guard total > 0 else { return [] }
        var raised = Set<Int>()
        var sweeps = bytes.map { Double($0) / total * 360 }
        // Scaling the rest down can push another arc under the minimum; each pass raises at least one more, so this ends.
        while true {
            let fixed = Double(raised.count) * minimumSweep
            let freeTotal = bytes.indices.filter { !raised.contains($0) }.reduce(0.0) { $0 + Double(bytes[$1]) }
            guard freeTotal > 0 else { break }
            sweeps = bytes.indices.map { raised.contains($0) ? minimumSweep : Double(bytes[$0]) / freeTotal * (360 - fixed) }
            let short = bytes.indices.filter { !raised.contains($0) && sweeps[$0] < minimumSweep }
            if short.isEmpty { break }
            raised.formUnion(short)
        }
        // One arc is the whole ring, whatever the minimum says.
        return sweeps.count == 1 ? [360] : sweeps
    }

    /// The arcs of the card screens from each screen's round-button bytes (CS2).
    static func arcs(roundBytes: [CleanCatalog.Screen: UInt64]) -> [Arc] {
        arcs(CleanCatalog.Screen.allCases.map { Source(id: $0.rawValue, bytes: roundBytes[$0] ?? 0, hue: $0.hueSlot) })
    }
}
