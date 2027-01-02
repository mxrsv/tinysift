import AppKit
import Foundation

/// Bundle facts only. A development/check binary may have no metadata; it must not invent a version.
struct AppMetadata: Equatable {
    static let unavailable = "Unavailable"
    let name: String
    let version: String
    let build: String

    init(info: [String: Any]) {
        func text(_ key: String) -> String? {
            guard let value = info[key] as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        name = text("CFBundleDisplayName") ?? text("CFBundleName") ?? Self.unavailable
        version = text("CFBundleShortVersionString") ?? Self.unavailable
        build = text("CFBundleVersion") ?? Self.unavailable
    }

    static func current(bundle: Bundle = .main) -> AppMetadata { AppMetadata(info: bundle.infoDictionary ?? [:]) }
    var versionAndBuild: String { "Version \(version) (build \(build))" }
}

/// Explicit browser navigation, shared by Settings and Help. Nothing is opened while constructing a view.
/// `ref` tells the website that the visit came from the app; it is the same for everyone and names nothing else.
@MainActor enum SupportNavigation {
    static let userGuide = URL(string: "https://tinysift.app/docs?ref=tinysift-app")!
    static let privacyPolicy = URL(string: "https://tinysift.app/privacy?ref=tinysift-app")!
    static let changelog = URL(string: "https://tinysift.app/changelog?ref=tinysift-app")!

    @discardableResult
    static func open(_ url: URL,
                     using opener: @MainActor (URL) -> Bool = { NSWorkspace.shared.open($0) },
                     onFailure: @MainActor (URL) -> Void = { presentFailure($0) }) -> Bool {
        guard opener(url) else { onFailure(url); return false }
        return true
    }

    /// What a click that opened nothing shows: the exact destination, selectable, and a Copy URL action.
    static func failureCopy(_ url: URL) -> ConfirmationCopy {
        ConfirmationCopy(title: "Couldn’t open the page", message: "Copy the URL and open it in your browser.",
                         confirmLabel: "Copy URL", isDestructive: false, cancelLabel: "Done", detail: url.absoluteString)
    }

    static func presentFailure(_ url: URL) {
        ConfirmDialog.present(failureCopy(url), on: ConfirmDialog.hostWindow()) { response in
            guard response == .confirm else { return }
            Finder.copy(url.absoluteString)
        }
    }
}
