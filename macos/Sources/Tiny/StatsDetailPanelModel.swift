import Foundation
import TinyEngine

/// What a process line's `⋯` popover offers (SP88).
enum StatsDetailLineAction: Hashable, Sendable {
    case quit, forceQuit, copyPID
    /// A repo's idle session line: ends that session (PO4).
    case end

    var title: String {
        switch self {
        case .end: "End"
        case .quit: AppQuitLabel.bare
        case .forceQuit: "Force Quit"
        case .copyPID: "Copy PID"
        }
    }
}

/// What the panel's action bar offers (SP90, SP91): no `…` in any label. Every Quit and Force Quit only asks.
enum StatsDetailAction: Hashable, Sendable {
    case revealInFinder, quit, forceQuit
    /// A `×N` fold quits as a fold.
    case quitAll(Int), forceQuitAll(Int)
    /// An agent session's or repo's own (PO3, PO4): `End session` for the one idle session, `End all N idle` for a repo's.
    case openFolder, copyPath, endSession
    case endAll(Int)

    var title: String {
        switch self {
        case .revealInFinder: "Reveal in Finder"
        case .quit: AppQuitLabel.bare
        case .forceQuit: "Force Quit"
        case .quitAll(let count): "Quit all \(count)"
        case .forceQuitAll(let count): "Force Quit all \(count)"
        case .openFolder: "Open folder"
        case .copyPath: "Copy path"
        case .endSession: "End session"
        case .endAll(let count): "End all \(count) idle"
        }
    }
}

/// One process of the tile (SP88): name, a `helper` tag when macOS runs it for the app, PID, the page's figure.
struct StatsDetailLine: Equatable, Identifiable, Sendable {
    let identity: ProcessIdentity
    let name: String
    let pid: UInt32
    /// The page's measure for this process: `12%`, `340 MB`, or `—`.
    let figure: String
    /// Joined to the app by its responsible process (SP85), not by living in its bundle.
    let isHelper: Bool
    /// The app's own process: it reads `the app` and has no `⋯`.
    let isApp: Bool
    /// Why core refuses to act on it; such a line offers Copy PID only.
    let refusal: String?
    /// False once this process ended or its PID was reused: nothing is offered for it.
    let isLive: Bool
    let actions: [StatsDetailLineAction]
    /// What the root line reads in place of a `⋯`: `the app`, or `the session` on an agent session's panel.
    var rootNote = "the app"
    /// How far a session's process tree indents the line (PO3).
    var depth = 0

    var id: ProcessIdentity { identity }
    var note: String? { isApp ? rootNote : nil }
}

