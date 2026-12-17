import Foundation

// Why a board tile failed or is unavailable (spec 2026-12-13-widget-board, D38, D150, D151): the popover under the tile, never D68's
// toast or a page. Logic only: `BoardReasonPopoverView` draws it.
//
// Public API
//   BoardReason                       the popover: the tile's glyph and name, one sentence of why, and the way to try again in place
//   AppState.boardReason(for:)        a tile's reason from the window's live state; nil once the tile no longer fails
//   AppState.boardRetry(_:)           the popover's blue button: the tile's own scan or read again, never a Clean

/// A failed or unavailable tile's popover (D150): the tile's glyph and name, the state's own failure message, and one System Blue button
/// that tries again in place. Smart Clean's adds `Review Last Scan` while its last figures stay on the board (D151); a limit has no
/// button, since its source is read on its own schedule and a press would change nothing (D150, inferred line "Polish round, group A").
struct BoardReason: Equatable {
    /// What the blue button does again, in place: a scan (`Scan Again`) or a read (`Try Again`).
    enum Retry: Equatable {
        /// Smart Clean's whole-home scan on the board (`boardScanSmartClean`), which asks the first-scan question first where it stands.
        case smartClean
        /// A tool's own scan: Large Files, Duplicates, Projects, Browsers or Docker.
        case scan(AppState.Screen)
        /// Applications' list, read again.
        case applications
        /// Login Items, read again.
        case loginItems

        var title: String {
            switch self {
            case .smartClean, .scan: BoardReason.scanAgain
            case .applications, .loginItems: BoardReason.tryAgain
            }
        }
    }

    /// The tile it hangs from.
    let tile: String
    let glyph: BoardTileContent.Glyph
    let title: String
    /// One sentence of why, in the code's words: the state's own failure message.
    let sentence: String
    var retry: Retry?
    /// Smart Clean failed with its last figures kept dimmed on the board: a gray `Review Last Scan` opens the Review sheet (D151).
    var reviewsLastScan = false

    static let scanAgain = "Scan Again"
    static let tryAgain = "Try Again"
    static let reviewLastScan = "Review Last Scan"
    /// What VoiceOver calls a tile whose click opens this popover (build line (3)): never `Run`.
    static let showWhy = "Show why"
    /// A failed scan whose state kept no message: the tile's own words, said as a sentence.
    static let scanFailedSentence = "The scan couldn't finish. Nothing was changed."

    /// A limit the board shows as `Unavailable`: its source held limit fields in a shape this build does not read (`.unrecognised`).
    /// The code has no sentence for it (D150), so this is new copy.
    static func unreadableLimit(_ tool: AgentTool) -> String {
        "\(tool.displayName) wrote its limits in a form this version of TinySift can't read."
    }
}

extension AppState {
    /// The reason popover for a tile that opens one (`BoardTarget.reason`), read from the state that failed: nil when the tile no longer
    /// fails (a scan started again, the list was read), so an open popover closes rather than say something no longer true.
    func boardReason(for tile: BoardTileContent) -> BoardReason? {
        guard tile.target == .reason else { return nil }
        func reason(_ sentence: String?, retry: BoardReason.Retry?) -> BoardReason? {
            guard let sentence else { return nil }
            return BoardReason(tile: tile.id, glyph: tile.glyph, title: tile.spokenLabel ?? tile.label, sentence: sentence, retry: retry)
        }
        switch tile.id {
        case "smart-clean":
            guard clean.scanFailed else { return nil }
            var smart = reason(clean.error?.message ?? BoardReason.scanFailedSentence, retry: .smartClean)
            smart?.reviewsLastScan = tile.figure != nil
            return smart
        case "applications":
            guard case .failed(let message) = uninstall.listing else { return nil }
            return reason(message, retry: .applications)
        case "login-items":
            guard case .failed(let message) = loginItems.phase else { return nil }
            return reason(message, retry: .loginItems)
        default:
            if case .tool(let tool) = tile.glyph, tile.id.hasPrefix("limit-") {
                return tile.state == .unavailable ? reason(BoardReason.unreadableLimit(tool), retry: nil) : nil
            }
            guard let screen = Screen(rawValue: tile.id) else { return nil }
            return reason(toolFailure(screen), retry: .scan(screen))
        }
    }

    /// A tool's failed scan in its own words; nil while it has not failed.
    private func toolFailure(_ screen: Screen) -> String? {
        switch screen {
        case .largeFiles: if case .failed(let message) = largeFiles.phase { return message }
        case .duplicates: if case .failed(let message) = duplicates.phase { return message }
        case .projects: if case .failed(let message) = projects.phase { return message }
        case .browsers: if case .failed(let message) = browsers.phase { return message }
        case .docker: if case .failed(let message) = docker.phase { return message }
        default: break
        }
        return nil
    }

    /// The reason popover's blue button: the tile's own scan or read again, in place on the board. It opens no page and starts no Clean.
    @discardableResult
    func boardRetry(_ retry: BoardReason.Retry) -> Task<Void, Never>? {
        switch retry {
        case .smartClean: return boardScanSmartClean()
        case .scan(.largeFiles): return largeFiles.scan()
        case .scan(.duplicates): return duplicates.scan()
        case .scan(.projects): return projects.scan()
        case .scan(.browsers): return browsers.scan()
        case .scan(.docker): return docker.scan()
        case .scan: return nil
        case .applications: return uninstall.list()
        case .loginItems: return loginItems.refresh()
        }
    }
}
