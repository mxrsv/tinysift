import SwiftUI
import TinyEngine

/// The action row under a picked list (UG-PO7, the mock's `af`): the picked row's name, `Details ›` and `Quit <app>`, both quiet buttons
/// (FU56). Nothing is drawn in it while nothing is picked, at the same height, so the list above never moves. A long name gives way
/// first down to a bar's width, then inside Quit's own label; Details always shows whole.
struct PopoverPickActions: View {
    let model: PopoverActionRowModel?
    let details: () -> Void
    let quit: (AppQuitTarget) -> Void

    var body: some View {
        PopoverActionLine {
            if let model {
                Text(model.name).font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(minWidth: PopoverMetrics.barWidth, alignment: .leading).layoutPriority(-1)
                Spacer(minLength: Theme.Space.s2)
                LookButton(title: "Details", symbol: "chevron.right", height: PopoverMetrics.control, action: details)
                    .help("Open \(model.name) in the window").fixedSize().layoutPriority(1)
                if let target = model.quit {
                    LookButton(title: model.quitTitle, height: PopoverMetrics.control) { quit(target) }
                        .disabled(model.busy)
                        .help(model.blocker?.text ?? "")
                }
            } else {
                Spacer(minLength: 0)
            }
        }
    }
}

/// The action row on the app's live state: the picked app's Quit resolved as the window resolves it, once per pick (it asks
/// LaunchServices, so never per redraw), from the group whose lead process is the one picked; Quit cannot act while another action runs
/// or another question waits for its answer (one at a time, `ActionState.blocker`).
struct PopoverLiveActions: View {
    let page: PopoverPage
    let pick: PopoverPick?
    let state: AppState
    let actions: PopoverActions
    let pageActions: PopoverPageActions
    @State private var resolved = ResolvedQuit()

    var body: some View {
        // Resolved in the same pass as the pick, so Quit never appears a frame after Details and moves it.
        let resolution = resolved.resolution(for: pick) { group.map(AppQuit.resolve) }
        PopoverPickActions(model: PopoverActionRowModel(pick: pick, resolution: resolution, blocker: state.actions.blocker),
                           details: details, quit: { _ in quit() })
    }

    /// The picked app's group now, only while its lead is still the process picked.
    private var group: AppGroup? {
        guard let pick, let id = pick.group else { return nil }
        return state.groups.first { $0.id == id && $0.popoverLead == pick.key }
    }

    private func details() {
        guard let pick else { return }
        pageActions.open(pick.row, on: page)
    }

    /// Resolved again from the group now: the request copies the target as the question opens.
    private func quit() {
        if let group { actions.quitApp(group) }
    }
}

/// The last pick's Quit resolution, kept across redraws: a new sample redraws the row, a new pick resolves again.
@MainActor private final class ResolvedQuit {
    private var pick: PopoverPick?
    private var resolution: AppQuit.Resolution?

    func resolution(for pick: PopoverPick?, resolve: () -> AppQuit.Resolution?) -> AppQuit.Resolution? {
        if pick != self.pick {
            self.pick = pick
            resolution = pick == nil ? nil : resolve()
        }
        return resolution
    }
}

/// The window's result line (`ActionToast`) over the foot of the popover's page, for the popover's own Quit (UG-PO8): the running line,
/// then its outcome, until dismissed; a transient line, so nothing under it moves.
struct PopoverResultLine: View {
    let banner: ActionState.Banner?
    let dismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            if let banner {
                ActionToast(banner: banner, dismiss: dismiss)
                    .padding(.horizontal, Theme.Space.s2).padding(.bottom, Theme.Space.s2)
                    .transition(.footRise(reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .animation(reduceMotion ? nil : Theme.Motion.base, value: banner)
    }
}
