import Foundation

/// Stars TinySift's repository from About & Support. Where the person has the GitHub CLI (`gh`) signed in, one click stars it
/// with their account; the app never reads or keeps the sign-in. Anywhere else the click opens the repository page.
/// Nothing runs and nothing contacts GitHub until the person clicks.
@MainActor final class GitHubStar: ObservableObject {
    enum State: Equatable {
        case idle, starring, starred
        /// `gh` is there but did not star (signed out, offline), so the page was opened instead.
        case openedPage
    }

    /// Runs `gh` and says whether it exited cleanly.
    typealias Run = @Sendable (URL, [String]) async -> Bool

    /// Shared, so leaving Settings does not forget the star or start a second run.
    static let shared = GitHubStar()

    nonisolated static let page = URL(string: "https://github.com/mxrsv/tinysift")!
    nonisolated static let arguments = ["api", "--hostname", "github.com", "--method", "PUT", "user/starred/mxrsv/tinysift", "--silent"]
    /// An app opened from Finder has no shell `PATH`, so `gh` is looked for where its installers put it.
    nonisolated static let installPaths = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/opt/local/bin/gh",
                                           NSHomeDirectory() + "/.local/bin/gh"]

    /// Set once the person clicks Star or dismisses the invite, so a finished clean asks once only.
    nonisolated static let askedKey = "githubStarAsked"

    @Published private(set) var state = State.idle
    @Published private(set) var asked: Bool
    private let defaults: UserDefaults
    let tool: URL?
    private let run: Run
    private let openPage: @MainActor () -> Void

    init(tool: URL? = installPaths.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(filePath: $0) },
         run: @escaping Run = GitHubStar.runTool,
         openPage: @escaping @MainActor () -> Void = { SupportNavigation.open(GitHubStar.page) },
         defaults: UserDefaults = .standard) {
        self.defaults = defaults
        asked = defaults.bool(forKey: Self.askedKey)
        self.tool = tool
        self.run = run
        self.openPage = openPage
    }

    func dismiss() {
        asked = true
        defaults.set(true, forKey: Self.askedKey)
    }

    @discardableResult func star() -> Task<Void, Never>? {
        guard state == .idle || state == .openedPage else { return nil }
        dismiss()
        guard let tool else { openPage(); return nil }
        state = .starring
        return Task { [run] in
            if await run(tool, Self.arguments) {
                state = .starred
            } else {
                state = .openedPage
                openPage()
            }
        }
    }

    nonisolated static func runTool(_ tool: URL, _ arguments: [String]) async -> Bool {
        await Task.detached { exitsCleanly(tool, arguments) }.value
    }

    /// Gives `gh` 15 seconds, so a dead network cannot leave the row waiting.
    private nonisolated static func exitsCleanly(_ tool: URL, _ arguments: [String]) -> Bool {
        let child = Process()
        child.executableURL = tool
        child.arguments = arguments
        // Nothing from the app's own environment, so a stray `GH_TOKEN` cannot pick the account that stars. `gh` finds its
        // sign-in under `HOME` and in the keychain of `USER`.
        child.environment = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        child.terminationHandler = { _ in done.signal() }
        guard (try? child.run()) != nil else { return false }
        guard done.wait(timeout: .now() + 15) == .success else { child.terminate(); return false }
        return child.terminationStatus == 0
    }
}
