import SwiftUI
import TinyEngine

// One group's copies in the shared Review modal (mock `modal`, 400 pt): the keeper's name and its file icon, `3 files · 3,12 GB each`
// and the folder every copy shares, named once; a quiet box with the facts (what stays and why, that Undo puts the ticked copies back,
// how clones free their space); then one row per copy: the Keep radio, its tick, its path with the shared folder dropped, its date and
// note, and what it frees. Eight copies show, then `Show N more`. The foot ticks every copy and says how many and how much; Done
// closes it, as ×, Escape and the scrim do. After a run the rows only show.
//
// Public API
//   LookDuplicatesModal(group:page:)   the card

struct LookDuplicatesModal: View {
    let group: DuplicatesGroup
    let page: DuplicatesState
    /// `Show N more` was pressed.
    @State private var showsAll = false

    var body: some View {
        let shared = DuplicatesPaths.shared(group.members.map(\.path))
        let each = LargeFilesFigure(bytes: group.bytes, isExact: true).text
        let shown = showsAll ? group.members : Array(group.members.prefix(DuplicatesLimits.modalCopies))
        LookReviewModalCard(title: group.name, width: LookReviewModalLayout.smartCleanWidth,
                            subtitle: DuplicatesCopy.modalSubtitle(files: group.members.count, each: each, under: shared),
                            spoken: "\(group.name), \(DuplicatesCopy.copies(group.members.count))", refocusKey: AnyHashable(group.id),
                            onClose: page.closeDetails) {
            ItemIcon(source: .file(group.keeperMember?.path ?? ""), size: CGSize(width: DuplicatesMetrics.icon, height: DuplicatesMetrics.icon))
        } trailing: {
            EmptyView()
        } content: {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                facts
                VStack(spacing: 0) {
                    ForEach(shown, id: \.id) { member in
                        LookDuplicatesCopyRow(member: member, group: group, page: page, shared: shared)
                    }
                }
                if !showsAll, group.members.count > shown.count {
                    Text(DuplicatesCopy.showMore(group.members.count - shown.count)).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
                        .frame(maxWidth: .infinity).frame(height: Theme.LookSize.smallControl)
                        .statsActivatable(cornerRadius: Theme.Radius.row) { showsAll = true }
                        .accessibilityAddTraits(.isButton)
                }
            }
        } footer: {
            HStack(spacing: Theme.Space.s2) {
                let ticked = group.picked.count, all = group.tickable.count
                HStack(spacing: Theme.Space.s2) {
                    LookTickBox(mark: LookDuplicatesChips.mark(group.tick))
                    Text(DuplicatesCopy.modalFoot(ticked: ticked, of: all, figure: LargeFilesFigure(bytes: group.frees, isExact: group.isExact).text))
                        .font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).numerals().lineLimit(1)
                }
                .contentShape(Rectangle())
                .statsActivatable(cornerRadius: Theme.Radius.row) { page.setGroup(group.id, on: group.tick != .on) }
                .disabled(!page.canEdit || all == 0)
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
                Spacer(minLength: Theme.Space.s2)
                LookButton(title: DuplicatesCopy.done, action: page.closeDetails)
            }
        }
    }

    /// The quiet box (mock `fact`): the keeper's reason, Undo, and the clone line where the group has a clone family.
    private var facts: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            fact("folder", DuplicatesCopy.keepFact(group.reason))
            fact("arrow.uturn.backward", DuplicatesCopy.keepFact)
            if let clone = cloneFact { fact("info.circle", clone) }
        }
        .font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
        .padding(.vertical, Theme.Space.s2).padding(.horizontal, Theme.Space.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookSurface(.card(.toned), in: RoundedRectangle(cornerRadius: Theme.Radius.control))
    }

    private var cloneFact: String? {
        let together = group.figures.together
        if !together.isEmpty { return DuplicatesCopy.cloneFact(outside: true, count: together.count) }
        if group.members.contains(where: { $0.id != group.keeper && group.figures.copies[$0.id]?.lock == .sharesBlocksWithKept }) {
            return DuplicatesCopy.cloneFact(outside: false, count: 1)
        }
        return nil
    }

    private func fact(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Image(systemName: symbol).font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// One copy: the Keep radio, its tick, its path over its date and note, what it frees (`stays` for the keeper).
private struct LookDuplicatesCopyRow: View {
    let member: FfiDuplicateMember
    let group: DuplicatesGroup
    let page: DuplicatesState
    let shared: String?

    var body: some View {
        let isKeeper = member.id == group.keeper
        let tickable = group.figures.tickable(member.id)
        HStack(spacing: Theme.Space.s2) {
            radio(isKeeper)
            Group {
                if isKeeper {
                    Color.clear
                } else {
                    LookTickBox(mark: group.picked.contains(member.id) ? .on : .off, compact: true).disabled(!tickable)
                        .tickPress(enabled: tickable) { page.toggleCopy(member.id, in: group.id) }
                        .accessibilityHidden(true)
                }
            }
            .frame(width: DuplicatesMetrics.tickColumn)
            VStack(alignment: .leading, spacing: 0) {
                Text(DuplicatesPaths.within(member.path, shared: shared)).font(.scaled(.base)).foregroundStyle(Theme.Look.ink)
                    .lineLimit(1).truncationMode(.middle).help(linksHelp)
                Text(second(isKeeper)).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
                    .help(second(isKeeper))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(isKeeper ? DuplicatesCopy.staysTrailing : LargeFilesFigure(bytes: group.figures.alone(member.id), isExact: group.isExact).text)
                .font(.scaled(.base, .value)).foregroundStyle(isKeeper ? Theme.Look.ink3 : Theme.Look.ink).numerals().lineLimit(1)
        }
        .frame(minHeight: DuplicatesMetrics.copyRow)
        .contentShape(Rectangle())
        .disabled(!page.canEdit)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: group.picked.contains(member.id) ? "Leave out" : "Include") {
            if tickable, page.canEdit { page.toggleCopy(member.id, in: group.id) }
        }
    }

    /// `Keep this copy`: picking it asks core for the group's figures with that keeper (R5).
    private func radio(_ on: Bool) -> some View {
        ZStack {
            Circle().strokeBorder(on ? Theme.Look.ink : Theme.Look.ink3, lineWidth: 1.5)
            if on { Circle().fill(Theme.Look.ink).padding(Theme.Space.s1) }
        }
        .frame(width: DuplicatesMetrics.radio, height: DuplicatesMetrics.radio)
        .frame(width: DuplicatesMetrics.tickColumn, height: DuplicatesMetrics.tickColumn)
        .contentShape(Rectangle())
        .statsActivatable(cornerRadius: Theme.Radius.row) { page.makeKeeper(member.id, in: group.id) }
        .disabled(!page.canEdit || on)
        .help(DuplicatesCopy.keepThis)
        .accessibilityLabel(DuplicatesCopy.keepThis)
        .accessibilityValue(on ? "On" : "Off")
    }

    /// `Created 14 Aug 2025 · stays`, with the copy's note: a clone that frees nothing, a family that frees one copy together, a copy
    /// that shares its space outside the scan, its other links, or a keeper that changed since the scan.
    private func second(_ isKeeper: Bool) -> String {
        var parts: [String] = []
        if let created = DuplicatesCopy.created(member.created) { parts.append(created) }
        if isKeeper {
            let changed = page.lastRun?.skipped.contains { $0.groupID == group.id && $0.reason == .keeperChanged } == true
            parts.append(changed ? DuplicatesCopy.keeperChanged : DuplicatesCopy.staysTrailing)
        } else if group.figures.together.contains(member.id) {
            parts.append(DuplicatesCopy.cloneTogether)
        } else if let lock = group.figures.copies[member.id]?.lock {
            parts.append(lock == .sharesBlocksWithKept ? DuplicatesCopy.cloneLocked : DuplicatesCopy.sharesOutside)
        }
        if !member.otherLinks.isEmpty { parts.append(DuplicatesCopy.links(member.otherLinks.count)) }
        return parts.joined(separator: " · ")
    }

    /// The whole path, and every other link a tick moves with it.
    private var linksHelp: String {
        ([DuplicatesPaths.display(member.path)] + member.otherLinks.map { DuplicatesPaths.display($0) }).joined(separator: "\n")
    }
}
