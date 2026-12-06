import SwiftUI
import TinyEngine

// The Login Items table (spec D6, D9; mock `table()`): one rounded well with the `Open at login` and `In the background` header
// rows, owners with several items as quiet sub-headers, and one row per item: logo, name over a second line, `Starts`, `Running`
// and a switch. No column header row. An item that is off stays in place, dimmed; a locked switch stays in place, dimmed, says why on
// hover and answers a press with a toast (Inferred). Names and lines that do not fit are cut and shown whole in the tooltip.
//
// Public API
//   LookLoginItemsTable(page:changing:toggle:)   the table

struct LookLoginItemsTable: View {
    let page: LoginItemsPage
    /// The items whose change runs now: their switch shows a spinner in its own frame.
    let changing: [String: LoginItemsState.Direction]
    let toggle: (String) -> Void

    var body: some View {
        VStack(spacing: Theme.Space.s1) {
            ForEach(Array(page.lines.enumerated()), id: \.element.id) { index, line in
                switch line {
                case .group(let section, let count, let locked):
                    LookLoginItemsGroupRow(section: section, count: count, locked: locked).padding(.top, index == 0 ? 0 : Theme.Space.s1)
                case .owner(let owner):
                    LookLoginItemsOwnerRow(owner: owner)
                case .item(let row, let standalone):
                    LookLoginItemRow(row: row, standalone: standalone, busy: changing[row.id] != nil) { toggle(row.id) }
                }
            }
        }
        .padding(Theme.Space.s2)
        .lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: LoginItemsMetrics.tableRadius))
    }
}

/// `Open at login` or `In the background`: its symbol, its name, and at the right `N only in System Settings · N items`.
struct LookLoginItemsGroupRow: View {
    let section: LoginItemRow.Section
    let count: Int
    let locked: Int

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: section == .openAtLogin ? "macwindow" : "gearshape.2").font(.icon(.medium)).foregroundStyle(Theme.Look.ink3)
                .frame(width: LoginItemsMetrics.logoColumn, alignment: .center).accessibilityHidden(true)
            Text(section == .openAtLogin ? LoginItemsCopy.openAtLogin : LoginItemsCopy.background).font(.scaled(.lead, .title))
                .foregroundStyle(Theme.Look.ink).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Space.s3)
            HStack(spacing: Theme.LookSize.captionGap) {
                if section == .background, locked > 0 {
                    Text(LoginItemsCopy.onlyInSettings(locked))
                    Text("·")
                }
                Text("\(count)").font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.ink).numerals()
                Text(LoginItemsCopy.items(count))
            }
            .font(.scaled(.body)).foregroundStyle(Theme.Look.ink3).lineLimit(1).fixedSize()
            .padding(.trailing, Theme.Space.s1)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LoginItemsMetrics.groupRow)
        .accessibilityElement(children: .combine)
    }
}

/// An owner with several background items: its logo, its name, its note and `N items`, over its rows.
struct LookLoginItemsOwnerRow: View {
    let owner: LoginItemsOwner

    var body: some View {
        let note = LoginItemsOwnerNote.of(owner.state, hasName: owner.state != .unknown, actionable: owner.actionable)
        HStack(spacing: 0) {
            LoginItemLogo(path: owner.iconPath, state: owner.state, named: owner.state != .unknown, side: LoginItemsMetrics.ownerLogo)
                .frame(width: LoginItemsMetrics.logoColumn, alignment: .center)
            Text(owner.name).font(.scaled(.label, .title)).foregroundStyle(Theme.Look.ink2).lineLimit(1).truncationMode(.tail)
                .help(owner.name)
            Spacer(minLength: Theme.Space.s3)
            HStack(spacing: Theme.LookSize.captionGap) {
                if let note {
                    LoginItemsNoteText(note: note)
                    Text("·")
                }
                Text(LoginItemsCopy.count(owner.count))
            }
            .font(.scaled(.body)).foregroundStyle(Theme.Look.ink3).lineLimit(1).fixedSize()
            .padding(.trailing, Theme.Space.s1)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LoginItemsMetrics.ownerRow)
        .padding(.top, Theme.Space.s1)
        .accessibilityElement(children: .combine)
    }
}

/// `App is gone` (orange with its triangle where a switch works under it) or `No app owns it` (quiet).
private struct LoginItemsNoteText: View {
    let note: LoginItemsOwnerNote

    var body: some View {
        if note.warns {
            HStack(spacing: Theme.Space.s1) {
                Image(systemName: "exclamationmark.triangle").font(.icon(.small)).accessibilityHidden(true)
                Text(note.text)
            }
            .foregroundStyle(Theme.Look.warning)
        } else {
            Text(note.text)
        }
    }
}

