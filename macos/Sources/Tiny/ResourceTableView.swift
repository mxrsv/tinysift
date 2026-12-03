import SwiftUI

/// Table B of the CPU, RAM and Battery screens: the shared list beside the shared pane. It holds what a page chooses (selection, sort,
/// search) and the last detail of the selection, so a process that exits shows as ended and nothing jumps.
struct ResourceTableView: View {
    let page: ResourcePage
    let table: ResourceTable
    let actions: ActionState
    /// When the table's sample was taken: the pane's memory of the selection follows it.
    let sampledAt: Date?
    /// The app a popover row opened the window on.
    var opened: String?
    /// Why there is no list, in place of rows.
    var listError: String?
    /// What stands in place of rows when there is nothing to rank yet or nothing worth ranking (Battery).
    var emptyNote: String?
    /// The list is about to appear, so rows' shapes stand where it will be (Battery's first seconds).
    var pending = false
    @State private var selection: ResourceRowID?
    @State private var sort: StatsSortKey?
    @State private var query = ""
    @State private var lastDetail: StatsDetail?

    private struct Moment: Equatable {
        let sampledAt: Date?
        let selection: ResourceRowID?
        let hasRows: Bool
    }

    var body: some View {
        let rows = table.rows(for: page)
        Group {
            if rows.isEmpty {
                placeholder
            } else {
                StatsListDetailSplit(showsPane: !StatsTable.sections(rows, query: query, sort: nil).isEmpty) {
                    StatsList(title: page.listTitle, titleChip: page == .battery, rows: rows, sortOptions: page.sorts,
                              sort: Binding { sort ?? page.defaultSort } set: { sort = $0 },
                              query: StatsPagesSwitch.removesListSearch(of: page) ? nil : $query,
                              columns: page.scope.map { StatsColumnTitles(name: $0, value: "", other: "CPU") },
                              selection: $selection) { row in
                        ResourceRowMenu(id: row.id, table: table, actions: actions) { selection = row.id }
                    }
                } pane: {
                    pane
                }
            }
        }
        .onChange(of: Moment(sampledAt: sampledAt, selection: selection, hasRows: !rows.isEmpty), initial: true) {
            selection = ResourceTable.selection(current: selection, opened: opened.map(ResourceRowID.group), rows: rows, sort: sort ?? page.defaultSort)
            // The pane outlives its row: each sample's detail of the selection stays until the row is gone.
            if let selection, let detail = table.detail(of: selection, page: page) { lastDetail = detail }
        }
        .onChange(of: opened) {
            if let opened, rows.contains(where: { $0.id == .group(opened) }) { selection = .group(opened) }
        }
    }

    private var placeholder: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            if page == .battery { StatsLabelChip(text: page.listTitle) } else { Text(page.listTitle).font(.scaled(.lead, weight: .semibold)) }
            if let note = listError ?? emptyNote { Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2) }
            if pending, listError == nil { StatsListSkeleton().padding(.top, Theme.Space.s1) }
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .statsSurface()
    }

    @ViewBuilder private var pane: some View {
        if let selection, let detail = table.detail(of: selection, page: page), let target = table.target(of: selection) {
            let plan = ResourceActions(target: target, running: actions.isRunning)
            StatsDetailPane(detail: detail, requestQuit: plan.quit.map { quit in { quit(actions) } },
                            requestForceQuit: plan.forceQuit.map { force in { force(actions) } }, unavailable: plan.reason)
        } else if let lastDetail {
            StatsDetailPane(detail: ResourceTable.ended(lastDetail))
        } else {
            Color.clear.statsSurface()
        }
    }
}

/// A row's `⋯` and right-click menu. `AppQuit.resolve` asks LaunchServices, so it runs when an item is chosen, never for every
/// row on each sample; a refusal it finds then shows on the pane's buttons, because choosing an item selects the row.
private struct ResourceRowMenu: View {
    let id: ResourceRowID
    let table: ResourceTable
    let actions: ActionState
    let select: () -> Void

    private var blocked: Bool {
        if actions.isRunning { return true }
        if case .process(let process)? = table.target(of: id) { return ActionCopy.eligibility(process) != nil }
        return false
    }

    var body: some View {
        if let pid = table.pid(of: id) { Button("Copy PID") { Finder.copy(String(pid)) } }
        Divider()
        Button("Quit…") { choose(\.quit) }.disabled(blocked)
        Button("Force Quit…") { choose(\.forceQuit) }.disabled(blocked)
    }

    private func choose(_ action: KeyPath<ResourceActions, ((ActionState) -> Void)?>) {
        select()
        guard let target = table.target(of: id) else { return }
        ResourceActions(target: target, running: actions.isRunning)[keyPath: action]?(actions)
    }
}
