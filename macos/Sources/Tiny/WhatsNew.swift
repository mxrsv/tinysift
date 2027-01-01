import Foundation
import Observation

// What the newest release brought (spec 2026-12-13-widget-board, D369): a quiet `New in 0.17.8` beside the app's name after an update, whose
// panel opens each new thing. Logic only; the label and the panel are `WhatsNewView.swift`'s.
//
// Public API
//   WhatsNewRelease.latest        the newest release with something to show, written by hand with that release
//   WhatsNewFit                   the label's words in a window of some width
//   WhatsNew                      whether its label still stands
//   AppState.openWhatsNew(_:)     a row's place

/// A release's new things, at most `limit` of them. A release with only fixes writes none, so its update shows nothing of its own.
struct WhatsNewRelease: Equatable, Sendable {
    static let limit = 3
    let version: String
    let items: [WhatsNewItem]

    var title: String { "New in \(version)" }
}

struct WhatsNewItem: Identifiable, Equatable, Sendable {
    /// Where the row goes: the feature itself, never a page about it.
    enum Place: Equatable, Sendable {
        case page(BoardPage)
        /// A section, and the title of its row to mark.
        case settings(SettingsSection, row: String)
        case applications
    }

    let symbol: String
    let title: String
    let caption: String
    let place: Place

    var id: String { title }
}

extension WhatsNewRelease {
    /// Replace it with each release that adds something to see, and leave it alone for one with only fixes: whoever skipped a version still
    /// gets the last one's (docs/operations/release.md). Read again each time, since a row goes with its feature's switch.
    static var latest: WhatsNewRelease? {
        var items = [
            WhatsNewItem(symbol: "internaldrive", title: "Hear when space runs low", caption: "Pick a level. Off until you do",
                         place: .settings(.clean, row: LowSpaceCopy.title)),
            WhatsNewItem(symbol: "square.grid.2x2", title: "Updates in one column", caption: "See what is due at a glance", place: .applications),
        ]
        if MonitorGrainsSwitch.isOn {
            items.insert(WhatsNewItem(symbol: "gauge.with.dots.needle.33percent", title: "Open any Monitor tile",
                                      caption: "Battery, Ports, Heat and the rest", place: .page(.monitor)), at: 0)
        }
        return items.isEmpty ? nil : WhatsNewRelease(version: "0.17.8", items: items)
    }
}

/// How much of the label the top bar has room for.
enum WhatsNewFit: Equatable, Sendable {
    case title, short, symbol

    init(window width: CGFloat) {
        self = width >= BoardLayout.whatsNewTitleRoom ? .title : width >= BoardLayout.whatsNewShortRoom ? .short : .symbol
    }

    func words(_ release: WhatsNewRelease) -> String? {
        switch self {
        case .title: release.title
        case .short: "New"
        case .symbol: nil
        }
    }
}

/// Whether the label stands: until its panel is closed once. What is kept is the version put away, not the one that ran, so an update that
/// skips a version, or brings only fixes before the panel was opened, loses nothing.
@MainActor @Observable final class WhatsNew {
    nonisolated static let seenKey = "whatsNewSeen"

    private var seen: String?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let latest: () -> WhatsNewRelease?

    init(defaults: UserDefaults, latest: @escaping () -> WhatsNewRelease? = { .latest }) {
        self.defaults = defaults
        self.latest = latest
        seen = defaults.string(forKey: Self.seenKey)
    }

    /// What Settings › Updates always offers.
    var release: WhatsNewRelease? { latest() }

    /// What the top bar's label says; nil once it was put away.
    var labelled: WhatsNewRelease? { release.flatMap { $0.version == seen ? nil : $0 } }

    /// The panel was closed, or the app was just installed: to a newcomer everything is new.
    func putAway() {
        guard let version = release?.version, version != seen else { return }
        seen = version
        defaults.set(version, forKey: Self.seenKey)
    }
}

extension AppState {
    /// A row of the panel: the feature comes up in front, so a sheet left open behind Settings closes. The label stays for the next row.
    func openWhatsNew(_ place: WhatsNewItem.Place) {
        closeSearch()
        switch place {
        case .page(let page):
            // As `showBoardPopover`: neither a result that waited behind the disk sheet nor an onboarding card stays over the tab.
            boardAfterDisk = nil
            boardSheet = nil
            guidedGivesWay()
            show(page)
        case .settings(let section, let row):
            SettingsRoute.shared.row = row
            showSettings(section)
        case .applications:
            showBoard()
            openApplicationsSheet()
        }
    }
}
