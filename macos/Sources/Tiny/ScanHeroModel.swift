import Foundation

// What a page's hub draws before and during a scan (SH1 to SH4, SH9; mock
// `dir=b`). Logic only, so the checks cover it without drawing: which
// ring a page takes (its track, or Smart Clean's one tick per place), what sits inside it (the page's mark, or the browser a scan
// reads), which browsers ride the ring, and the figure under the title while scanning. `LookScanHeroRing` draws it; a hub with no
// `ScanHero` draws the plain ring (every finished state).
//
// Public API
//   ScanHero                                  one hub's hero: page, stage, ring, centre, riders
//   ScanHero.smartClean(total:scanning:finished:)   the ticks before a scan and during one
//   ScanHero.smartCleanIdle() / smartCleanScanning(_:finished:)   what Smart Clean's hub takes before a scan and during one
//   ScanHero.largeFiles(scanning:)            the page's track and symbol
//   ScanHero.browsers(found:reading:scanning:installed:)   the browsers on the ring and the one being read inside it
//   ScanHero.riderAngles(_:)                  where riders sit: evenly, clockwise from 12 o'clock, in turns
//   ScanHeroFigure                            a figure under the title while scanning: its value over its label
//   ScanHeroFigure.browsers(found:reading:)   "2 of 3" over "Browsers"

struct ScanHero: Equatable {
    enum Page: Equatable { case smartClean, largeFiles, browsers, duplicates }

    enum Stage: Equatable {
        /// Before a scan: the ring in the page's tone, nothing moving.
        case rest
        /// A scan runs: the ring neutral, one stretch in the tone turning over it while motion plays.
        case scanning
        /// Smart Clean's scan has finished and its results are about to draw: every tick lit, nothing turning.
        case finished
    }

    enum Ring: Equatable {
        /// The hub's track circle.
        case track
        /// One tick per place the scan names, clockwise from 12 o'clock (SH2).
        case ticks(Int)
    }

    enum Centre: Equatable {
        /// The page's own mark, in its tone.
        case mark
        /// The icon of the browser the scan reads now, by where macOS has it installed (SH9).
        case browser(path: String)
    }

    /// A browser on the ring: one discovery listed that has an installed copy, so it has an icon (SH4).
    struct Rider: Equatable, Identifiable {
        let bundleID: String
        let path: String

        var id: String { bundleID }
    }

    let page: Page
    let stage: Stage
    var ring = Ring.track
    var centre = Centre.mark
    var riders: [Rider] = []

    /// Whether the turning stretch belongs on the ring; it draws only while motion plays (`LookTurningArc`).
    var turns: Bool { stage == .scanning }

    /// Smart Clean: `total` ticks, the places a scan names before one (`SmartCleanPlaces.placeCount`) and the tracker's total during one.
    static func smartClean(total: Int, scanning: Bool = false, finished: Bool = false) -> ScanHero {
        ScanHero(page: .smartClean, stage: finished ? .finished : scanning ? .scanning : .rest, ring: .ticks(max(1, total)))
    }

    /// Smart Clean's hub before a scan, and while a pressed scan waits: one tick per place the scan names.
    static func smartCleanIdle() -> ScanHero { .smartClean(total: SmartCleanPlaces.placeCount) }

    /// Smart Clean's hub while its scan runs: as many ticks as the tracker's total, where they are; lit once `finished`.
    static func smartCleanScanning(_ tracker: SmartCleanScanTracker, finished: Bool) -> ScanHero {
        .smartClean(total: tracker.total, scanning: true, finished: finished)
    }

    /// Large Files: today's ring and the page's own symbol (SH3, D7).
    static func largeFiles(scanning: Bool) -> ScanHero { ScanHero(page: .largeFiles, stage: scanning ? .scanning : .rest) }

    /// Duplicates: the same track in the page's olive and its own symbol.
    static func duplicates(scanning: Bool) -> ScanHero { ScanHero(page: .duplicates, stage: scanning ? .scanning : .rest) }

    /// Browsers: every browser `found` (core's discovery, in scan order) with an installed copy rides the ring; while scanning, the
    /// one core names (`reading`) sits inside it when it is on the list and has an icon, and the globe otherwise. `installed` answers
    /// where macOS has a bundle id (`BrowsersState.appPaths`); the first path, sorted, so the icon never changes between draws.
    static func browsers(found: [BrowserFound], reading: String?, scanning: Bool, installed: (String) -> Set<String>) -> ScanHero {
        var riders: [Rider] = []
        var centre = Centre.mark
        for browser in found {
            guard let path = installed(browser.bundleID).min() else { continue }
            riders.append(Rider(bundleID: browser.bundleID, path: path))
            if scanning, let reading, !reading.isEmpty, browser.name == reading { centre = .browser(path: path) }
        }
        return ScanHero(page: .browsers, stage: scanning ? .scanning : .rest, centre: centre, riders: riders)
    }

    /// Where `count` riders sit on the ring, in turns clockwise from 12 o'clock: evenly, the first at the top (mock `orbit`).
    static func riderAngles(_ count: Int) -> [Double] {
        guard count > 0 else { return [] }
        return (0..<count).map { Double($0) / Double(count) }
    }
}

/// A browser core's discovery lists before any scan (`FfiDiscoveredBrowser`), as the hub needs it: its name as the scan's progress
/// says it, and the bundle id LaunchServices is asked for.
struct BrowserFound: Equatable {
    let name: String
    let bundleID: String
}

/// A figure under the hub's title while a scan runs (SH9): the value over its label, as Smart Clean's three. `shown` false keeps its
/// room, so nothing moves when core's first count arrives.
struct ScanHeroFigure: Equatable {
    let value: String
    let label: String
    var shown = true

    static let checkedLabel = "Checked"
    static let browsersLabel = "Browsers"

    /// "2 of 3" over "Browsers": the place of the browser core names among those its discovery listed. Hidden, with its room kept,
    /// until core names one that is on the list.
    static func browsers(found: [BrowserFound], reading: String?) -> ScanHeroFigure {
        guard let reading, let index = found.firstIndex(where: { $0.name == reading }) else {
            return ScanHeroFigure(value: "0 of \(max(found.count, 1))", label: browsersLabel, shown: false)
        }
        return ScanHeroFigure(value: "\(index + 1) of \(found.count)", label: browsersLabel)
    }
}
