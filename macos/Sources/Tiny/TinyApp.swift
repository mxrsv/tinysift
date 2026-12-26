import AppKit
import ServiceManagement
import SwiftUI
import TinyEngine

struct TinyNativeApp: App {
    @NSApplicationDelegateAdaptor(TinyAppDelegate.self) private var delegate
    static let mainWindowID = "processes"
    var body: some Scene {
        Window(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "TinySift Dev", id: Self.mainWindowID) {
            ProcessesView(state: delegate.state, settingsPage: { [delegate] in AnyView(Self.settings(delegate, embedded: true)) })
                .environment(\.reportProblem, reportProblem)
                .background(MainWindowReader(onWindow: { [delegate] in delegate.mainWindowAppeared($0) },
                                             early: { [delegate] in delegate.mainWindowArrived($0); MainWindowSizing.attach(to: $0); MainWindowButtons.attach(to: $0) }))
                .registersOpenWindow(id: Self.mainWindowID) { [delegate] open in delegate.openWindowActionAppeared(open) }
                .registersOpenSettings { [delegate] open in delegate.openSettingsActionAppeared(open) }
                .environment(\.appSettings, delegate.state.settings)
                // Smart Clean's `Auto:` button sets the schedule through it, which may ask macOS for notifications.
                .environment(\.alertMonitor, delegate.alerts)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: ProcessesView.defaultWidth, height: ProcessesView.defaultHeight)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appSettings) {
                if SettingsTabSwitch.isOn {
                    Button("Settings…") { delegate.openSettings() }.keyboardShortcut(",")
                } else {
                    // What the `Settings` scene puts here by itself.
                    SettingsLink { Text("Settings…") }.keyboardShortcut(",")
                }
            }
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updater: delegate.updater)
            }
            // Replaces the default "TinySift Help", which only says help is not available.
            CommandGroup(replacing: .help) {
                Button("User Guide") { SupportNavigation.open(SupportNavigation.userGuide) }
                Button("Report a Problem…", action: reportProblem)
            }
            #if TINY_SNAPSHOTS || TINY_UNRELEASED
            CommandMenu("Develop") {
                DevelopMenu(flags: DevFlags.shared, state: delegate.state)
            }
            #endif
        }
        // Settings' own window, while it is not a tab of the main one (`SettingsTabSwitch`); it opens on General.
        Settings {
            Self.settings(delegate, embedded: false)
                .background(MainWindowReader(onWindow: { _ in }, early: { [delegate] in delegate.windowAppearance.apply(to: $0) }))
        }
        .defaultSize(width: SettingsView.defaultWidth, height: SettingsView.defaultHeight)
    }

    /// Settings over the app's own state, in its window or in the main window's tab.
    private static func settings(_ delegate: TinyAppDelegate, embedded: Bool) -> some View {
        SettingsView(permissions: delegate.state.permissions, clean: delegate.state.clean, updater: delegate.updater,
                     initialSection: embedded ? SettingsRoute.shared.last : .initial, launchAtLogin: delegate.launchAtLogin, embedded: embedded)
            .environment(\.appSettings, delegate.state.settings)
            .environment(\.agentLimitsControl, delegate.state)
            .environment(\.alertMonitor, delegate.alerts)
            .environment(\.globalShortcut, delegate.globalShortcut)
            .environment(\.menuBarLive, delegate.menuBarReadings.map { MenuBarLiveReadings(source: $0) } ?? .none)
    }

    private var reportProblem: @MainActor @Sendable () -> Void {
        let delegate = delegate
        return {
            Task { await ProblemReport.open(permissions: delegate.state.permissions) }
        }
    }
}

/// Set on the app's window; snapshots and fixtures keep the default, so their Send Feedback opens nothing.
/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct ReportProblemKey: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

extension EnvironmentValues {
    var reportProblem: @MainActor @Sendable () -> Void {
        get { self[ReportProblemKey.self] }
        set { self[ReportProblemKey.self] = newValue }
    }
}

/// The app's settings store. Outside the app (snapshots, fixtures) the default is one in-memory store of its own, so a view
/// that reads it never touches the standard defaults. A plain key, not `@Entry`, like the others here.
private struct AppSettingsKey: EnvironmentKey {
    static var defaultValue: AppSettings {
        MainActor.assumeIsolated { AppSettings.unwired }
    }
}

extension EnvironmentValues {
    var appSettings: AppSettings {
        get { self[AppSettingsKey.self] }
        set { self[AppSettingsKey.self] = newValue }
    }
}

private struct CheckForUpdatesButton: View {
    @ObservedObject var updater: AppUpdater

    var body: some View {
        Button("Check for Updates…", action: updater.checkForUpdates)
            .disabled(!updater.canCheckForUpdates)
    }
}

@main enum Main {
    /// Marks this process as an agent app (no Dock tile, no menu bar) for launch services' check-in. Only the in-memory copy
    /// of the info dictionary changes; the bundle on disk does not. KVC hands back the bundle's own dictionary object rather
    /// than a bridged copy. That it is mutable is how Foundation happens to be built, not a promise: where it is not, nothing
    /// changes here and `Main.snapshot` refuses to render, so a gate run says so instead of the Dock jumping again.
    static func startAsAgentApp() {
        (Bundle.main.value(forKey: "infoDictionary") as? NSMutableDictionary)?.setObject(true, forKey: "LSUIElement" as NSString)
    }

