import SwiftUI

/// Settings' row kit, direction B of the 2026-11-20 mock (SW6): a group is a small
/// heading over separate rounded row cards, a row card holds an optional icon, a title, an optional quiet note and value, and one
/// control at its trailing end. No hairline divides one row from the next; the gap and the card's own fill do.

/// What leads a row: a symbol in a tone (a data category's tone, or quiet), or an agent tool's own logo.
enum SettingsIcon {
    case symbol(String, tone: Color = Theme.Look.ink3)
    case tool(AgentTool)

    /// A data category's identity tone and symbol on the pages that list them: CPU cyan, Memory purple, Network pink, Storage and
    /// Large Files indigo; every other page is quiet.
    static func screen(_ screen: AppState.Screen) -> SettingsIcon {
        switch screen {
        case .cpu: .symbol(screen.icon, tone: Theme.Look.Ramp.cpu(.main))
        case .memory: .symbol(screen.icon, tone: Theme.Look.memory)
        case .network: .symbol(screen.icon, tone: Theme.Look.Ramp.network(.main))
        case .storage, .largeFiles, .browsers: .symbol(screen.icon, tone: Theme.Look.Ramp.storage(.main))
        default: .symbol(screen.icon)
        }
    }
}

struct SettingsIconMark: View {
    let icon: SettingsIcon

    var body: some View {
        Group {
            switch icon {
            case .symbol(let name, let tone): Image(systemName: name).font(.icon(.medium)).foregroundStyle(tone)
            case .tool(let tool): ToolLogo(tool: tool)
            }
        }
        .frame(width: SettingsStyle.rowIcon, height: SettingsStyle.rowIcon)
        .accessibilityHidden(true)
    }
}

/// A page's group: a small semibold heading, then its rows 6 pt apart. `trailing` sits at the heading's far end (Permissions' `Check
/// Again`). A group with no heading is just its rows.
struct SettingsGroup<Content: View, Trailing: View>: View {
    var title: String?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsStyle.rowGap) {
            if let title {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
                    Text(title).font(.scaled(.body, weight: .semibold)).foregroundStyle(Theme.Look.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    trailing
                }
                .padding(.leading, Theme.Space.s1).padding(.bottom, SettingsStyle.headingGap)
            }
            // Mock `.form .g`, index.html:438: one card per group, its rows inside it with no card of their own.
            VStack(alignment: .leading, spacing: 0) { content }
                .environment(\.settingsGrouped, true)
                .padding(.horizontal, SettingsStyle.groupInset).padding(.vertical, SettingsStyle.groupPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lookSurface(.card, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        }
    }
}

extension SettingsGroup where Trailing == EmptyView {
    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content)
    }
}

/// The card every row sits on: the Look's card surface at the group radius, 52 pt at least.
struct SettingsCard<Content: View>: View {
    var alignment = VerticalAlignment.center
    @ViewBuilder var content: Content
    @Environment(\.settingsGrouped) private var grouped

    var body: some View {
        if grouped {
            // Look v2: the group is the card (`SettingsGroup`); a row is a 40 pt line in it (mock `.frow`, index.html:439).
            content
                .padding(.vertical, SettingsStyle.rowVertical)
                .frame(maxWidth: .infinity, minHeight: SettingsStyle.groupedRowMinHeight, alignment: .leading)
        } else {
            content
                .padding(.leading, SettingsStyle.rowLeading).padding(.trailing, SettingsStyle.rowTrailing)
                .padding(.vertical, SettingsStyle.rowVertical)
                .frame(maxWidth: .infinity, minHeight: SettingsStyle.rowMinHeight, alignment: .leading)
                .lookSurface(.card, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        }
    }
}

private struct SettingsGroupedKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The row sits in its group's one card (look v2), so it draws no card of its own.
    var settingsGrouped: Bool {
        get { self[SettingsGroupedKey.self] }
        set { self[SettingsGroupedKey.self] = newValue }
    }
}

/// One row: icon, title, a quiet note under it, a quiet value, and one control. `speaksTitle` is off where the control carries the
/// title and note for VoiceOver (a switch). `bare` draws the line without its card, for a row that adds its own pieces to it.
struct SettingsRow<Control: View>: View {
    var icon: SettingsIcon?
    let title: String
    var note: String?
    var value: String?
    var speaksTitle = true
    var dimmed = false
    var bare = false
    @ViewBuilder var control: Control

    var body: some View {
        Group { if bare { line } else { SettingsCard { line } } }.settingsFoundMark(title)
    }

