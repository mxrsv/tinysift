import AppKit
import TinyEngine

// What TinySift found but cannot remove (MN1, AC-H7). Logic only: no SwiftUI. Each line
// is a report-only category with a size, one sentence why and one action; none of it is ever in a figure, since report-only
// categories never reach a card, the selection or the round button (`CleanHeadroomBasis.isCleanable`).
//
// Public API
//   SmartCleanManualLine                one line: name, size, sentence, action
//   SmartCleanManual.lines(clean:xcode:)  the lines for the current discovery, in a fixed order
//   SmartCleanManual.adminCommand(paths:)  `sudo rm -rf '<path>'`, each path single-quoted for the shell
//   SmartCleanManual.copy(_:to:)        puts a command on a pasteboard (the view passes `.general`, the checks a private one)

struct SmartCleanManualLine: Equatable, Identifiable {
    enum Action: Equatable {
        /// The Mac App Store's Xcode page: only Xcode removes simulator runtimes.
        case getXcode
        /// Copy the command an administrator pastes in Terminal; after that the button reads Scan again.
        case copyCommand(String)
    }

    /// The category ID.
    let id: String
    let name: String
    let size: String
    let sentence: String
    let action: Action
    /// `size` in bytes, for a total over several lines (the board's `Can't remove <size>`, R12).
    var bytes: UInt64 = 0

    var actionTitle: String {
        switch action {
        case .getXcode: "Get Xcode…"
        case .copyCommand: "Copy command"
        }
    }

    /// "Simulator runtimes · 20.8 GB." in primary text, the sentence after it in secondary.
    var lead: String { "\(name) · \(size)." }
    var spoken: String { "\(name), \(size). \(sentence)" }
}

enum SmartCleanManual {
    static let xcodeStoreURL = URL(string: "macappstore://apps.apple.com/app/xcode/id497799835")!
    static let title = "TinySift can't remove these for you"
    static let scanAgainTitle = "Scan again"

    /// Order of the section; `docker-volumes` and `time-machine-local` are never shown (SC1). Docker has its own card since its
    /// prunes run from the app (PH6).
    static let order = ["simulator-runtime-images", "system-simulator-caches", CleanModelNames.ollama]
    private static let names = ["simulator-runtime-images": "Simulator runtimes", "system-simulator-caches": "Simulator system cache",
                                CleanModelNames.ollama: "Ollama models"]

    @MainActor static func lines(clean: CleanState, xcode: XcodePresence = .system) -> [SmartCleanManualLine] {
        let gone = clean.goneIDs
        let found = Dictionary(clean.categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return order.compactMap { id -> SmartCleanManualLine? in
            guard let category = found[id], category.status == .found, CleanState.isReportOnly(category) else { return nil }
            let bytes = CleanState.summary(of: category, gone: gone).bytes
            guard bytes > 0 else { return nil }
            let paths = category.candidates.filter { !gone.contains($0.id) }.map(\.path).filter { $0.hasPrefix("/") }
            let size = CleanCopy.bytes(bytes)
            let name = names[id] ?? category.label
            switch id {
            case "simulator-runtime-images":
                // With Xcode installed the cleanable `simulator-runtimes` card holds the unused ones; a runtime in use is not offered.
                guard !xcode.isInstalled() else { return nil }
                return SmartCleanManualLine(id: id, name: name, size: size, sentence: "Xcode isn't installed, and only Xcode can remove them.", action: .getXcode,
                                            bytes: bytes)
            case CleanModelNames.ollama:
                // With a model to clean, the AI Models card holds the Ollama rows; without one the card is not drawn, so they are told here (AM6).
                guard clean.cachedHeadroomBasis.ownClean(in: [CleanModelNames.huggingFace, CleanModelNames.lmStudio]).candidateIDs.isEmpty else { return nil }
                return SmartCleanManualLine(id: id, name: name, size: size, sentence: CleanModelNames.ollamaManual,
                                            action: .copyCommand(CleanModelNames.ollamaList), bytes: bytes)
            default:
                guard !paths.isEmpty else { return nil }
                return SmartCleanManualLine(id: id, name: name, size: size, sentence: "Needs an administrator. Paste the command in Terminal, then scan again.",
                                            action: .copyCommand(adminCommand(paths: paths)), bytes: bytes)
            }
        }
    }

    /// `sudo rm -rf '/Library/Developer/CoreSimulator/Caches/dyld'`: every path in single quotes, a quote inside one closed, escaped and reopened.
    static func adminCommand(paths: [String]) -> String {
        (["sudo rm -rf"] + paths.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }).joined(separator: " ")
    }

    static func copy(_ command: String, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.setString(command, forType: .string)
    }
}
