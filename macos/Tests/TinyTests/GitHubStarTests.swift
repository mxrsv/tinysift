import Foundation

private actor ToolRuns {
    private(set) var arguments: [[String]] = []
    func record(_ run: [String]) { arguments.append(run) }
}

/// The in-app star: what it asks `gh` to do, and when the page opens instead. `gh` is a fake; nothing is starred.
@MainActor enum GitHubStarTests {
    static func run() async throws {
        try await ghStarsOnce()
        try await failureOpensThePage()
        try noToolOpensThePage()
        try await realRunnerReadsTheExit()
        try await theInviteAsksOnce()
        print("PASS: 5 GitHub star checks (gh stars the repository once, a failed gh opens the page, no gh opens the page, the runner reads the exit status, the invite asks once)")
    }

    private static func ghStarsOnce() async throws {
        let runs = ToolRuns()
        var opened = 0
        let model = GitHubStar(tool: URL(filePath: "/fake/gh"), run: { _, arguments in await runs.record(arguments); return true },
                               openPage: { opened += 1 }, defaults: freshDefaults())
        let first = model.star()
        try check(model.star() == nil, "a click while starring runs nothing")
        await first?.value
        try check(model.state == .starred && opened == 0, "gh's success ends starred without a browser")
        try check(model.star() == nil, "a starred row runs nothing again")
        let sent = await runs.arguments
        try check(sent == [GitHubStar.arguments] && sent[0].contains("PUT") && sent[0].contains("user/starred/mxrsv/tinysift"),
                  "gh is asked once to star this repository")
    }

    private static func failureOpensThePage() async throws {
        var opened = 0
        let model = GitHubStar(tool: URL(filePath: "/fake/gh"), run: { _, _ in false }, openPage: { opened += 1 }, defaults: freshDefaults())
        await model.star()?.value
        try check(model.state == .openedPage && opened == 1, "a signed-out or offline gh opens the page")
    }

    private static func noToolOpensThePage() throws {
        var opened = 0
        let model = GitHubStar(tool: nil, run: { _, _ in true }, openPage: { opened += 1 }, defaults: freshDefaults())
        try check(model.star() == nil && opened == 1 && model.state == .idle, "without gh the click opens the page")
    }

    private static func realRunnerReadsTheExit() async throws {
        let succeeded = await GitHubStar.runTool(URL(filePath: "/usr/bin/true"), [])
        let failed = await GitHubStar.runTool(URL(filePath: "/usr/bin/false"), [])
        let missing = await GitHubStar.runTool(URL(filePath: "/nonexistent/gh"), [])
        try check(succeeded && !failed && !missing, "only a clean exit counts as starred")
    }

    private static func freshDefaults() -> UserDefaults {
        let name = "tinysift.star-checks"
        UserDefaults().removePersistentDomain(forName: name)
        return UserDefaults(suiteName: name)!
    }

    private static func theInviteAsksOnce() async throws {
        let defaults = freshDefaults()
        let model = GitHubStar(tool: URL(filePath: "/fake/gh"), run: { _, _ in true }, openPage: {}, defaults: defaults)
        try check(model.invites, "a new install is asked")
        await model.star()?.value
        try check(model.invites, "the thanks stays on screen")
        let next = GitHubStar(tool: nil, run: { _, _ in true }, openPage: {}, defaults: defaults)
        try check(!next.invites, "a later launch does not ask again")
        let dismissed = GitHubStar(tool: nil, run: { _, _ in true }, openPage: {}, defaults: freshDefaults())
        dismissed.dismiss()
        try check(!dismissed.invites, "a dismissed invite is gone")
    }
}
