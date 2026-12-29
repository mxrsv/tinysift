import Foundation

// What Large Files' hub shows while the page has no list, in look v2 (LV-L8, LV-B1's second
// exception, A16; section 5 "Large Files with no list"). Logic only: every state `LargeFilesState` holds before a scan, while scanning
// and in a finished state with no list maps to the ring's phase and mark, the title, the sentence, the actions, the quiet line and
// whether the kind chips show at the foot, which actions can act and which keys the hub binds, so the checks cover every state without
// drawing. The words are the app's own; the new lines (`Start Scan`, the quiet line's, the capped folder names) are the mock's. Mock
// (layout `b`, foot `kinds`, arc `turn`), `STATES` and `render`.
// Idle and scanning carry the page's hero (SH3, SH9), and the count a scan keeps is a
// figure under the title, so the quiet line while scanning names only a folder scan's folder.
//
// Public API
//   LookLargeFilesHubModel.of(_:reviewsPermissions:asksAccess:)
//                                                      the hub for the page's state; `reviewsPermissions` offers the permission guide,
//                                                      `asksAccess` R7's pair in Start Scan's place
//   LookLargeFilesHubModel.Action                      start (the page's one filled button), stop, reviewPermissions, scanAgain,
//                                                      scanWithoutAccess and allowAccess (R7)
//   LookLargeFilesHubModel.QuietLine                   the line under the actions: an optional symbol and its words
//   enabled(_:)                                        whether an action can act now: a scan waits while `scanBlocked`, Stop never does
//   commandR / escapeStops                             the action ⌘R performs (nil while scanning), and whether Escape stops a scan
//   LookLargeFilesHubModel.takesStopClick(sinceStart:interval:)  whether a click on Stop is taken, or is the second click of the
//                                                      double-click that started the scan
//   StopClickGuard                                     when a view's own scan started, so its Stop skips that double-click's second click
//   LookLargeFilesHubModel.unreadable(_:)              "TinySift could not read X, Y and 3 more." with the names capped at two
//   LookLargeFilesHubModel.footLabel / footValue(_:)   what VoiceOver reads for the foot's chips: what the scan looks for

/// When the view last started a scan or a measure from the spot its Stop then takes (`LookLargeFilesHubModel.takesStopClick`).
struct StopClickGuard {
    private var startedAt: TimeInterval?

    /// The view's own press started something; a press that started nothing is not noted.
    mutating func started(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) { startedAt = now }

    func takesStop(at now: TimeInterval = ProcessInfo.processInfo.systemUptime, interval: TimeInterval) -> Bool {
        LookLargeFilesHubModel.takesStopClick(sinceStart: startedAt.map { now - $0 }, interval: interval)
    }
}

struct LookLargeFilesHubModel: Equatable {
    typealias Phase = LookRingHub<LookRingSymbol>.Phase

    enum Action: Equatable {
        /// Idle's `Start Scan`, the page's one filled button, in the body (LV-B1's second exception); the toolbar has none then.
        case start
        /// While scanning, under the count's figure (LV-L8, SH9); Escape.
        case stop
        /// Where a folder could not be read and the permission guide is at hand.
        case reviewPermissions
        /// Every finished state; ⌘R.
        case scanAgain
        /// Idle's pair in Start Scan's place while the first scan asks about Full Disk Access (
        /// R7): scan now, remembered, or the guide. Neither takes ⌘R: the person picks one.
        case scanWithoutAccess, allowAccess

        var title: String {
            switch self {
            case .start: "Start Scan"
            case .stop: "Stop"
            case .reviewPermissions: PermissionCopy.scanWarningAction
            case .scanAgain: "Scan Again"
            case .scanWithoutAccess: PermissionCopy.scanWithoutIt
            case .allowAccess: PermissionCopy.allowFullDisk
            }
        }

        var symbol: String {
            switch self {
            case .start: "magnifyingglass"
            case .stop: "stop.fill"
            case .reviewPermissions, .allowAccess: "lock.open"
            case .scanAgain: "arrow.clockwise"
            case .scanWithoutAccess: "magnifyingglass"
            }
        }

        /// Whether it starts a scan, so it waits while another operation holds the scan (`scanBlocked`).
        var scans: Bool { self == .start || self == .scanAgain || self == .scanWithoutAccess }
    }

