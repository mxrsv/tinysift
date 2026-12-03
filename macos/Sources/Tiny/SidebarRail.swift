import SwiftUI

/// The sidebar's foot (UF8): one row of icons on the left, Send Feedback
/// first so it never moves, then Settings (UR-S1), then the update box while there is one.
struct SidebarRail: View {
    @Environment(\.reportProblem) private var reportProblem
    @Environment(\.appUpdater) private var updater
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            RailButton(label: "Send Feedback", help: "Open a GitHub issue with this Mac's details filled in", action: reportProblem) {
                Image(systemName: "exclamationmark.bubble").font(.icon(.medium)).foregroundStyle(Theme.textSecondary)
            }
            RailButton(label: "Settings…", help: "Settings…", action: { openSettings() }) {
                Image(systemName: "gearshape").font(.icon(.medium)).foregroundStyle(Theme.textSecondary)
            }
            if let updater { UpdateBox(updater: updater) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.s1)
    }
}

/// The update box (UF2 to UF4): blue with an arrow while an update waits, grey with a green check while this version is the
/// newest, a small grey spinner while the rail's own check runs, an orange triangle when that check failed. Nothing otherwise.
private struct UpdateBox: View {
    @ObservedObject var updater: AppUpdater
    static let side: CGFloat = 22
    /// A click while the check runs does nothing; Sparkle runs one check at a time.
    private static let waiting: () -> Void = {}

    var body: some View {
        switch updater.mark {
        case .none:
            EmptyView()
        case .available(let version):
            box(fill: Theme.info.lit, label: "Update to \(version)", action: updater.checkForUpdates) {
                symbol("arrow.up.circle").foregroundStyle(.white)
            }
        case .upToDate(let version):
            box(fill: Theme.Selection.quiet, label: "TinySift \(version) is up to date", action: updater.checkQuietly) {
                symbol("checkmark.circle").foregroundStyle(Theme.normal.lit)
            }
        case .checking:
            box(fill: Theme.Selection.quiet, label: "Checking for updates…", action: Self.waiting) {
                ProgressView().controlSize(.mini).tint(Theme.textMuted)
            }
        case .failed:
            box(fill: Theme.Selection.quiet, label: "Couldn’t check for updates. Click to try again.", action: updater.checkQuietly) {
                symbol("exclamationmark.triangle").foregroundStyle(Theme.warning.lit)
            }
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.icon(.small, weight: .semibold))
    }

    private func box(fill: Color, label: String, action: @escaping () -> Void, @ViewBuilder content: () -> some View) -> some View {
        let mark = content()
        return RailButton(label: label, help: label, action: action) {
            mark.frame(width: Self.side, height: Self.side).background(fill, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}

/// A 28 pt icon button of the rail: the hit area stays 28 pt whatever the drawn mark, with a hover tint.
private struct RailButton<Label: View>: View {
    let label: String
    let help: String
    let action: () -> Void
    let content: Label
    @State private var hovering = false

    init(label: String, help: String, action: @escaping () -> Void, @ViewBuilder content: () -> Label) {
        self.label = label; self.help = help; self.action = action; self.content = content()
    }

    var body: some View {
        Button(action: action) {
            content
                .frame(width: Theme.LookSize.control, height: Theme.LookSize.control)
                .background(hovering ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
                .contentShape(Rectangle())
        }
        .buttonStyle(.handPlain)
        .onHover { hovering = $0 }
        .accessibilityLabel(label)
        .help(help)
    }
}

/// The app's updater for the sidebar's rail. Snapshots and fixtures keep the default, `nil`, so their rail draws no update box.
/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct AppUpdaterKey: EnvironmentKey {
    static let defaultValue: AppUpdater? = nil
}

extension EnvironmentValues {
    var appUpdater: AppUpdater? {
        get { self[AppUpdaterKey.self] }
        set { self[AppUpdaterKey.self] = newValue }
    }
}
