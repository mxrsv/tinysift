import SwiftUI

extension SettingsIcon {
    /// A menu bar reading's icon in its category's tone: CPU, Memory, Network and Storage as every page lists them, the agent limit as
    /// its tool's logo, Battery and Thermal quiet.
    static func reading(_ reading: MenuBarReading) -> SettingsIcon {
        switch reading {
        case .cpu: .screen(.cpu)
        case .ram: .screen(.memory)
        case .network: .screen(.network)
        case .freeDisk: .screen(.storage)
        case .agentLimit: .tool(.claudeCode)
        case .battery: .screen(.battery)
        case .thermal: .symbol("thermometer.medium")
        }
    }
}

extension Severity {
    /// The colour a live value takes in a Settings row: quiet, orange at warning, red at critical.
    var settingsTone: Color {
        switch self {
        case .normal: Theme.Look.ink3
        case .warning: Theme.Look.warning
        case .critical: Theme.Look.critical
        }
    }
}

/// The six-dot grip at a draggable row's leading edge (SE-53): two columns of three dots in the quiet ink.
struct MenuBarGrip: View {
    private static let dot: CGFloat = 2.6
    private static let space: CGFloat = 2.6

    var body: some View {
        HStack(spacing: Self.space) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(spacing: Self.space) {
                    ForEach(0..<3, id: \.self) { _ in Circle().frame(width: Self.dot, height: Self.dot) }
                }
            }
        }
        .foregroundStyle(Theme.Look.ink3)
        .frame(width: SettingsStyle.gripWidth)
        .accessibilityHidden(true)
    }
}

/// One row of either list on Menu Bar (SE-53, SE-57, PP1): a six-dot grip, the category icon, the name, optionally the live value, the
/// slim switch and `⋯` with Move Up and Move Down. The card is the grip of the whole row's drag; the switch and `⋯` are not.
struct MenuBarListRow: View {
    let icon: SettingsIcon
    let title: String
    var value: String?
    var valueTone = Theme.Look.ink3
    /// What VoiceOver reads for the row's switch: the reading in words with its state (BR4); the name and figure when absent.
    var spokenValue: String?
    @Binding var isOn: Bool
    /// The switch works.
    var canSwitch = true
    /// The row reads dimmed: it is off and cannot go on, or its list is inert.
    var dimmed = false
    /// Why the switch does not work, for VoiceOver.
    var disabledHint: String?
    var height = SettingsStyle.rowMinHeight
    let moveUp: (() -> Void)?
    let moveDown: (() -> Void)?
    @Environment(\.menuBarReorderGrab) private var grab

    var body: some View {
        let inert = grab?.inert == true
        MenuBarRowCard(height: height, onTap: { if canSwitch && !inert { isOn.toggle() } }) {
            HStack(spacing: Theme.Space.s3) {
                HStack(spacing: Theme.Space.s3) {
                    MenuBarGrip()
                    SettingsIconMark(icon: icon)
                    Text(title).font(.scaled(.body, weight: .medium)).foregroundStyle(dimmed ? Theme.Look.ink3 : Theme.Look.ink)
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    if let value {
                        Text(value).font(.scaled(.body)).monospacedDigit().foregroundStyle(valueTone).lineLimit(1)
                    }
                }
                // The texts pass the pointer to the card under them, which drags and clicks; VoiceOver hears them on the switch.
                .allowsHitTesting(false).accessibilityHidden(true)
                Toggle(spokenValue ?? value.map { "\(title), \($0)" } ?? title, isOn: $isOn).labelsHidden().toggleStyle(SettingsSwitchStyle()).fixedSize()
                    .disabled(!canSwitch || inert)
                    .accessibilityHint(!canSwitch && !inert ? disabledHint ?? "" : "")
                StatsMoreMenu(label: "Reorder \(title)") {
                    Button("Move Up") { moveUp?() }.disabled(moveUp == nil)
                    Button("Move Down") { moveDown?() }.disabled(moveDown == nil)
                }
                .disabled(inert)
            }
            .settingsFoundMark(title)
        }
        .opacity(inert ? LookFieldDim.opacity : 1)
        .handCursor(!inert)
        .accessibilityElement(children: .contain)
        // Only the moves that do something: none at an end of the list or while the list is inert (Logo).
        .accessibilityActions {
            if let moveUp, !inert { Button("Move Up", action: moveUp) }
            if let moveDown, !inert { Button("Move Down", action: moveDown) }
        }
    }
}