/// One item: logo (standalone rows only), name over its second line, `Starts`, `Running`, the switch.
struct LookLoginItemRow: View {
    let row: LoginItemRow
    let standalone: Bool
    let busy: Bool
    let toggle: () -> Void

    var body: some View {
        let line = LoginItemsSecondLine.of(row, standalone: standalone)
        HStack(spacing: 0) {
            Group {
                if standalone {
                    LoginItemLogo(path: row.iconPath, state: row.ownerState, named: row.ownerName != nil, side: LoginItemsMetrics.logo)
                } else {
                    Color.clear.frame(width: LoginItemsMetrics.logo, height: LoginItemsMetrics.logo)
                }
            }
            .frame(width: LoginItemsMetrics.logoColumn, alignment: .center)
            VStack(alignment: .leading, spacing: LoginItemsMetrics.lineGap) {
                Text(row.name).font(.scaled(.lead, .value)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail).help(row.name)
                second(line)
            }
            .padding(.trailing, Theme.Space.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(row.on ? 1 : Theme.Look.offShare)
            Text(LoginItemsCopy.starts(row.start, on: row.on)).font(.scaled(.label)).foregroundStyle(row.on ? Theme.Look.ink2 : Theme.Look.ink3)
                .lineLimit(1).frame(width: LoginItemsMetrics.startsColumn, alignment: .leading)
            HStack(spacing: Theme.LookSize.captionGap) {
                if row.running {
                    Circle().fill(Theme.Look.ok).frame(width: LoginItemsMetrics.runningDot, height: LoginItemsMetrics.runningDot)
                    Text(LoginItemsCopy.runningWord)
                }
            }
            .font(.scaled(.label)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
            .frame(width: LoginItemsMetrics.runningColumn, alignment: .leading)
            LoginItemSwitch(row: row, busy: busy, toggle: toggle)
                .frame(width: LoginItemsMetrics.switchColumn, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: LoginItemsMetrics.row)
        .lookSurface(.card(.toned), in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .accessibilityElement(children: .contain)
    }

    private func second(_ line: LoginItemsSecondLine) -> some View {
        HStack(spacing: Theme.Space.s1) {
            if let warning = line.warning {
                Image(systemName: "exclamationmark.triangle").font(.icon(.small)).foregroundStyle(Theme.Look.warning).accessibilityHidden(true)
                Text(warning).foregroundStyle(Theme.Look.warning).fixedSize()
                Text("·")
            }
            if let note = line.note {
                Text(note).fixedSize()
                Text("·")
            }
            Text(line.text).truncationMode(.middle).help(line.text)
        }
        .font(.scaled(.body)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
    }
}

/// An item's or owner's logo: the app's own icon; a dashed app where the app is gone; a question mark where no app owns it.
struct LoginItemLogo: View {
    let path: String?
    let state: FfiLoginItemOwnerState
    let named: Bool
    let side: CGFloat

    var body: some View {
        ItemIcon(source: source, size: CGSize(width: side, height: side))
    }

    private var source: ItemIconSource {
        if !named || state == .unknown { return .symbol("questionmark.app") }
        if state == .gone { return .symbol("app.dashed") }
        guard let path else { return .symbol(ItemIcon.missingAppSymbol) }
        return .app(bundlePath: path)
    }
}

/// The row's switch (`LookSwitchStyle`): the real state read back. While its change runs, a spinner in the switch's own frame; a
/// locked switch is dimmed in place, says why on hover and answers a press with a toast.
struct LoginItemSwitch: View {
    let row: LoginItemRow
    let busy: Bool
    let toggle: () -> Void

    var body: some View {
        let track = Theme.LookSize.switchTrack
        if busy {
            Capsule().fill(Theme.Look.quiet).frame(width: track.width, height: track.height)
                .overlay { ProgressView().controlSize(.mini) }
                .accessibilityElement(children: .ignore).accessibilityLabel(row.name).accessibilityValue("Changing")
        } else if let lock = row.lock {
            Toggle(row.name, isOn: .constant(row.on)).toggleStyle(LookSwitchStyle()).labelsHidden().disabled(true)
                .allowsHitTesting(false).accessibilityHidden(true)
                .contentShape(Rectangle())
                .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.control, action: toggle))
                .help(LoginItemsCopy.lockedHelp(lock))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.name)
                .accessibilityValue(row.on ? "On, locked" : "Off, locked")
                .accessibilityHint(LoginItemsCopy.lockedHelp(lock))
                .accessibilityAddTraits(.isButton)
        } else {
            Toggle(row.name, isOn: Binding(get: { row.on }, set: { _ in toggle() })).toggleStyle(LookSwitchStyle()).labelsHidden()
                .handCursor()
        }
    }
}
