#if TINY_SNAPSHOTS
import Foundation
import TinyEngine

/// Fixture worktrees: three repos, sixteen rows, one of each status, Merged rows ticked; and the move's states built
/// from them. Nothing reads the Mac or moves anything. Sizes are in decimal gigabytes.
enum AgentWorktreesFixture {
    private static let gigabyte: Double = 1_000_000_000
    private static let home = "/Users/me"

    private struct Spec {
        let repo: String
        let title: String
        let tool: AgentTool
        let status: FfiWorktreeStatus
        let gigabytes: Double
    }

    private static let specs: [Spec] = [
        Spec(repo: "sample-deck", title: "agent/hero-motion", tool: .claudeCode, status: .merged, gigabytes: 3.12),
        Spec(repo: "sample-deck", title: "agent/fix-pricing-table", tool: .claudeCode, status: .merged, gigabytes: 2.84),
        Spec(repo: "sample-deck", title: "agent/og-images", tool: .codex, status: .merged, gigabytes: 2.61),
        Spec(repo: "sample-deck", title: "agent/rewrite-nav", tool: .claudeCode, status: .lastChange(days: 9), gigabytes: 2.48),
        Spec(repo: "sample-deck", title: "agent/live-prompt-v2", tool: .codex, status: .lastChange(days: 12), gigabytes: 2.35),
        Spec(repo: "sample-deck", title: "agent/a11y-pass", tool: .claudeCode, status: .uncommitted, gigabytes: 2.22),
        Spec(repo: "sample-deck", title: "agent/deck-export", tool: .claudeCode, status: .activeSession, gigabytes: 2.17),
        Spec(repo: "sample-deck", title: "agent/pricing-copy", tool: .codex, status: .activeSession, gigabytes: 1.86),
        Spec(repo: "tinysift-core", title: "agent/scan-speed", tool: .claudeCode, status: .merged, gigabytes: 3.90),
        Spec(repo: "tinysift-core", title: "agent/fix-ffi-progress", tool: .codex, status: .merged, gigabytes: 3.41),
        Spec(repo: "tinysift-core", title: "agent/clean-prune", tool: .claudeCode, status: .unpushed, gigabytes: 2.96),
        Spec(repo: "tinysift-core", title: "agent/limit-reader", tool: .claudeCode, status: .activeSession, gigabytes: 2.58),
        Spec(repo: "my-app", title: "agent/login-form", tool: .claudeCode, status: .merged, gigabytes: 0.74),
        Spec(repo: "my-app", title: "agent/dark-mode", tool: .codex, status: .lastChange(days: 14), gigabytes: 0.66),
        Spec(repo: "my-app", title: "(detached) 3f9c2e1", tool: .claudeCode, status: .detachedCommits, gigabytes: 0.58),
        Spec(repo: "my-app", title: "~/.codex/worktrees/a1b2", tool: .codex, status: .managed(by: .codex), gigabytes: 0.41),
    ]

    /// The listed card with every size measured.
    static var listed: AgentWorktreesModel { model(measuredRepos: nil) }

    /// Sizes still being read: the first repo's are in, the rest show none, and the button waits.
    static var measuring: AgentWorktreesModel { model(measuredRepos: ["sample-deck"]) }

    static let none = AgentWorktreesModel(phase: .listed, sized: true)
    static let noGit = AgentWorktreesModel(phase: .noGit)
    /// Git ran and failed (map cell Agents / Error): the card's one line, `Worktrees could not be listed`.
    static let failedList = AgentWorktreesModel(phase: .failed("git worktree list failed"))

    /// Move to Trash pressed on the listed card: the six Merged rows, with their repos.
    static var confirmation: ConfirmationCopy? {
        let model = listed
        return model.selectedBytes.map { AgentWorktreesMoveCopy.confirmation(model.selectedByRepo, bytes: $0) }
    }

    /// Moving the six Merged rows, two in: those two have left and the button counts the third.
    static var moving: AgentWorktreesModel {
        var model = listed
        let merged = model.selected.map(\.id)
        model.moving = AgentWorktreesModel.Moving(total: merged.count, done: 2)
        model.remove(Set(merged.prefix(2)))
        return model
    }

    /// After that move, read again: `agent/og-images` stayed because a file appeared in it, so it is Uncommitted now; the five moved
    /// rows left, nothing is ticked, and one line says why the row stayed.
    static var partial: AgentWorktreesModel {
        let model = listed
        let merged = model.selected
        guard let stayed = merged.first(where: { $0.title == "agent/og-images" }) else { return model }
        let report = FfiWorktreeMoveReport(results: merged.map { row in
            FfiWorktreeMoveResult(path: row.id, outcome: row.id == stayed.id ? .locked(status: .uncommitted) : .moved)
        }, pruneFailures: [], stopped: nil)
        let moved = Set(merged.map(\.id)).subtracting([stayed.id])
        let groups = model.groups.compactMap { group -> AgentWorktreeGroup? in
            let rows = group.rows.filter { !moved.contains($0.id) }.map { row in
                row.id == stayed.id ? AgentWorktreeRow(id: row.id, title: row.title, branch: row.branch, head: row.head, tool: row.tool,
                                                     status: .uncommitted, bytes: row.bytes) : row
            }
            return rows.isEmpty ? nil : AgentWorktreeGroup(id: group.id, name: group.name, rows: rows)
        }
        var after = AgentWorktreesModel(phase: .listed, groups: groups, ticked: [], sized: true)
        after.problem = AgentWorktreesMoveCopy.line(report, titles: [stayed.id: stayed.title])
        return after
    }

    private static func model(measuredRepos: Set<String>?) -> AgentWorktreesModel {
        var order: [String] = []
        for spec in specs where !order.contains(spec.repo) { order.append(spec.repo) }
        let groups = order.map { repo in
            AgentWorktreeGroup(id: "\(home)/Developer/\(repo)/.git", name: repo, rows: specs.filter { $0.repo == repo }.map { spec in
                let measured = measuredRepos?.contains(repo) ?? true
                return AgentWorktreeRow(id: "\(home)/Developer/\(repo)-worktrees/\(spec.title)", title: spec.title,
                                        branch: spec.title, head: "3f9c2e1aa0b1c2d3e4f5", tool: spec.tool, status: spec.status,
                                        bytes: measured ? UInt64(spec.gigabytes * gigabyte) : nil)
            })
        }
        let ticked = Set(groups.flatMap(\.rows).filter { $0.status == .merged }.map(\.id))
        return AgentWorktreesModel(phase: .listed, groups: groups, ticked: ticked, sized: measuredRepos == nil)
    }
}
#endif
