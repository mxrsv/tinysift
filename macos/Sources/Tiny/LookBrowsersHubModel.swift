import Foundation

// What the Browsers page shows while it has no list (SH4, SH5, SH8, SH9; mock
// `dir=b`, `page=browsers`): the hub Smart Clean and Large Files use, in
// place of the card over the page. Logic only, so the checks cover every state without drawing: before a scan, the browsers core's
// discovery found ride the ring around the globe; while scanning, the browser core reads sits inside the ring, the title names it and
// a figure counts through the list; no browsers found and a failed scan keep the finished ring and their state mark. The toolbar
// carries no button while the hub shows, and ⌘R scans from the hub (`LookBrowsersChrome`). The words are the page's own; the figure's
// `Browsers` is new.
//
// Public API
//   LookBrowsersHubModel.of(_:held:)       the hub for the page's state; `held` is why a scan cannot start now, nil when it can
//   LookBrowsersHubModel.make(phase:found:reading:installed:held:)   the same from its parts
//   enabled(_:) / commandR                 whether an action can act now, and the action ⌘R performs (nil while scanning)
//   LookBrowsersChrome.of(hasReport:hasBrowsers:)   whether the body is the hub, and what the toolbar carries beside it

struct LookBrowsersHubModel: Equatable {
    typealias Phase = LookRingHub<LookRingSymbol>.Phase
    /// Start Scan, Stop and Scan Again, as Large Files' hub names and draws them.
    typealias Action = LookLargeFilesHubModel.Action

    let phase: Phase
    /// The ring's mark: the page's symbol, or the state's own in its state colour (failed).
    let mark: String
    /// VoiceOver's value for the ring in the hub's words; nil keeps the phase's.
    let value: String?
    let title: String
    /// Core's message after a failed scan: at most three lines, the whole text in its tooltip.
    var sentence: String?
    let actions: [Action]
    /// `2 of 3` over `Browsers` while scanning; its room is kept before core names a browser on the list.
    var figure: ScanHeroFigure?
    /// The page's own hero on the ring before and during a scan; nil keeps the finished ring.
    var hero: ScanHero?
    /// Why a scan cannot start now (another scan, a Clean, Undo pending); nil when it can (SH5).
    var held: String?

    /// Whether `action` can act now: Start Scan and Scan Again wait while a scan is held; Stop never does.
    func enabled(_ action: Action) -> Bool { !(action.scans && held != nil) }

    /// What ⌘R does: Start Scan before a scan, Scan Again once one has finished, nothing while one runs.
    var commandR: Action? { actions.first(where: \.scans) }

    /// The page's symbol (`AppState.Screen.browsers.icon`), the sidebar's.
    static var pageSymbol: String { AppState.Screen.browsers.icon }

    @MainActor static func of(_ browsers: BrowsersState, held: String?) -> LookBrowsersHubModel {
        make(phase: browsers.phase, found: browsers.found, reading: browsers.reading, installed: browsers.appPaths, held: held)
    }

    static func make(phase: BrowsersState.Phase, found: [BrowserFound], reading: String?, installed: (String) -> Set<String>,
                     held: String?) -> LookBrowsersHubModel {
        switch phase {
        case .idle:
            return LookBrowsersHubModel(phase: .idle, mark: pageSymbol, value: nil, title: BrowsersCopy.scanTitle, actions: [.start],
                                        hero: .browsers(found: found, reading: nil, scanning: false, installed: installed), held: held)
        case .scanning:
            let figure = ScanHeroFigure.browsers(found: found, reading: reading)
            let title = reading.map(BrowsersCopy.scanning) ?? BrowsersCopy.scanningBrowsers
            return LookBrowsersHubModel(phase: .counting, mark: pageSymbol, value: figure.shown ? "\(title) \(figure.value)" : title,
                                        title: title, actions: [.stop], figure: figure,
                                        hero: .browsers(found: found, reading: reading, scanning: true, installed: installed), held: held)
        case .ready:
            // The ring says the hub's words: the phase's own ("Done, nothing freed") are a clean's.
            return LookBrowsersHubModel(phase: .done(freed: false), mark: pageSymbol, value: BrowsersCopy.noBrowsers, title: BrowsersCopy.noBrowsers,
                                        actions: [.scanAgain], held: held)
        case .failed(let message):
            return LookBrowsersHubModel(phase: .flagged(.critical), mark: "exclamationmark.octagon", value: nil, title: BrowsersCopy.scanFailed,
                                        sentence: message, actions: [.scanAgain], held: held)
        }
    }
}

/// What surrounds the Browsers page's body (SH4): whether the body is the hub, and which of the toolbar's buttons show. While the
/// hub shows the toolbar has no button, and ⌘R is the hub's; beside the list it carries the filled Clean All and Scan Again (with ⌘R).
struct LookBrowsersChrome: Equatable {
    /// The page has no list: no report yet, or a report with no browser. The body is the hub.
    let hub: Bool
    /// The toolbar's filled button (Clean All).
    var primary: Bool { !hub }
    /// The toolbar's Scan Again, which binds ⌘R.
    var scanAgain: Bool { !hub }

    static func of(hasReport: Bool, hasBrowsers: Bool) -> LookBrowsersChrome {
        LookBrowsersChrome(hub: !hasReport || !hasBrowsers)
    }
}
