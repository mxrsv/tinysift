import SwiftUI
import TinyEngine

// The Projects page's parts under the toolbar: the summary (what Clean takes, what stays), the All / Sleeping chips, the sorted
// rows and the detail modal of one project. Rows sort by size, largest first, with no header to resort (D8); a row click ticks all
// of that project's cleanable folders, the chevron opens its detail. Figures come from `ProjectsModel`, so the hero, the strip, the
// sidebar mark and the button add up the same ticked folders.

struct LookProjectsSummary: View {
    let totals: ProjectsModel.Totals
    let cleanedBytes: UInt64?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text(cleanedBytes == nil ? "Ready to clean" : "Cleaned").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                let figure = CleanFigure(bytes: cleanedBytes ?? totals.pickedBytes)
                Text(figure.value).font(.scaled(.hero, .title)).numerals().lineLimit(1)
                Text(figure.unit).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
                Text("\(totals.pickedProjects) of \(totals.cleanableProjects) projects").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                    .padding(.leading, Theme.Space.s1)
            }
            LookStackedBar(segments: segments, gap: 2, minimum: 4)
                .frame(height: Theme.LookSize.rowBar * 2)
            HStack(spacing: Theme.Space.s3) {
                legend("Clean takes", totals.pickedBytes, Theme.Look.action)
                legend("Stays", totals.staysBytes, Theme.Look.track)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var segments: [LookStackedBar.Segment] {
        let whole = Double(max(1, totals.pickedBytes + totals.staysBytes))
        return [.init(name: "Clean takes", value: CleanFigure.sizeText(totals.pickedBytes), share: Double(totals.pickedBytes) / whole, color: Theme.Look.action),
                .init(name: "Stays", value: CleanFigure.sizeText(totals.staysBytes), share: Double(totals.staysBytes) / whole, color: Theme.Look.track)]
    }

    private func legend(_ name: String, _ bytes: UInt64, _ color: Color) -> some View {
        HStack(spacing: Theme.Space.s1) {
            Circle().fill(color).frame(width: Theme.LookSize.runDot, height: Theme.LookSize.runDot)
            Text(name).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            Text(CleanFigure.sizeText(bytes)).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.ink).numerals()
        }
    }
}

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
            if projects.hiddenPicks > 0 {
                Text("\(projects.hiddenPicks) ticked project\(projects.hiddenPicks == 1 ? "" : "s") hidden by this filter")
                    .font(.scaled(.caption)).foregroundStyle(Theme.Look.warning)
            } else {
                Text("Sleeping: untouched for 90 days or more").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            }
        }
    }
}

struct LookProjectsList: View {
    let projects: ProjectsState

    var body: some View {
        let rows = projects.rows
        let largest = max(1, rows.map(\.bytes).max() ?? 1)
        ScrollView {
            VStack(spacing: Theme.Space.s1) {
                if rows.isEmpty {
                    Text("No sleeping projects").font(.scaled(.base)).foregroundStyle(Theme.Look.ink3).frame(maxWidth: .infinity).padding(.top, Theme.Space.s4)
                }
                ForEach(rows) { row in
                    LookProjectRow(row: row, share: Double(row.bytes) / Double(largest), eco: eco(row), toggle: { projects.toggle(row: row) },
                                   open: { projects.select(row.id) })
                }
            }
        }
        .scrollIndicators(.never)
    }

    private func eco(_ row: ProjectsModel.Row) -> ProjectsModel.Eco {
        projects.projects.first { $0.root == row.id }.map(ProjectsModel.eco) ?? .other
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
                Text(row.detail).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.middle)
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
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(lastActivity).font(.scaled(.second)).foregroundStyle(Theme.Look.ink2)
                    .padding(.vertical, Theme.Space.s2).overlay(alignment: .bottom) { LookHairline() }
                ForEach(folders) { folder in
                    HStack(spacing: Theme.Space.s2) {
                        LookTickBox(mark: folder.ticked ? .on : .off, pickCircle: true, compact: true).disabled(folder.candidateID == nil)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(folder.kind).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.middle)
                            Text("\(folder.path) · \(folder.note)").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.middle)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(CleanFigure.sizeText(folder.bytes)).font(.scaled(.base, .value)).numerals().lineLimit(1)
                    }
                    .padding(.vertical, Theme.Space.s1).contentShape(Rectangle())
                    .statsActivatable(cornerRadius: Theme.Radius.control) { if let id = folder.candidateID { projects.toggle(folder: id) } }
                }
            }
        } footer: {
            HStack {
                Text("\(on.count) of \(cleanable.count) · \(CleanFigure.sizeText(on.reduce(0) { $0 + $1.bytes }))")
                    .font(.scaled(.second)).foregroundStyle(Theme.Look.ink2).numerals()
                Spacer()
                LookButton(title: "Done", action: close)
            }
        }
    }

    private var lastActivity: String {
        ProjectsModel.whenText(project, now: projects.currentDate) == "Uncommitted" ? "Has uncommitted changes, so it counts as active."
            : project.lastActivityAt == nil ? "No activity could be read." : "Last touched \(ProjectsModel.whenText(project, now: projects.currentDate).lowercased())."
    }
}
