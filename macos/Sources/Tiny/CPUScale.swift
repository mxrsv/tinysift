import Foundation

/// The two scales a CPU figure is read on (UR-C5). The detail panel leads with an app's CPU as a share of one core (`150 % of one
/// core`) and says beside it the same app's share of the whole Mac, which is what the CPU page's table shows. One formatter writes
/// that share, from the rule the table uses (`LookTableRows.macShare`, one decimal), so the panel and the table cannot disagree.
enum CPUScale {
    /// The unit of a figure that is a share of one core.
    static let oneCoreUnit = "% of one core"

    /// An app's share of the whole Mac as the table writes it (`12,5%`); nil when unmeasured or the core count is unknown.
    static func macFigure(cpuPercent: Double?, cores: Int, locale: Locale = .autoupdatingCurrent) -> String? {
        LookTableRows.macShare(cpuPercent, cores: cores).map { ResourceFormat.percent($0, digits: 1, locale: locale) }
    }

    /// The panel's quiet line beside the lead figure (`12,5% of this Mac`); a floor reads `≥`, as the lead figure does. Nothing while the
    /// figure is unavailable.
    static func macLine(cpuPercent: Double?, cores: Int, partial: Bool, locale: Locale = .autoupdatingCurrent) -> String? {
        macFigure(cpuPercent: cpuPercent, cores: cores, locale: locale).map { $0 + (partial ? CleanSizeMark.atLeast.trail : "") + " of this Mac" }
    }
}
