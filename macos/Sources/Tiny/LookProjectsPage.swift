import SwiftUI
import TinyEngine

// The Projects page (spec 2026-12-04-projects-page; mock `index.html` state `results`): one row per project's build output with when
// it was last touched, a sleeping flag and a tick; the toolbar's Clean takes exactly what is ticked. Before a scan and while one
// runs the page is a hub (as Browsers'); a scan with nothing found says so. The page draws `ProjectsModel`'s rows and `ProjectsState`'s
// ticks; nothing here runs a cleanup except `ProjectsState.requestClean`, Clean's one path (fresh preview, confirmation, run).
//
// Public API
//   LookProjectsPage(state:)   the page, behind `ProjectsPageSwitch`

struct LookProjectsPage: View {
    let state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var projects: ProjectsState { state.projects }

    var body: some View {
        let totals = projects.totals
        VStack(alignment: .leading, spacing: 0) {
            LookPageToolbar(title: AppState.Screen.projects.title, primary: primary(totals), status: {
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
            if showsHub {
                hub
            } else {
                results(totals)
            }
        }
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
        .lookReviewModal(isOpen: projects.selectedProject != nil, onClose: { projects.select(nil) }) { modal }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: projects.phase)
    }

    // MARK: Toolbar

    private var scanHeld: String? {
        if projects.isScanning { return "Scanning…" }
        if projects.cleaning { return "Wait for the Clean to finish." }
        return state.runningWrite(besides: .clean).map(RunningScan.waitFor)
    }

    private func status(_ totals: ProjectsModel.Totals) -> String {
        switch projects.phase {
        case .idle: return "Not scanned yet"
        case .scanning: return projects.waitingForClean ? "Waiting for Smart Clean" : "Scanning…"
        case .failed: return "Scan failed"
        case .ready:
            if projects.cleaning { return "Cleaning…" }
            if totals.allProjects == 0 { return "No projects found" }
            return "Ready to review"
        }
    }

    private func primary(_ totals: ProjectsModel.Totals) -> LookToolbarPrimary? {
        guard projects.phase == .ready, totals.cleanableProjects > 0 else { return nil }
        if projects.cleaning {
            return LookToolbarPrimary(title: "Cleaning…", symbol: "trash.fill", enabled: false, help: "Cleaning", tile: Theme.Look.pageTile(.projects)) {}
        }
        let held = projects.cleanHeld
        return LookToolbarPrimary(title: "Clean", figure: CleanFigure(bytes: totals.pickedBytes), symbol: "trash.fill",
                                  enabled: held == nil, help: held, tile: Theme.Look.pageTile(.projects)) { requestClean() }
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
            Text(failure != nil ? "Could not read your projects" : scanning ? (projects.waitingForClean ? "Waiting for Smart Clean's scan…" : "Scanning your projects…") : empty ? "No projects found"
                 : "Find your projects' build output")
                .font(.scaled(LookScanHeroLayout.titleStep, .title)).lineLimit(1).accessibilityAddTraits(.isHeader)
            Text(failure ?? (empty ? "Nothing in node_modules, target, .next, Pods, build folders or virtualenvs was found."
                 : "Checks your project folders for node_modules, target, .next, Pods, build folders and virtualenvs. Nothing is removed until you clean."))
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
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            LookProjectsSummary(totals: totals, cleanedBytes: projects.cleanedBytes)
            LookProjectsFilter(projects: projects, totals: totals)
            LookProjectsList(projects: projects)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Detail modal

    @ViewBuilder private var modal: some View {
        if let project = projects.selectedProject {
            LookProjectsModal(project: project, projects: projects)
        }
    }
}