    /// The line under the actions (mock `.quietline`).
    struct QuietLine: Equatable {
        var symbol: String?
        let text: String
    }

    let phase: Phase
    /// The ring's mark: the page's symbol, or the state's own in its state colour (unreadable, failed).
    let mark: String
    /// VoiceOver's value for the ring in the hub's words (the count while scanning, never a percentage); nil keeps the phase's.
    let value: String?
    let title: String
    let sentence: String?
    let actions: [Action]
    var quiet: QuietLine?
    /// The kind chips at the foot: on Idle and while scanning, never under the floating notice (which takes their place).
    let showsFoot: Bool
    /// Another operation holds the scan (`LargeFilesState.scanBlocked`, true while this page scans as well).
    var scanBlocked = false
    /// The page's own hero on the ring, before and during a scan; nil keeps the plain ring (every finished state).
    var hero: ScanHero?
    /// The scan's count as a figure under the title (`18,420` over `Checked`); its room is kept before the first count.
    var figure: ScanHeroFigure?

    /// Whether `action` can act now: Start Scan and Scan Again wait while the scan is held; Stop and Review Permissions never do.
    func enabled(_ action: Action) -> Bool { !(action.scans && scanBlocked) }

    /// What ⌘R does: Start Scan on Idle, Scan Again once finished, nothing while scanning or while R7's pair asks. It waits as its button
    /// does (`enabled`).
    var commandR: Action? { actions.first { $0 == .start || $0 == .scanAgain } }

    /// Escape stops the scan, only while one runs. It is never guarded (`takesStopClick` is the Stop button's alone).
    var escapeStops: Bool { actions.contains(.stop) }

    /// Whether a click on Stop is taken. Stop appears where `Start Scan` was the moment the scan starts, so a double-click on Start
    /// Scan would land its second click on Stop and cancel the scan it started: a click within `interval` (the system's double-click
    /// interval) of the hub starting the scan is ignored. `sinceStart` nil (the scan started elsewhere: Storage's `Find Large Files Here`,
    /// the toolbar's menu) takes every click.
    static func takesStopClick(sinceStart: TimeInterval?, interval: TimeInterval) -> Bool {
        guard let sinceStart else { return true }
        return !(0..<interval).contains(sinceStart)
    }

    /// The page's symbol (`AppState.Screen.largeFiles.icon`), the sidebar's.
    static var pageSymbol: String { AppState.Screen.largeFiles.icon }
    static let idleTitle = "Find the large files worth removing"
    static let noneTitle = "No large files found"
    static let stoppedTitle = "Scan stopped"
    static let failedTitle = "The scan couldn’t finish"
    static let busyTitle = "Another operation is running"
    static let busySentence = "Nothing was scanned. Scan again when it finishes."
    static let readOnly = "read-only scan"
    static let homeScope = "Home folder"
    /// The folder names a sentence spells out before "and N more" (section 5, Large Files with no list).
    static let namedFolders = 2

