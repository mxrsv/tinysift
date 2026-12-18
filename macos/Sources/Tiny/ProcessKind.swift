import Foundation
import TinyEngine

/// What a process of an app is for, in plain words (PD-U03, PD-U04): the detail panel
/// groups an app's processes by it. Core reads the role (PD-U08); Swift names it.
enum ProcessKind: CaseIterable, Hashable, Sendable {
    case tabs, windows, extensions, graphics, audioVideo, background

    /// The row's name. `Tabs & web pages` only for a browser's renderers; any other app's renderers draw its windows.
    var label: String {
        switch self {
        case .tabs: "Tabs & web pages"
        case .windows: "Windows"
        case .extensions: "Extensions"
        case .graphics: "Graphics"
        case .audioVideo: "Audio & video"
        case .background: "Background"
        }
    }

    /// One monochrome symbol per kind (PD-U04), the mock's glyphs: two stacked pages, a window, a puzzle piece, a chip, a play
    /// rectangle, a gear.
    var symbol: String {
        switch self {
        case .tabs: "square.on.square"
        case .windows: "macwindow"
        case .extensions: "puzzlepiece.extension"
        case .graphics: "cpu"
        case .audioVideo: "play.rectangle"
        case .background: "gearshape"
        }
    }

    /// A role core read, or none (another user's process, arguments it could not read, a process it has not read yet): network and
    /// storage are background work in plain words (`[I 3]`), and so is any process without a role.
    static func of(_ role: FfiProcessRole?, browser: Bool) -> ProcessKind {
        switch role {
        case .renderer?, .webContent?: browser ? .tabs : .windows
        case .extensionRenderer?: .extensions
        case .gpu?, .webGpu?: .graphics
        case .audioVideo?, .videoDecoder?: .audioVideo
        case .network?, .storage?, .webNetworking?, .utility?, nil: .background
        }
    }
}

/// `[I 2]`: a browser is an app whose bundle declares the `http` URL scheme. Each bundle's `Info.plist` is read once and the answer
/// kept for the life of the app.
@MainActor enum BrowserBundle {
    private static var known: [String: Bool] = [:]

    static func isBrowser(_ bundlePath: String?) -> Bool {
        guard let bundlePath else { return false }
        if let answer = known[bundlePath] { return answer }
        let info = NSDictionary(contentsOf: URL(fileURLWithPath: bundlePath).appendingPathComponent("Contents/Info.plist")) as? [String: Any]
        let answer = info.map(declaresWeb) ?? false
        known[bundlePath] = answer
        return answer
    }

    /// Whether an `Info.plist`'s `CFBundleURLTypes` names `http` among its schemes, in any case.
    nonisolated static func declaresWeb(_ info: [String: Any]) -> Bool {
        let types = info["CFBundleURLTypes"] as? [[String: Any]] ?? []
        return types.contains { type in
            (type["CFBundleURLSchemes"] as? [String] ?? []).contains { $0.lowercased() == "http" }
        }
    }
}
