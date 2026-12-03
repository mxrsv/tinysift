import SwiftUI

/// The card's measures: the tick, logo, status and size columns, and the heights of the title, header, group, row and footer. Layout only.
private enum AgentWorktreesLayout {
    static let tickWidth: CGFloat = 19
    static let logoWidth: CGFloat = 18
    static let statusWidth: CGFloat = 112
    static let sizeWidth: CGFloat = 58
    static let titleHeight: CGFloat = 32
    static let headerHeight: CGFloat = 30
    static let groupHeight: CGFloat = 32
    static let rowHeight: CGFloat = 31
    static let footerHeight: CGFloat = 46
    static let emptyMinimumHeight: CGFloat = 60
    static let logoSize: CGFloat = 16
    static let statusLogoSize: CGFloat = 12
}

/// Agent worktrees: one card beside Sessions, grouped by repo; a group's box ticks the rows it can take and its size is theirs;
/// a row shows its tool's logo, its branch, its status and its size, and a locked row a lock whose hover names why.
/// The footer counts what is ticked and draws `Move to Trash <size>`, which waits for sizes; while a move runs the button counts it,
/// and after one that left rows the footer's left side names why.
struct AgentWorktreesCard: View {
    let model: AgentWorktreesModel
    var toggle: (String) -> Void = { _ in }
    var toggleGroup: (String) -> Void = { _ in }
    /// Move to Trash: asks for confirmation (`AgentWorktreesState.requestMove`).
    var move: () -> Void = {}

    var body: some View {
        AgentWorktreesSurface {
            VStack(alignment: .leading, spacing: 0) {
                title
                switch model.phase {
                case .listed where !model.groups.isEmpty:
                    table
                    footer
                case .listed: line(AgentWorktreesCopy.none)
                case .noGit: line(AgentWorktreesCopy.noGit)
                case .failed: line(AgentWorktreesCopy.failed)
                case .waiting: line("")
                }
            }
            // Beside Sessions the card takes the row's height; its rows scroll under the fixed header and footer.
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private var title: some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: "arrow.triangle.branch").font(.icon(.medium)).foregroundStyle(Theme.Look.ink2).accessibilityHidden(true)
            Text(verbatim: AgentWorktreesCopy.title).font(.scaled(.heading, weight: .medium)).foregroundStyle(Theme.Look.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if model.phase == .listed {
                Text(verbatim: "\(model.count)").font(.scaled(.body, weight: .medium)).numerals().foregroundStyle(Theme.Look.ink3)
            }
        }
        .frame(height: AgentWorktreesLayout.titleHeight)
        .padding(.horizontal, Theme.Space.s1)
    }

    private func line(_ text: String) -> some View {
        Text(verbatim: text).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
            .frame(maxWidth: .infinity, minHeight: AgentWorktreesLayout.emptyMinimumHeight)
    }

    private var table: some View {
        VStack(spacing: 0) {
            header
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(model.groups) { group in
                        groupRow(group).padding(.top, Theme.Space.s1)
                        ForEach(group.rows) { row($0) }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var header: some View {
        HStack(spacing: Theme.Space.s2) {
            Color.clear.frame(width: AgentWorktreesLayout.tickWidth + AgentWorktreesLayout.logoWidth + Theme.Space.s2)
            Text(verbatim: "Branch").frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: "Status").frame(width: AgentWorktreesLayout.statusWidth, alignment: .leading)
            Text(verbatim: "Size").frame(width: AgentWorktreesLayout.sizeWidth, alignment: .trailing)
        }
        .font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink3)
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: AgentWorktreesLayout.headerHeight)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
        .accessibilityHidden(true)
    }