    /// `asksAccess`: the first scan asks about Full Disk Access (`PermissionsState.asksBeforeScan`, R7), so Idle offers the pair.
    @MainActor static func of(_ files: LargeFilesState, reviewsPermissions: Bool, asksAccess: Bool = false) -> LookLargeFilesHubModel {
        let folder = files.root.map { StorageState.displayName($0) }
        let finished = folder.map { QuietLine(text: "In \($0)") }
        let noticed = LargeFilesToast.of(files) != nil
        let blocked = files.scanBlocked
        switch files.phase {
        case .idle:
            return LookLargeFilesHubModel(phase: .idle, mark: pageSymbol, value: nil, title: idleTitle, sentence: asksAccess ? PermissionCopy.namedScanAsk : nil,
                                          actions: asksAccess ? [.scanWithoutAccess, .allowAccess] : [.start],
                                          quiet: QuietLine(symbol: "checkmark.shield", text: "\(folder ?? homeScope) · \(readOnly)"),
                                          showsFoot: !noticed, scanBlocked: blocked, hero: .largeFiles(scanning: false))
        case .scanning:
            // Core's first reports are markers (0 and 1), not a count (`LargeFilesState.receive`).
            let counted = files.checked > 1
            // The count is the figure, and the ring's value for VoiceOver; the line under Stop is left for a folder scan's folder (SH9).
            return LookLargeFilesHubModel(phase: .counting, mark: pageSymbol, value: counted ? LargeFilesCopy.checked(files.checked) : nil,
                                          title: LargeFilesCopy.scanning, sentence: nil, actions: [.stop], quiet: finished,
                                          showsFoot: !noticed, scanBlocked: blocked, hero: .largeFiles(scanning: true),
                                          figure: ScanHeroFigure(value: LargeFilesCopy.count(files.checked), label: ScanHeroFigure.checkedLabel,
                                                                 shown: counted))
        case .found:
            // Also the page under the floating notice once every file was moved (owner item 33).
            // A project git could not answer for held large files, so nothing says there are none (LW1).
            if files.unreadableFolders.isEmpty, !files.uncheckedProjects.isEmpty {
                return LookLargeFilesHubModel(phase: .flagged(.warning), mark: "exclamationmark.triangle", value: nil, title: LargeFilesCopy.uncheckedTitle,
                                              sentence: "\(LargeFilesLeftOut.unchecked(files.uncheckedProjects)) \(LargeFilesCopy.unreadRest)",
                                              actions: [.scanAgain], quiet: finished, showsFoot: false, scanBlocked: blocked)
            }
            guard !files.unreadableFolders.isEmpty else {
                // The ring says the hub's words: the phase's own ("Done, nothing freed") are a clean's, and wrong under a move's notice.
                return LookLargeFilesHubModel(phase: .done(freed: false), mark: pageSymbol, value: noneTitle, title: noneTitle, sentence: nil,
                                              actions: [.scanAgain], quiet: finished, showsFoot: false, scanBlocked: blocked)
            }
            let unchecked = files.uncheckedProjects.isEmpty ? "" : "\(LargeFilesLeftOut.unchecked(files.uncheckedProjects)) "
            return LookLargeFilesHubModel(phase: .flagged(.warning), mark: "exclamationmark.triangle", value: nil, title: LargeFilesCopy.unreadTitle,
                                          sentence: "\(unreadable(files.unreadableFolders)) \(unchecked)\(LargeFilesCopy.unreadRest)",
                                          actions: (reviewsPermissions ? [.reviewPermissions] : []) + [.scanAgain], quiet: finished, showsFoot: false, scanBlocked: blocked)
        case .cancelled:
            return LookLargeFilesHubModel(phase: .idle, mark: pageSymbol, value: stoppedTitle, title: stoppedTitle, sentence: nil, actions: [.scanAgain],
                                          quiet: finished, showsFoot: false, scanBlocked: blocked)
        case .failed(let message):
            // Core refusing the scan for another operation is no failure of this one: a stopped scan's quiet ring, as today's words.
            if message == LargeFilesState.busyMessage {
                return LookLargeFilesHubModel(phase: .idle, mark: pageSymbol, value: busyTitle, title: busyTitle, sentence: busySentence,
                                              actions: [.scanAgain], quiet: finished, showsFoot: false, scanBlocked: blocked)
            }
            return LookLargeFilesHubModel(phase: .flagged(.critical), mark: "exclamationmark.octagon", value: nil, title: failedTitle,
                                          sentence: message, actions: [.scanAgain], quiet: finished, showsFoot: false, scanBlocked: blocked)
        }
    }

    /// "TinySift could not read Downloads.", "… Downloads or Movies.", "… Downloads, Movies and 3 more.": the folders' last components,
    /// at most `namedFolders` of them, so a long list never pushes the actions down the page.
    static func unreadable(_ folders: [String]) -> String {
        let names = folders.map { ($0 as NSString).lastPathComponent }
        let named: String
        if names.count <= namedFolders {
            named = names.joined(separator: " or ")
        } else {
            named = "\(names.prefix(namedFolders).joined(separator: ", ")) and \(names.count - namedFolders) more"
        }
        return "TinySift could not read \(named)."
    }

    /// The foot's one VoiceOver element: what the scan looks for, read as a list.
    static let footLabel = "What the scan looks for"
    static func footValue(_ kinds: [LargeFilesLens] = LargeFilesLens.allCases) -> String { kinds.map(\.fullName).joined(separator: ", ") }
}
