import SwiftUI
import TinyEngine

// The Projects page's parts under the toolbar (the hero is LookProjectsHero.swift): the All / Sleeping chips, the sorted
// rows and the detail modal of one project. Rows sort by size, largest first, with no header to resort (D8); a row click ticks all
// of that project's cleanable folders and its unlocked worktrees, the chevron opens its detail. Under a project row sit its agent
// worktrees, indented one step on the same grid (D12, D15; mock `clean-action` `.row.wtr`): a click ticks the worktree, a locked one
// shows a lock whose hover gives the app's reason and does nothing, the chevron opens the worktree's modal. Figures come from
// `ProjectsModel`, so the hero, the strip, the sidebar mark and the button add up the same ticked folders and worktrees.

struct LookProjectsFilter: View {
    let projects: ProjectsState
    let totals: ProjectsModel.Totals

    var body: some View {
        HStack {
            LookSegmented(items: [
                .init(id: ProjectsModel.Filter.all, title: "All", count: "\(totals.allProjects)"),
                .init(id: ProjectsModel.Filter.sleeping, title: "Sleeping", count: "\(totals.sleepingProjects)")
            ], picked: projects.filter, label: "Projects") { projects.setFilter($0) }
            Spacer(minLength: Theme.Space.s2)
            if projects.hiddenPicks > 0 || projects.hiddenWorktreePicks > 0 {
                hiddenLine
            } else {
                Text("Sleeping: untouched for 90 days or more").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            }
        }
    }

    /// `N picked · 1 project, 2 worktrees hidden by filter`, then `Show` (back to All) and `Clear` (unticks what the filter hides).
    private var hiddenLine: some View {
        HStack(spacing: Theme.Space.s2) {
            Text(hiddenText).font(.scaled(.caption)).foregroundStyle(Theme.Look.warning).lineLimit(1).truncationMode(.tail)
            LookButton(title: "Show", height: LookToolbarLayout.control) { projects.setFilter(.all) }.help("Show every project")
            LookButton(title: "Clear", height: LookToolbarLayout.control) { projects.clearHidden() }
                .help("Untick what this filter hides").disabled(projects.cleaning)
        }
        .fixedSize()
    }

    private var hiddenText: String {
        let picked = totals.pickedProjects + totals.pickedWorktrees
        var hidden: [String] = []
        if projects.hiddenPicks > 0 { hidden.append("\(projects.hiddenPicks) project\(projects.hiddenPicks == 1 ? "" : "s")") }
        if projects.hiddenWorktreePicks > 0 {
            hidden.append("\(projects.hiddenWorktreePicks) worktree\(projects.hiddenWorktreePicks == 1 ? "" : "s")")
        }
        return "\(picked) picked · \(hidden.joined(separator: ", ")) hidden by filter"
    }
}

struct LookProjectsList: View {
    let projects: ProjectsState
    /// A worktree row's chevron: opens that worktree's modal.
    let openWorktree: (String) -> Void

    var body: some View {
        let rows = projects.rows
        // Every row's bar is relative to the page's largest row, a worktree's too.
        let largest = max(1, rows.map { max($0.bytes, $0.worktrees.compactMap(\.bytes).max() ?? 0) }.max() ?? 1)
        let statuses = projects.worktreeStatuses
        LazyVStack(spacing: Theme.Space.s1) {
            if rows.isEmpty {
                Text("No sleeping projects").font(.scaled(.base)).foregroundStyle(Theme.Look.ink3).frame(maxWidth: .infinity).padding(.top, Theme.Space.s4)
            }
            ForEach(rows) { row in
                LookProjectRow(row: row, share: Double(row.bytes) / Double(largest), eco: eco(row), toggle: { projects.toggle(row: row) },
                               open: { projects.select(row.id) })
                ForEach(row.worktrees) { worktree in
                    LookWorktreeRow(worktree: worktree, status: statuses[worktree.id], share: Double(worktree.bytes ?? 0) / Double(largest),
                                    toggle: { projects.toggle(worktree: worktree.id) }, open: { openWorktree(worktree.id) })
                }
            }
        }
    }

    private func eco(_ row: ProjectsModel.Row) -> ProjectsModel.Eco {
        projects.projects.first { $0.root == row.id }.map(ProjectsModel.eco) ?? .other
    }
}

extension ProjectsState {
    /// The listed worktrees' statuses by folder, for their state dots.
    var worktreeStatuses: [String: FfiWorktreeStatus] {
        attached.values.joined().reduce(into: [:]) { $0[$1.row.id] = $1.row.status }
    }
}

/// The state dot of a worktree, as the project rows colour theirs: merged and last change green, a change git or a session may still
/// need orange, a live session blue, a tool-managed folder red.
enum LookWorktreeDot {
    static func color(_ status: FfiWorktreeStatus?) -> Color {
        guard let status else { return Theme.Look.ink3 }
        switch status {
        case .merged, .lastChange: return Theme.Look.ok
        case .activeSession: return Theme.Look.action
        case .managed: return Theme.Look.critical
        default: return Theme.Look.warning
        }
    }
}