    private var line: some View {
        HStack(spacing: Theme.Space.s3) {
            if let icon { SettingsIconMark(icon: icon) }
            VStack(alignment: .leading, spacing: SettingsStyle.noteGap) {
                Text(title).font(.scaled(.base, .text)).foregroundStyle(dimmed ? Theme.Look.ink3 : Theme.Look.ink)
                    .accessibilityHidden(!speaksTitle)
                if let note {
                    Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(!speaksTitle)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let value {
                Text(value).font(.scaled(.body)).monospacedDigit().foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
            control
        }
    }
}

extension SettingsRow where Control == EmptyView {
    init(icon: SettingsIcon? = nil, title: String, note: String? = nil, value: String? = nil, speaksTitle: Bool = true,
         dimmed: Bool = false, bare: Bool = false) {
        self.init(icon: icon, title: title, note: note, value: value, speaksTitle: speaksTitle, dimmed: dimmed, bare: bare,
                  control: { EmptyView() })
    }
}

/// Every preference switch owns the same row: the slim switch at the trailing end, its disabled look, and the whole row as its hit
/// area. `bare` draws the line without its card (Menu Bar's rows add a handle and a menu to it).
struct SettingsSwitchRow: View {
    let title: String
    @Binding var isOn: Bool
    var disabled = false
    var icon: SettingsIcon?
    var note: String?
    var bare = false

    var body: some View {
        SettingsRow(icon: icon, title: title, note: note, speaksTitle: false, dimmed: disabled, bare: bare) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(SettingsSwitchStyle()).fixedSize()
                .accessibilityHint(note ?? "")
        }
        .contentShape(Rectangle())
        .onTapGesture { if !disabled { isOn.toggle() } }
        .handCursor(!disabled)
        .disabled(disabled)
    }
}

/// A row that is one action: the whole card is the button, with an optional symbol at its end (`arrow.up.right` for a link that opens
/// outside the app). A row that cannot act reads dimmed.
struct SettingsActionRow: View {
    var icon: SettingsIcon?
    let title: String
    var trailing = "arrow.up.right"
    var label: String?
    let action: @MainActor () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        SettingsRow(icon: icon, title: title, speaksTitle: false, dimmed: !enabled) {
            Image(systemName: trailing).font(.icon(.small, weight: .semibold))
                .foregroundStyle(enabled ? Theme.Look.ink3 : Theme.Look.ink3.opacity(LookFieldDim.opacity))
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .modifier(LookActivation<Int>(enabled: enabled, cornerRadius: Theme.Radius.group) { action() })
        .accessibilityPress { if enabled { action() } }.accessibilityLabel(label ?? title).accessibilityAddTraits(.isButton)
    }
}

/// A quiet line outside a row: a failure, a reason, a state the page needs to say.
struct SettingsNote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The neutral button a row holds: the Look's quiet face. The page's one blue button is `PillButtonStyle(tone: .primary)`.
struct SettingsButton: View {
    let title: String
    let action: @MainActor () -> Void

    var body: some View {
        Button(title) { action() }.buttonStyle(PillButtonStyle())
    }
}

struct SettingsExternalButton: View {
    let title: String
    let action: @MainActor () -> Void

    var body: some View {
        Button { action() } label: {
            HStack(spacing: Theme.Space.s1) {
                Text(title)
                Image(systemName: "arrow.up.right").font(.icon(.micro, weight: .semibold))
            }
        }
        .buttonStyle(PillButtonStyle())
        .accessibilityLabel("\(title), opens outside TinySift")
    }
}

/// A row with a few steps to pick from: the Look's segmented control at the row's end.
struct SettingsChoiceRow<Value: Hashable>: View {
    var icon: SettingsIcon?
    let title: String
    var note: String?
    let values: [Value]
    let label: (Value) -> String
    let selection: Binding<Value>
    /// The steps cannot be picked: the Look's segmented control reads its own steps, not the environment.
    var disabled = false

    var body: some View {
        SettingsRow(icon: icon, title: title, note: note, dimmed: disabled) {
            LookSegmented(items: values.map { LookSegmented<Value>.Item(id: $0, title: label($0), enabled: !disabled) },
                          picked: selection.wrappedValue,
                          label: title, height: Theme.LookSize.control, font: .base) { selection.wrappedValue = $0 }
                .fixedSize()
        }
    }
}

/// A card that reports a state and holds a few lines and buttons under it (a permission): a coloured state icon, the title with its
/// state at the far end, then `content`. The state is a word as well as an icon, never colour alone.
struct SettingsStatusCard<Content: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let status: String
    @ViewBuilder var content: Content

    var body: some View {
        SettingsCard {
            HStack(alignment: .top, spacing: Theme.Space.s3) {
                Image(systemName: symbol).font(.icon(.medium)).foregroundStyle(tint)
                    .frame(width: SettingsStyle.rowIcon, height: SettingsStyle.rowIcon).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Space.s2) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
                        Text(title).font(.scaled(.body, weight: .medium)).foregroundStyle(Theme.Look.ink)
                        Spacer(minLength: Theme.Space.s2)
                        Text(status).font(.scaled(.body)).foregroundStyle(tint)
                    }
                    content
                }
            }
            .padding(.vertical, Theme.Space.s1)
        }
        .accessibilityElement(children: .contain).accessibilityLabel("\(title), \(status)")
    }
}
