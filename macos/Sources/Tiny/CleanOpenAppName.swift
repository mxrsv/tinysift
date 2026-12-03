import AppKit

/// The name the Dock shows for an app core reports as open (SL4a, HC36). Core names the
/// process ("Code"); the line under the cards names the app bundle that runs it ("Visual Studio Code"). A process with no app bundle,
/// such as the `codex` CLI, reads with a capital first letter. Injectable for checks.
@MainActor struct OpenAppName {
    var bundleName: @MainActor (_ process: String) -> String?

    func callAsFunction(_ process: String) -> String {
        bundleName(process) ?? process.prefix(1).uppercased() + process.dropFirst()
    }

    /// The `.app` bundle whose executable is named `process`, by its file name as Finder and the Dock show it.
    static func bundleName(of process: String, in apps: [(executable: URL?, bundle: URL?)]) -> String? {
        apps.first { $0.executable?.lastPathComponent == process && $0.bundle?.pathExtension == "app" }?
            .bundle.map { $0.deletingPathExtension().lastPathComponent }
    }

    static let system = OpenAppName { process in
        bundleName(of: process, in: NSWorkspace.shared.runningApplications.map { ($0.executableURL, $0.bundleURL) })
    }
    static let processNames = OpenAppName { _ in nil }
}
