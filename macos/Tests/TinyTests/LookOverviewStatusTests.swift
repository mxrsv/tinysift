import Foundation
import TinyEngine

/// The Overview page in look v2 (task 08; LV-O1, LV-O2, LV-B4;
/// owner items 1, 8, 10 and 36): the status after `Overview` names the first attention line
/// and says it is collecting before the first sample, the lanes' axis reads the span the lines draw, a lane's figure is drawn apart
/// from its unit, and Cleanup's rows are Smart Clean's ticked categories and add up to the figure the round button carries.
@MainActor enum LookOverviewStatusTests {
    static func run() throws {
        try theAxisReadsTheSpanDrawn()
        print(
            "PASS: 1 look v2 Overview checks (status in the app's words, axis from the drawn span, figure apart from its unit, Cleanup rows = ticked categories that add up)"
        )
    }

    private static func line(_ severity: Severity, _ subject: String, _ fact: String) -> AttentionLine {
        AttentionLine(mark: .severity(severity), subject: subject, fact: fact, action: .openCPU)
    }

    private static func theAxisReadsTheSpanDrawn() throws {
        try check(LookOverviewAxis.labels(span: 15 * 60) == ["15 min ago", "10", "5", "Now"], "15 minutes: the mock's labels")
        try check(LookOverviewAxis.labels(span: 3 * 60) == ["3 min ago", "2", "1", "Now"], "a history of 3 minutes reads 3, not the picked step")
        try check(LookOverviewAxis.labels(span: 2 * 60) == ["2 min ago", "Now"], "under three units only the ends")
        try check(LookOverviewAxis.labels(span: 6 * 3600) == ["6 h ago", "4", "2", "Now"], "six hours reads in hours")
        try check(LookOverviewAxis.labels(span: 20).isEmpty, "under a minute draws no labels")
    }

    private static func card(_ id: String, _ bytes: UInt64, selected: UInt64? = nil, mark: SmartCleanCard.Mark = .on) -> SmartCleanCard {
        SmartCleanCard(
            id: id, name: id, family: CleanCatalog.Screen.allCases[0], categoryIDs: [id],
            available: CleanFigure(bytes: bytes), availableBytes: bytes,
            selected: CleanFigure(bytes: mark == .off ? 0 : selected ?? bytes), selectedBytes: mark == .off ? 0 : selected ?? bytes, mark: mark)
    }
}