    @MainActor static func main() async {
        let arguments = withoutDefaultsArguments(CommandLine.arguments)
        // A scene render must never get a Dock tile. Launch services reads the main bundle's info dictionary when the process
        // checks in, which AppKit does on first use; marking it an agent app here, before anything touches AppKit, means the
        // process is born without a tile instead of being born with one and dropping it 30 ms later (hundreds of renders made
        // the Dock jump for a whole gate run). The interactive fixture window wants its tile and menu bar, so it is left alone.
        if arguments.count >= 2, arguments[1] == "--snapshot",
           ProcessInfo.processInfo.environment["TINY_SNAPSHOT_INTERACTIVE"] != "1" {
            startAsAgentApp()
        }
        do {
            if arguments.count == 2 && arguments[1] == "--smoke-test" {
                try await smokeTest()
            } else if try await runSnapshot(arguments) {
                // Flush stdio and exit directly so completed `--snapshot` runs cannot stall in AppKit/async-main teardown.
                fflush(nil)
                exit(0)
            } else if try await runSmokeHook(arguments) {
                return
            } else if arguments.count == 1 || arguments.dropFirst().allSatisfy({ $0.hasPrefix("-psn_") }) {
                // No Dock icon from the start at a login launch that will hide the window (GN1); a launch by hand turns it on
                // (`AppDelegate.beginLaunch`). The process is born an agent app for that, never born a Dock app and then set to
                // `.accessory`: that change hands the front back to the app before it and `NSApp.activate()` does not take it
                // again, so a launch by hand opened its window behind every other app (0.8.1, with `Open at login` on).
                let accessory = LaunchPresentation.startsAccessory(
                    loginItemEnabled: SMAppService.mainApp.status == .enabled, menuBarOnlyAtLogin: AppSettings().menuBarOnlyAtLogin)
                if accessory { startAsAgentApp() } else { NSApplication.shared.setActivationPolicy(.regular) }
                // Only the app itself follows the Develop menu's stored choices; scenes and checks keep the build's values.
                DevFlags.shared = DevFlags(built: DevFlags.built, defaults: .standard)
                TinyNativeApp.main()
            } else {
                throw NSError(domain: "Tiny", code: 1, userInfo: [NSLocalizedDescriptionKey:
                    "Usage: Tiny [--smoke-test\(snapshotUsage)]"])
            }
        } catch {
            FileHandle.standardError.write(Data("Tiny: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    /// Foundation reads `-AppleLocale en_US` and other `-Apple…` key/value pairs from the command line (its argument
    /// domain); `snapshot-native.sh` passes one so a render formats numbers for the website, and a development build reads
    /// `-TinyFakeUpdate <mark>` the same way (`AppUpdater`). They are not ours to parse.
    static func withoutDefaultsArguments(_ arguments: [String]) -> [String] {
        var kept: [String] = []
        var index = 0
        while index < arguments.count {
            if arguments[index].hasPrefix("-Apple") || arguments[index] == "-TinyFakeUpdate", index + 1 < arguments.count {
                index += 2
                continue
            }
            kept.append(arguments[index])
            index += 1
        }
        return kept
    }

    private static func smokeTest() async throws {
        let engine = Engine()
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        defer { if child.isRunning { child.terminate(); child.waitUntilExit() } }
        let first = try await engine.list()
        let ownPID = UInt32(ProcessInfo.processInfo.processIdentifier)
        guard let own = first.processes.first(where: { $0.pid == ownPID }),
              first.processes.contains(where: { $0.pid == UInt32(child.processIdentifier) }) else {
            throw NSError(domain: "Tiny", code: 2, userInfo: [NSLocalizedDescriptionKey: "Own process or test child missing"])
        }
        let detail = try await engine.detail(own.identity)
        child.terminate()
        child.waitUntilExit()
        let after = try await engine.list()
        guard !after.processes.contains(where: { $0.pid == UInt32(child.processIdentifier) }) else {
            throw NSError(domain: "Tiny", code: 3, userInfo: [NSLocalizedDescriptionKey: "Exited test child still present"])
        }
        guard let systemCPU = after.systemUsage.cpuPercent, (0...100).contains(systemCPU),
              let used = after.systemUsage.memoryUsedBytes, let total = after.systemUsage.memoryTotalBytes,
              total > 0, used <= total else {
            throw NSError(domain: "Tiny", code: 5, userInfo: [NSLocalizedDescriptionKey: "Invalid whole-machine usage sample"])
        }
        print("PASS: \(first.processes.count) real processes; own PID \(ownPID); owned child appeared and exited; detail PID \(detail.process.pid); first CPU unmeasured \(!first.cpuMeasured)")
        print("System CPU \(systemCPU)% (all cores); RAM \(used)/\(total) bytes")
    }
}