/// One agent worktree under its project: a tick or a lock, a quiet tile with its tool's logo, its title over its folder, its state, a
/// grey bar, its size and the chevron to its modal.
private struct LookWorktreeRow: View {
    let worktree: ProjectsModel.WorktreeRow
    let status: FfiWorktreeStatus?
    let share: Double
    let toggle: () -> Void
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        let size = worktree.bytes.map(CleanFigure.sizeText) ?? (worktree.unmeasurable ? "–" : "…")
        HStack(spacing: Theme.Space.s3) {
            mark
            tile
            VStack(alignment: .leading, spacing: 0) {
                Text(worktree.title).font(.scaled(.base)).foregroundStyle(worktree.locked ? Theme.Look.ink3 : Theme.Look.ink)
                    .lineLimit(1).truncationMode(.middle)
                Text("\(ProjectsModel.abbreviate(worktree.id, home: NSHomeDirectory())) · worktree").font(.scaled(.second))
                    .foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Theme.Space.s1) {
                Circle().fill(LookWorktreeDot.color(status)).frame(width: Theme.LookSize.runDot, height: Theme.LookSize.runDot)
                Text(worktree.status).font(.scaled(.second)).foregroundStyle(Theme.Look.ink2).lineLimit(1).truncationMode(.tail)
            }
            .help(worktree.status)
            .frame(width: 130, alignment: .leading)
            LookBar(share: share).frame(width: Theme.LookSize.tableBarWidth)
            Text(size).font(.scaled(.base, .value)).foregroundStyle(worktree.locked || worktree.bytes == nil ? Theme.Look.ink3 : Theme.Look.ink)
                .numerals().lineLimit(1).frame(width: 80, alignment: .trailing)
            Button(action: open) {
                Image(systemName: "chevron.right").font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
            }
            .buttonStyle(.handPlain).help("Details").accessibilityLabel("Details of \(worktree.title)")
        }
        .padding(.leading, Theme.Space.s6 + Theme.Space.s2).padding(.trailing, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
        .frame(minHeight: Theme.LookSize.stackedRow + 6)
        .background { RoundedRectangle(cornerRadius: Theme.Radius.control).fill(hovering && !worktree.locked ? Theme.Look.hover : .clear) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .modifier(WorktreeActivation(locked: worktree.locked, action: toggle))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(worktree.title), worktree, \(size), \(worktree.status)\(worktree.lockReason.map { ", \($0)" } ?? "")")
        .accessibilityAddTraits(worktree.locked ? [] : .isButton)
    }

    /// The round tick, or for a locked worktree a lock whose hover says why.
    @ViewBuilder private var mark: some View {
        if let reason = worktree.lockReason, worktree.locked {
            Image(systemName: "lock").font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
                .frame(width: Theme.LookSize.pickCircle, height: Theme.LookSize.pickCircle).help(reason).accessibilityHidden(true)
        } else {
            LookTickBox(mark: worktree.ticked ? .on : .off, pickCircle: true)
        }
    }

    /// A small quiet tile: the tool's logo, or the branch glyph when no tool is known.
    private var tile: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous).fill(Theme.Look.hover)
            .frame(width: 24, height: 24)
            .overlay {
                if let tool = worktree.tool {
                    ToolLogo(tool: tool, size: 14, brand: true)
                } else {
                    Image(systemName: "arrow.triangle.branch").font(.icon(.small)).foregroundStyle(Theme.Look.ink2)
                }
            }
            .accessibilityHidden(true)
    }
}

/// A tickable worktree row activates on click, Return and Space; a locked one does nothing.
private struct WorktreeActivation: ViewModifier {
    let locked: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if locked { content } else { content.statsActivatable(cornerRadius: Theme.Radius.control, action: action) }
    }
}

