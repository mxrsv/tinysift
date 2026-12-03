import AppKit
import CoreServices

#if TINY_SNAPSHOTS
/// Development builds only: one line per launch in `~/Library/Logs/TinySift Dev/launch.log`, so a real log-out and log-in
/// shows how the app was opened and what the window did (`scripts/check-login-launch.sh`). The line is written three seconds
/// after launch, when the main window has either appeared or never will.
@MainActor final class LaunchLog {
    static let shared = LaunchLog()
    static let flushDelay = Duration.seconds(3)
    private var fields: [String] = []
    private var hooks: [String] = []
    private var registeredAtWindow: String?
    private var registeredNow: () -> String = { "unknown" }

    static var url: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/TinySift Dev/launch.log")
    }

    func begin(event: NSAppleEventDescriptor?, origin: LaunchOrigin, setting: Bool, loginItemEnabled: Bool, hidden: Bool,
               windows: [NSWindow], registered: @escaping () -> String) {
        let bundle = Bundle.main
        let os = ProcessInfo.processInfo.operatingSystemVersionString
        fields = [
            "bundle=\(bundle.bundleIdentifier ?? "none")", "path=\"\(bundle.bundlePath)\"", "macOS=\"\(os)\"",
            "event=\(event.map { "\(Self.code($0.eventClass))/\(Self.code($0.eventID))" } ?? "none")",
            "propData=\(event?.paramDescriptor(forKeyword: keyAEPropData).map { Self.code($0.enumCodeValue) } ?? "none")",
            "origin=\(origin)", "menuBarOnlyAtLogin=\(setting)", "loginItemEnabled=\(loginItemEnabled)", "policy=\(Self.policy(NSApp.activationPolicy()))",
            "windowsBefore=\(windows.count)[\(windows.map { "visible=\($0.isVisible)" }.joined(separator: ","))]",
            "hidden=\(hidden)",
        ]
        registeredNow = registered
        Task { [weak self] in
            try? await Task.sleep(for: Self.flushDelay)
            self?.flush()
        }
    }

    /// One place that showed or hid the window, with what `isVisible` said there.
    func note(_ hook: String, _ window: NSWindow?) {
        hooks.append("\(hook):visible=\(window.map { String($0.isVisible) } ?? "nil")")
    }

    /// The first time the main window meets its view: what the menu bar's actions could already do.
    func mainWindowAppeared() {
        guard registeredAtWindow == nil else { return }
        registeredAtWindow = registeredNow()
    }

    private func flush() {
        guard !fields.isEmpty else { return }
        let line = ([ISO8601DateFormatter().string(from: Date())] + fields + [
            "mainWindowAppeared=\(registeredAtWindow != nil)", "registeredAtWindow=\(registeredAtWindow ?? "never")",
            "registeredAt3s=\(registeredNow())", "hooks=[\(hooks.joined(separator: ","))]", "activeAt3s=\(NSApp.isActive)",
            "windowsAt3s=\(NSApp.windows.count)[\(NSApp.windows.map { "visible=\($0.isVisible)" }.joined(separator: ","))]",
        ]).joined(separator: " ") + "\n"
        fields = []
        let url = Self.url
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: url.path) { try Data().write(to: url) }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
        } catch {
            NSLog("TinySift: launch log not written: %@", error.localizedDescription)
        }
    }

    /// A four-character code as the four letters it spells.
    private static func code(_ value: UInt32) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) }
        return String(bytes: bytes, encoding: .macOSRoman) ?? String(value)
    }

    private static func policy(_ policy: NSApplication.ActivationPolicy) -> String {
        switch policy {
        case .regular: "regular"
        case .accessory: "accessory"
        default: "prohibited"
        }
    }
}
#else
/// A distribution build writes nothing: every call does nothing.
@MainActor final class LaunchLog {
    static let shared = LaunchLog()

    func begin(event: NSAppleEventDescriptor?, origin: LaunchOrigin, setting: Bool, loginItemEnabled: Bool, hidden: Bool,
               windows: [NSWindow], registered: @escaping () -> String) {}
    func note(_ hook: String, _ window: NSWindow?) {}
    func mainWindowAppeared() {}
}
#endif
