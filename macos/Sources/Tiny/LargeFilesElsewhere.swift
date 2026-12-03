import AppKit
import Foundation
import TinyEngine

// "Remove these elsewhere" (GR1 group 5, OW1, FN1): data an app manages (UTM's virtual machines,
// Cap's recordings) and files that free nothing because every block is shared. Core decides what lands here and why; this words it.
// Nothing here moves anything: these rows have no pick circle, and core's preview refuses their IDs.
//
// Public API
//   FfiLargeFile.isElsewhere / freesNothing / isAppItem   which kind of group 5 row a record is
//   FfiLargeFile.quickLookPath                            what Quick Look shows (the app's picture when it keeps one)
//   FfiLargeFile.listIcon                                 the row's icon: the item's own picture with the app as a small mark (RW1)
//   LargeFilesElsewhereCopy                               kind line, "On disk", both paragraphs and the open action's title
//   LargeFilesOwnerApp.open(_:)                           opens the app that owns the item

extension FfiLargeFile {
    /// Group 5: listed, never picked or moved from here.
    var isElsewhere: Bool { group == LargeFilesGroup.elsewhere.rawValue }
    /// FN1: a file whose blocks another file shares, so removing it frees 0.
    var freesNothing: Bool { isElsewhere && sharedBytes != nil }
    /// OW1: one item of an app's library (a VM, a recording).
    var isAppItem: Bool { isElsewhere && sharedBytes == nil }
    /// The app's picture of the item when it keeps one, else the item itself.
    var quickLookPath: String { previewPath ?? path }
    /// The row's sentence. A file that frees nothing names its partner and the size it shares, written here in the user's locale; core's
    /// own reason carries no number.
    var displayReason: String {
        if isCopy { return LargeFilesCopiesCopy.reason(self) }
        guard freesNothing, let sharedWith, let sharedBytes else { return reason }
        return "Frees nothing: \(sharedWith) uses the same \(LargeFilesFigure(bytes: sharedBytes, isExact: true).text)"
    }
    var appURL: URL? { matchedAppPath.map { URL(fileURLWithPath: $0) } }

    /// RW1: the installer's app icon; app-managed data shows its own picture with the app as a small mark; anything else its Finder icon.
    var listIcon: ListIcon {
        if isCopy, let length = lengthText { return .timed(frameSource, length: length) }
        guard isElsewhere else { return .single(appURL.map { .app($0) } ?? .file(path)) }
        let picture: ItemIconSource = previewPath.map { .thumbnail($0) } ?? .file(path)
        return appURL.map { .marked(picture, app: .app($0)) } ?? .single(picture)
    }
}

/// Every sentence of a group 5 panel, from a fact core checked: the library the item sits in, the clone partner it found, the sizes.
/// With a fact missing the sentence names less, never guesses.
enum LargeFilesElsewhereCopy {
    /// "Virtual machine · managed by UTM", or for a file that frees nothing "Installer · .iso · frees nothing".
    static func kind(_ file: FfiLargeFile) -> String {
        if file.freesNothing {
            let ext = URL(fileURLWithPath: file.path).pathExtension
            return [file.kind ?? "File", ext.isEmpty ? nil : ".\(ext)", "frees nothing"].compactMap { $0 }.joined(separator: " · ")
        }
        return [file.kind ?? "Item", file.appName.map { "managed by \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }

    /// FN1's "On disk": the size the file shares and with what.
    static func onDisk(_ file: FfiLargeFile) -> String? {
        guard file.freesNothing, let shared = file.sharedBytes else { return nil }
        return "\(LargeFilesFigure(bytes: shared, isExact: true).text), shared with \(file.sharedWith ?? "other files on this Mac")"
    }

    static func whatItIs(_ file: FfiLargeFile) -> String {
        if file.freesNothing, let shared = file.sharedBytes {
            let size = LargeFilesFigure(bytes: shared, isExact: true).text
            return "Every block is shared with \(file.sharedWith ?? "other files on this Mac"), so macOS stores it once (\(size))."
        }
        let app = file.appName ?? "an app"
        // A machine or a recording is one bundle in its app's library; the other items apps own (a Docker disk, a device backup, a
        // cloud-synced copy, LV-L6) are named by their kind only.
        guard file.kind == "Virtual machine" || file.kind == "Screen recording" else {
            return "A \((file.kind ?? "item").lowercased()) that \(app) manages."
        }
        return "A \((file.kind ?? "item").lowercased()) that \(app) manages: one bundle in \(app)'s library."
    }

    /// OW1 without "anyway": remove it in the app so the app's list stays right. FN1: how to get the space back.
    static func ifRemoved(_ file: FfiLargeFile) -> String {
        if file.freesNothing, let shared = file.sharedBytes {
            let size = LargeFilesFigure(bytes: shared, isExact: true).text
            guard let partner = file.sharedWith, let app = file.appName else {
                return "Nothing is freed while the other files that share it stay. To get \(size) back, remove those first, then this file."
            }
            return "Nothing is freed while \(partner) keeps its copy. To get \(size) back, remove that copy in \(app) first, then this file."
        }
        let app = file.appName ?? "its app"
        let inside = switch file.kind {
        case "Virtual machine", "Virtual machine disk": " Everything saved inside the machine goes with it."
        case "Screen recording": " The video and screenshots inside it go with it."
        default: ""
        }
        return "Remove it in \(app) so \(app)'s own list stays right.\(inside)"
    }

    /// The main action: "Open in UTM", "Show in Cap". Nil when no app is known.
    static func openTitle(_ file: FfiLargeFile) -> String? {
        guard let app = file.appName else { return nil }
        return app == "Cap" ? "Show in Cap" : "Open in \(app)"
    }
}

/// Opens the app that owns a group 5 item. UTM has no way to be pointed at one machine (`utm://start` would start it), and Cap's
/// `cap-desktop://` scheme has no action that shows a recording, so the app opens and the item stays one click away in Reveal in Finder.
@MainActor enum LargeFilesOwnerApp {
    /// The owning app's bundle: the path core found, else the one macOS knows for the bundle ID.
    static func url(for file: FfiLargeFile) -> URL? {
        file.appURL ?? file.appBundleId.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    }

    @discardableResult
    static func open(_ file: FfiLargeFile, opener: (URL) -> Void = { NSWorkspace.shared.openApplication(at: $0, configuration: .init(), completionHandler: nil) }) -> Bool {
        guard let app = url(for: file) else { return false }
        opener(app)
        return true
    }
}