private struct LookProjectRow: View {
    let row: ProjectsModel.Row
    let share: Double
    let eco: ProjectsModel.Eco
    let toggle: () -> Void
    let open: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            LookTickBox(mark: mark, pickCircle: true).disabled(row.tick == .disabled)
            LookCategoryTile(symbol: eco.symbol, size: 24, tone: eco.tone)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                Text(row.detail + worktreeNote).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Theme.Space.s1) {
                Circle().fill(dot).frame(width: Theme.LookSize.runDot, height: Theme.LookSize.runDot).help(ProjectsModel.markName(row.mark))
                Text(row.when).font(.scaled(.second)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
            }
            .frame(width: 130, alignment: .leading)
            LookBar(share: share).frame(width: Theme.LookSize.tableBarWidth)
            Text(CleanFigure.sizeText(row.bytes)).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).numerals().lineLimit(1)
                .frame(width: 80, alignment: .trailing)
            Button(action: open) {
                Image(systemName: "chevron.right").font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
            }
            .buttonStyle(.handPlain).help("Details").accessibilityLabel("Details of \(row.name)")
        }
        .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
        .frame(minHeight: Theme.LookSize.stackedRow + 6)
        .background { RoundedRectangle(cornerRadius: Theme.Radius.control).fill(hovering ? Theme.Look.hover : .clear) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Radius.control, action: toggle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), \(CleanFigure.sizeText(row.bytes)), \(ProjectsModel.markName(row.mark)), \(row.when)")
        .accessibilityAddTraits(.isButton)
    }

    /// ` · 2 worktrees` when the project has some (mock `what` line).
    private var worktreeNote: String {
        row.worktrees.isEmpty ? "" : " · \(row.worktrees.count) worktree\(row.worktrees.count == 1 ? "" : "s")"
    }

    private var mark: SmartCleanCard.Mark {
        switch row.tick {
        case .on: .on
        case .mixed: .mixed
        case .off, .disabled: .off
        }
    }

    private var dot: Color {
        switch row.mark {
        case .sleeping: Theme.Look.ok
        case .active: Theme.Look.action
        case .unproven: Theme.Look.warning
        case .kept: Theme.Look.critical
        }
    }
}

struct LookProjectsModal: View {
    let project: FfiProject
    let projects: ProjectsState

    var body: some View {
        let folders = ProjectsModel.folders(project, ticked: projects.ticked)
        let cleanable = folders.filter { $0.candidateID != nil }
        let on = cleanable.filter(\.ticked)
        let close = { projects.select(nil) }
        LookReviewModalCard(title: project.name, width: LookReviewModalLayout.largeFilesWidth,
                            subtitle: "\(CleanFigure.sizeText(project.totalBytes)) · \(project.outputs.count) folder\(project.outputs.count == 1 ? "" : "s")",
                            spoken: "\(project.name), details", refocusKey: AnyHashable(project.root), onClose: close) {
            LookCategoryTile(symbol: ProjectsModel.eco(project).symbol, size: Theme.LookSize.detailTile, radius: Theme.Radius.row,
                             tone: ProjectsModel.eco(project).tone)
        } trailing: {
            EmptyView()
        } content: {
            // The Smart Clean Review modal's spacing (RM7): the reason in a sunk box, then rows on the modal's row height with their own hover.
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                CleanReviewLookFacts(facts: [CleanReviewFact(symbol: "clock", text: lastActivity)]).environment(\.cleanReviewStyle, .modal)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(folders) { folder in LookProjectFolderRow(folder: folder, line: line(of: folder)) {
                        if let id = folder.candidateID { projects.toggle(folder: id) }
                    } }
                }
            }
            .padding(.top, Theme.Space.s1)
        } footer: {
            HStack {
                Text("\(on.count) of \(cleanable.count) · \(CleanFigure.sizeText(on.reduce(0) { $0 + $1.bytes }))")
                    .font(.scaled(.second)).foregroundStyle(Theme.Look.ink2).numerals()
                Spacer()
                LookButton(title: "Done", action: close)
            }
        }
    }

    /// What brings the folder back, after its place in the project when that is not just its name (`packages/web/node_modules`): the
    /// header already names the project, so its full path is not repeated.
    private func line(of folder: ProjectsModel.Folder) -> String {
        let inside = folder.id.hasPrefix(project.root + "/") ? String(folder.id.dropFirst(project.root.count + 1)) : folder.path
        return [inside == folder.kind ? nil : inside, folder.note].compactMap { $0 }.joined(separator: " · ")
    }

    private var lastActivity: String {
        ProjectsModel.whenText(project, now: projects.currentDate) == "Uncommitted" ? "Has uncommitted changes, so it counts as active."
            : project.lastActivityAt == nil ? "No activity could be read." : "Last touched \(ProjectsModel.whenText(project, now: projects.currentDate).lowercased())."
    }
}

/// One output folder of the project modal: the tick, its name over what brings it back, its size, on the Review modal's row height with the
/// row's hover, the whole row the hit area.
private struct LookProjectFolderRow: View {
    let folder: ProjectsModel.Folder
    let line: String
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            LookTickBox(mark: folder.ticked ? .on : .off, pickCircle: true, compact: true).disabled(folder.candidateID == nil)
            VStack(alignment: .leading, spacing: CleanReviewRowView.lineGap) {
                Text(folder.kind).font(.scaled(.body)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.middle)
                Text(line).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(CleanFigure.sizeText(folder.bytes)).font(.scaled(.body, .text)).foregroundStyle(Theme.Look.ink).numerals().lineLimit(1).fixedSize()
        }
        .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1).frame(minHeight: Theme.LookSize.modalRow)
        .background(hovering ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Radius.row, action: toggle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(folder.kind), \(line), \(CleanFigure.sizeText(folder.bytes))")
        .accessibilityValue(folder.ticked ? "ticked" : "not ticked")
        .accessibilityAddTraits(.isToggle)
    }
}
