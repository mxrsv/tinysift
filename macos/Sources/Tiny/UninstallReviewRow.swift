import SwiftUI
import TinyEngine

/// One group of the uninstall review: its title, what to expect, then its rows.
struct UninstallReviewGroup: View {
    let group: UninstallCopy.Group
    let items: [FfiUninstallItem]
    let uninstall: UninstallState
    /// The app is running or its state is unknown: nothing can move, so nothing toggles.
    let locked: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(group.title).font(.scaled(.body, weight: .semibold))
                if !group.subtitle.isEmpty {
                    Text(group.subtitle).font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, Theme.Space.s1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            // A grouped inset per section (D1), a hairline between rows.
            VStack(spacing: 0) {
                ForEach(items, id: \.itemId) { item in
                    UninstallReviewRow(item: item, group: group, uninstall: uninstall, locked: locked)
                    if item.itemId != items.last?.itemId { Divider().overlay(Theme.hairline).padding(.horizontal, Theme.Space.s3) }
                }
            }.padding(Theme.Space.s1).groupSurface()
        }
    }
}

/// Name, path, what it holds or why it never moves, a tag and the size. Selection goes through `UninstallState`.
struct UninstallReviewRow: View {
    let item: FfiUninstallItem
    let group: UninstallCopy.Group
    let uninstall: UninstallState
    let locked: Bool

    private var name: String { (item.path as NSString).lastPathComponent }
    private var included: Bool { uninstall.selection.contains(item.itemId) }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.s3) {
            control.frame(width: 18, height: 18).padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.scaled(.body, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(item.selectable && included ? Theme.text : Theme.textSecondary)
                Text(CleanReviewPresentation.abbreviate(item.path)).font(.scaled(.caption, design: .monospaced))
                    .foregroundStyle(Theme.textMuted).lineLimit(1).truncationMode(.middle).help(item.path)
                    .textSelection(.enabled)
                notes
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if let held = item.heldBy { Pill(text: CleanCopy.protectionPill(held)) }
                tag
            }
            Text(CleanCopy.bytes(item.sizeBytes)).font(.scaled(.body)).monospacedDigit().lineLimit(1)
                .foregroundStyle(Theme.textSecondary).frame(minWidth: 64, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Space.s3).padding(.vertical, 10)
        .accessibilityElement(children: .contain)
    }

    /// The app's own tick, always on: the new look's tick box.
    @ViewBuilder private var alwaysTick: some View {
        LookTickBox(mark: .on)
    }

    @ViewBuilder private var control: some View {
        if item.selectable, item.kind == .appBundle {
            // The app is always part of an uninstall: a solid tick, not a disabled box that reads as unavailable.
            alwaysTick
                .help("Always included").accessibilityLabel("\(name), always included")
        } else if item.selectable {
            Toggle("Move \(name), \(CleanCopy.bytes(item.sizeBytes))", isOn: Binding(
                get: { included }, set: { _ in uninstall.toggle(item.itemId) }))
                .tickBoxToggleStyle().labelsHidden().handCursor()
                .disabled(locked || uninstall.pendingConfirmation != nil)
        } else {
            Image(systemName: lockSymbol).font(.icon(.small, weight: .medium)).foregroundStyle(Theme.textMuted)
                .help("Never moved").accessibilityLabel("\(name) is never moved")
        }
    }

    private var lockSymbol: String {
        if item.heldBy != nil { return "lock.shield" }
        return group == .unchecked ? "exclamationmark.triangle" : "person.2"
    }

    @ViewBuilder private var notes: some View {
        if item.kind == .appBundle, item.selectable {
            Label("Always included", systemImage: "checkmark.circle").font(.scaled(.caption)).foregroundStyle(Theme.textSecondary)
        }
        if let held = item.heldBy {
            Label(CleanCopy.protection(held), systemImage: "lock.shield").font(.scaled(.caption))
                .foregroundStyle(CleanCopy.protectionIsPlainFact(held) ? Theme.textSecondary : Theme.warning.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let note = UninstallCopy.note(for: item) {
            Label(note, systemImage: item.ownership == .data ? "info.circle" : "lock").font(.scaled(.caption))
                .foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var tag: some View {
        switch group {
        case .yourData: StatusPill(group.tag, symbol: Severity.warning.symbol, tone: Theme.warning)
        case .app, .rebuilt: Pill(text: group.tag, tint: Theme.textSecondary)
        case .shown, .unchecked: Pill(text: group.tag, tint: Theme.textSecondary, fill: Theme.Soft.quiet)
        }
    }
}
