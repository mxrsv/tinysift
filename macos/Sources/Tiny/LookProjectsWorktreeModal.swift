import SwiftUI
import TinyEngine

// The Review modal of one agent worktree on the Projects page (spec 2026-12-04-projects-page D13; mock `clean-action` state `wtmodal`):
// its title over `<project> · worktree · <size>`, a quiet box with what moving it does (to the Trash; git forgets it, so Put Back
// restores the files only), its status and its folder, and a foot with its tick and `Done`. It has no Trash button of its own: like the
// project modal it only ticks and closes, and `Clean` is the one way to the Trash. A locked worktree shows its reason instead of the
// first two lines and a lock in place of the tick. Esc and a click outside close it (the Review modal shell).
//
// Public API
//   LookProjectsWorktreeModal(worktree:projects:)   the card for one worktree; the page hosts it in `lookReviewModal`

struct LookProjectsWorktreeModal: View {
    let worktree: ProjectsModel.WorktreeRow
    let projects: ProjectsState
    let close: () -> Void

    private var size: String { worktree.bytes.map(CleanFigure.sizeText) ?? "Measuring…" }

    var body: some View {
        LookReviewModalCard(title: worktree.title, width: LookReviewModalLayout.largeFilesWidth,
                            subtitle: "\(worktree.repo) · worktree · \(size)", spoken: "\(worktree.title), worktree details",
                            refocusKey: AnyHashable(worktree.id), onClose: close) {
            LookCategoryTile(symbol: "arrow.triangle.branch", size: Theme.LookSize.detailTile, radius: Theme.Radius.row)
        } trailing: {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                if let reason = worktree.lockReason, worktree.locked {
                    fact("lock", reason)
                } else {
                    fact("trash", "Moves to the Trash")
                    fact("arrow.clockwise", "Git forgets it, so Put Back restores the files only")
                }
                fact("clock", worktree.status)
                fact("folder", ProjectsModel.abbreviate(worktree.id, home: NSHomeDirectory()), middle: true)
            }
            .font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
            .padding(.vertical, Theme.Space.s2).padding(.horizontal, Theme.Space.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lookSurface(.card(.toned), in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        } footer: {
            HStack(spacing: Theme.Space.s2) {
                tick
                Text(footText).font(.scaled(.second)).foregroundStyle(Theme.Look.ink2).numerals().lineLimit(1)
                Spacer()
                LookButton(title: "Done", action: close)
            }
        }
    }

    private var footText: String {
        if worktree.locked { return "Locked · \(size)" }
        return "\(worktree.ticked ? "Ticked for Clean" : "Not ticked") · \(size)"
    }

    /// The tick (a click toggles it, as on the row), or a lock for a worktree that cannot go.
    @ViewBuilder private var tick: some View {
        if worktree.locked {
            Image(systemName: "lock").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
        } else {
            LookTickBox(mark: worktree.ticked ? .on : .off, pickCircle: true, compact: true)
                .contentShape(Rectangle())
                .statsActivatable(cornerRadius: Theme.Radius.control) { projects.toggle(worktree: worktree.id) }
                .accessibilityLabel(worktree.ticked ? "Untick for Clean" : "Tick for Clean")
        }
    }

    private func fact(_ symbol: String, _ text: String, middle: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Image(systemName: symbol).font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
            Text(text).lineLimit(middle ? 1 : nil).truncationMode(.middle).fixedSize(horizontal: false, vertical: !middle)
        }
    }
}
