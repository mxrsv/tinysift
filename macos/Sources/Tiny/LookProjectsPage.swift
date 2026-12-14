import SwiftUI
import TinyEngine

// The Projects page (spec 2026-12-04-projects-page; mock `index.html` state `results`): one row per project's build output with when
// it was last touched, a sleeping flag and a tick; the hero's Clean button takes exactly what is ticked. Before a scan and while one
// runs the page is a hub (as Browsers'); a scan with nothing found says so. The page draws `ProjectsModel`'s rows and `ProjectsState`'s
// ticks; nothing here runs a cleanup except `ProjectsState.requestClean`, Clean's one path (fresh preview, confirmation, run).
//
// Public API
//   LookProjectsPage(state:)   the page, behind `ProjectsPageSwitch`

struct LookProjectsPage: View {
    let state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The hero has scrolled away: the folded line shows.
    @State private var folded = false

    private var projects: ProjectsState { state.projects }

    var body: some View {
        let totals = projects.totals
        VStack(alignment: .leading, spacing: 0) {
            LookPageToolbar(title: AppState.Screen.projects.title, status: {
                Text(status(totals))
            }, controls: {
                if projects.phase != .idle {
                    LookIconButton(symbol: "arrow.clockwise", label: "Scan Again", boxed: true, height: LookToolbarLayout.control) { projects.scan() }
                        .disabled(scanHeld != nil).help(scanHeld ?? "Scan Again")
                        .background {
                            LookShortcutButton(title: "Scan Again", key: KeyboardShortcut("r", modifiers: .command), enabled: scanHeld == nil) {
                                projects.scan()
                            }
                        }
                }
            })
            .padding(.horizontal, LookFrame.side)
            if showsHub {
                hub
                    .padding(.horizontal, LookFrame.side)
            } else {
                results(totals)
            }
        }
        .padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
        .lookReviewModal(isOpen: projects.selectedProject != nil || projects.openedWorktree != nil, onClose: closeModal) { modal }
        .lookFloatingNotice { runNotice }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: projects.phase)
        .animation(reduceMotion ? nil : Theme.Motion.base, value: projects.cleaning)
    }

    /// The Clean while it runs: its count and Stop, as Large Files and Duplicates draw their moves (`PageCleanRunNotice`).
    @ViewBuilder private var runNotice: some View {
        if let notice = projects.runNotice {
            LookFloatingNotice(mark: .running, title: notice.title,
                               actions: [LookNoticeAction(title: notice.stopTitle, enabled: notice.canStop, help: notice.stopHelp) { projects.stopClean() }],
                               announces: false)
        }
    }

    // MARK: Toolbar (the status and Scan Again; Clean lives in the hero)

    private var scanHeld: String? {
        if projects.isScanning { return "Scanning…" }
        if projects.cleaning { return "Wait for the Clean to finish." }
        return state.runningWrite(besides: .projects).map(RunningScan.waitFor)
    }

    private func status(_ totals: ProjectsModel.Totals) -> String {
        switch projects.phase {
        case .idle: return "Not scanned yet"
        case .scanning: return "Scanning…"
        case .failed: return "Scan failed"
        case .ready:
            if projects.cleaning { return "Cleaning…" }
            if totals.allProjects == 0 { return "No projects found" }
            return "Ready to review"
        }
    }

    private func requestClean() {
        projects.requestClean { copy, decide in
            ConfirmDialog.confirmMove(copy, unavailable: { decide(false) }, finish: decide)
        }
    }

    // MARK: Hub (idle, scanning, failed, nothing found)

    private var showsHub: Bool {
        switch projects.phase {
        case .idle, .scanning, .failed: true
        case .ready: projects.totals.allProjects == 0
        }
    }

    private var hub: some View {
        let scanning = projects.isScanning
        let empty = projects.phase == .ready
        let failure: String? = { if case .failed(let message) = projects.phase { message } else { nil } }()
        return VStack(spacing: Theme.Space.s3) {
            LookRingHub(phase: scanning ? .counting : failure != nil ? .flagged(.critical) : empty ? .done(freed: false) : .idle,
                        spoken: "Projects", symbol: AppState.Screen.projects.icon)
                .padding(.bottom, Theme.Space.s1)
            Text(failure != nil ? "Could not read your projects" : scanning ? "Scanning your projects…" : empty ? "No projects found"
                 : "Find your projects' build output and agent worktrees")
                .font(.scaled(LookScanHeroLayout.titleStep, .title)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Text(failure ?? (empty ? "Nothing in node_modules, target, .next, Pods, build folders, virtualenvs or agent worktrees was found."
                 : "Checks your project folders for node_modules, target, .next, Pods, build folders, virtualenvs and agent worktrees. Nothing is removed until you clean."))
                .font(.scaled(.base)).foregroundStyle(Theme.Look.ink2)
                .lineLimit(LookLargeFilesHub.sentenceLines).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
            if scanning {
                LookButton(title: "Stop", leading: "stop.fill") { projects.cancel() }
            } else {
                LookButton(title: empty ? "Scan Again" : "Start Scan", kind: .filled, leading: "magnifyingglass") { projects.scan() }
                    .disabled(scanHeld != nil).help(scanHeld ?? "")
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(height: LookScanHeroLayout.blockHeight, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Results

    private func results(_ totals: ProjectsModel.Totals) -> some View {
        ZStack(alignment: .top) {
            VStack(alignment: .leading, spacing: Theme.Space.s3) {
                LookProjectsHero(projects: projects, totals: totals, folded: false, clean: requestClean)
                    .background {
                        // The hero's foot in the page's own space: once it is above the top, the folded line shows.
                        GeometryReader { geometry in
                            Color.clear.preference(key: ProjectsHeroFoot.self, value: geometry.frame(in: .named(Self.space)).maxY)
                        }
                    }
                if let problem = projects.problem {
                    Text(verbatim: problem).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).lineLimit(2).truncationMode(.tail).help(problem)
                }
                LookProjectsFilter(projects: projects, totals: totals)
                LookProjectsList(projects: projects, openWorktree: { projects.openWorktree($0) })
            }
            .padding(.top, Theme.Space.s1)
            .padding(.bottom, projects.cleaning ? LookFloatingNotice.clearance : 0)
            // The side margin is inside the scroll, so its scroller sits at the window's edge and not on the rows.
            .padding(.horizontal, LookFrame.side)
            .lookTableScroll(rows: projects.rows.count + projects.rows.reduce(0) { $0 + $1.worktrees.count })
            if folded {
                LookProjectsHero(projects: projects, totals: totals, folded: true, clean: requestClean)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -Theme.Space.s2)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        .onPreferenceChange(ProjectsHeroFoot.self) { foot in
            let fold = foot < 0
            guard fold != folded else { return }
            withAnimation(reduceMotion ? nil : Theme.Motion.quick) { folded = fold }
        }
    }

    private static let space = "projects-page"

    // MARK: Detail modal

    private func closeModal() {
        projects.select(nil)
        projects.openWorktree(nil)
    }

    @ViewBuilder private var modal: some View {
        if let id = projects.openedWorktree, let worktree = projects.rows.flatMap(\.worktrees).first(where: { $0.id == id }) {
            LookProjectsWorktreeModal(worktree: worktree, projects: projects, close: closeModal)
        } else if let project = projects.selectedProject {
            LookProjectsModal(project: project, projects: projects)
        }
    }
}

/// The hero's foot in the page's space, for the folded line.
private struct ProjectsHeroFoot: PreferenceKey {
    static let defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = min(value, nextValue()) }
}