    private func groupRow(_ group: AgentWorktreeGroup) -> some View {
        let mark = model.groupMark(group)
        return HStack(spacing: Theme.Space.s2) {
            Group {
                if group.selectable.isEmpty {
                    lock(AgentWorktreesCopy.groupLocked)
                } else {
                    Toggle("Select every worktree of \(group.name) that can go", sources: [
                        Binding(get: { mark != .off }, set: { _ in toggleGroup(group.id) }),
                        Binding(get: { mark == .on }, set: { _ in }),
                    ], isOn: \.self)
                    .tickBoxToggleStyle().labelsHidden().handCursor()
                }
            }
            .frame(width: AgentWorktreesLayout.tickWidth + AgentWorktreesLayout.logoWidth + Theme.Space.s2, alignment: .leading)
            HStack(spacing: Theme.Space.s2) {
                Text(verbatim: group.name).font(.scaled(.body, weight: .medium)).foregroundStyle(Theme.Look.ink)
                Text(verbatim: group.rows.count == 1 ? "1 worktree" : "\(group.rows.count) worktrees")
                    .font(.scaled(.body)).foregroundStyle(Theme.Look.ink3)
            }
            .lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
            size(model.groupBytes(group), empty: group.selectable.isEmpty)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: AgentWorktreesLayout.groupHeight)
        .background(Theme.Look.hover, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
    }

    private func row(_ row: AgentWorktreeRow) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Group {
                if let reason = row.lockReason {
                    lock(reason)
                } else {
                    Toggle("Select \(row.title)", isOn: Binding(get: { model.ticked.contains(row.id) }, set: { _ in toggle(row.id) }))
                        .tickBoxToggleStyle().labelsHidden().handCursor()
                }
            }
            .frame(width: AgentWorktreesLayout.tickWidth, alignment: .leading)
            Group {
                if let tool = row.tool { ToolLogo(tool: tool, size: AgentWorktreesLayout.logoSize, brand: true) }
            }
            .frame(width: AgentWorktreesLayout.logoWidth)
            Text(verbatim: row.title).font(.scaled(.body, weight: .medium)).foregroundStyle(row.locked ? Theme.Look.ink3 : Theme.Look.ink)
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
            status(row).frame(width: AgentWorktreesLayout.statusWidth, alignment: .leading)
            size(row.bytes, empty: false)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: AgentWorktreesLayout.rowHeight)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func status(_ row: AgentWorktreeRow) -> some View {
        HStack(spacing: Theme.Space.s1) {
            switch row.status {
            case .merged:
                Image(systemName: "checkmark.circle.fill").font(.icon(.small)).foregroundStyle(Theme.Look.ok).accessibilityHidden(true)
            case .activeSession:
                if let tool = row.tool { ToolLogo(tool: tool, size: AgentWorktreesLayout.statusLogoSize, brand: true) }
            default:
                EmptyView()
            }
            Text(verbatim: row.statusText).font(.scaled(.body))
                .foregroundStyle(row.status == .merged || row.status == .activeSession ? Theme.Look.ink2 : Theme.Look.ink3)
        }
        .lineLimit(1)
    }

    /// A size, or nothing while it is measured; a group with nothing it can take shows none.
    private func size(_ bytes: UInt64?, empty: Bool) -> some View {
        Text(verbatim: empty ? "" : bytes.map(ResourceFormat.fileBytes) ?? "")
            .font(.scaled(.body, weight: .medium)).numerals().foregroundStyle(Theme.Look.ink2).lineLimit(1)
            .frame(width: AgentWorktreesLayout.sizeWidth, alignment: .trailing)
    }

    private func lock(_ reason: String) -> some View {
        Image(systemName: "lock").font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
            .frame(width: LookTickBox.side, height: LookTickBox.side)
            .help(reason).accessibilityLabel("Locked: \(reason)")
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.s3) {
            note
            Spacer(minLength: 0)
            // An Agents page has no filled button of its own (LV-B1), so Move to Trash is the quiet face there.
            LookButton(title: buttonTitle, kind: .quiet, height: Theme.LookSize.cardFilledButton, action: move)
                .disabled(!model.canMove)
        }
        .padding(.horizontal, Theme.Space.s1)
        .frame(height: AgentWorktreesLayout.footerHeight)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
        .padding(.top, Theme.Space.s2)
    }

    /// The last move's line, or the count of what is ticked.
    @ViewBuilder private var note: some View {
        if let problem = model.problem {
            Text(verbatim: problem).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).lineLimit(1).truncationMode(.tail).help(problem)
        } else {
            Text(verbatim: model.selectionText).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
        }
    }

    /// `Move to Trash <size>`; the size waits while a ticked row is measured (UG-W12); a running move counts its worktrees.
    private var buttonTitle: String {
        if let moving = model.moving { return AgentWorktreesMoveCopy.moving(moving) }
        guard let bytes = model.selectedBytes, !model.selected.isEmpty else { return AgentWorktreesCopy.move }
        return "\(AgentWorktreesCopy.move) \(ResourceFormat.fileBytes(bytes))"
    }
}

/// The card's surface: the look card, where the card sits in the right column under the limits (
/// task 12, owner item 19: restyled only).
private struct AgentWorktreesSurface<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content.padding(Theme.Space.s3).frame(maxWidth: .infinity, alignment: .topLeading).lookCard()
    }
}

/// Move to Trash from the window: the state builds the confirmation, `ConfirmDialog` shows it over the window, and its
/// answer goes back once. With no window to hold the dialog nothing moves.
@MainActor enum AgentWorktreesPageActions {
    static func requestMove(_ worktrees: AgentWorktreesState) {
        worktrees.requestMove { copy, id in
            ConfirmDialog.confirmMove(copy, unavailable: { worktrees.confirmationUnavailable(id: id) },
                                      finish: { worktrees.finishConfirmation($0, id: id) })
        }
    }
}
