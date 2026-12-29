import AppKit
import SwiftUI

// The two lists Settings › Clean opens over itself (`CleanProtectionPanel` draws the scrim and the card): Smart Clean's groups and the
// folders to leave alone. `CleanChoices` holds their rules.

private struct CleanChoicesPanel<Content: View, Leading: View>: View {
    let title: String
    let intro: String
    /// The most its list may take of the window.
    let height: CGFloat
    let done: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let leading: Leading
    @State private var listHeight: CGFloat = 0
    @FocusState private var doneFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            Text(title).font(.scaled(.title, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Text(intro).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { listHeight = $0 }
            }
            .scrollIndicators(.visible)
            .frame(height: min(max(listHeight, 1), height))
            HStack(spacing: Theme.Space.s2) {
                leading
                Spacer()
                Button("Done", action: done).keyboardShortcut(.cancelAction).buttonStyle(PillButtonStyle()).focused($doneFocused)
            }
        }
        .onAppear { doneFocused = true }
    }
}

struct SmartCleanGroupsPanel: View {
    let clean: CleanState
    let height: CGFloat
    let done: () -> Void
    @Environment(\.appSettings) private var settings
    @Environment(\.agentLimitsControl) private var app

    var body: some View {
        let off = settings.smartCleanGroupsOff
        let groups = SmartCleanGroups.all
        CleanChoicesPanel(title: SmartCleanGroups.title, intro: SmartCleanGroups.intro, height: height, done: done) {
            ForEach(groups, id: \.id) { group in
                let on = !off.contains(group.id)
                let last = on && off.count == groups.count - 1
                SettingsSwitchRow(title: SmartCleanGroups.name(group), isOn: Binding(get: { on }, set: { app?.setSmartCleanGroup(group.id, on: $0) }),
                                  disabled: last || !clean.canChangeIdleDays, icon: .symbol(SmartCleanGroupSymbol.of(group.id)),
                                  note: last ? SmartCleanGroups.lastOne : nil)
                    .environment(\.settingsGrouped, true)
            }
        } leading: {
            Button("Turn All On") { app?.turnOnEverySmartCleanGroup() }.buttonStyle(PillButtonStyle())
                .disabled(off.isEmpty || !clean.canChangeIdleDays)
        }
    }
}

struct LeftOutFoldersPanel: View {
    let clean: CleanState
    let height: CGFloat
    let done: () -> Void
    @Environment(\.appSettings) private var settings
    @Environment(\.agentLimitsControl) private var app
    @Environment(\.reviewHome) private var home
    /// Why the last change was not made.
    @State private var refused: String?

    var body: some View {
        let folders = settings.leftOutFolders
        CleanChoicesPanel(title: LeftOutFolders.title, intro: LeftOutFolders.intro, height: height, done: done) {
            if let refused {
                Label(refused, systemImage: Severity.warning.symbol).font(.scaled(.caption)).foregroundStyle(Theme.warning.text)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, Theme.Space.s2)
            }
            if folders.isEmpty {
                Text(LeftOutFolders.none).foregroundStyle(Theme.textSecondary)
            }
            ForEach(folders, id: \.self, content: row)
        } leading: {
            Button("Add Folder…", action: add).buttonStyle(PillButtonStyle()).disabled(!clean.canChangeIdleDays)
        }
    }

    private func row(_ path: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.s3) {
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    Text(CleanReviewPresentation.abbreviate(path, home: home)).font(.scaled(.caption, design: .monospaced))
                        .lineLimit(2).truncationMode(.middle).mayCutOff().help(path)
                    if LeftOutFolders.isMissing(path) {
                        Label(LeftOutFolders.missing, systemImage: "questionmark.folder").font(.scaled(.caption))
                            .foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: Theme.Space.s2)
                LookButton(title: "Remove", height: Theme.LookSize.smallControl) { change(settings.leftOutFolders.filter { $0 != path }) }
                    .fixedSize().disabled(!clean.canChangeIdleDays)
                    .accessibilityLabel("Stop leaving \(path) alone")
                    .accessibilityHint("Scans may list what is in it again. Nothing is selected or cleaned.")
            }
            .padding(.vertical, Theme.Space.s2)
            .accessibilityElement(children: .contain)
            Divider()
        }
    }

    private func add() {
        // Said before the picker opens, never after a folder is chosen in vain.
        refused = app?.browsersUndoHold
        guard refused == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        panel.prompt = "Leave Alone"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // The folder a link reaches, as every other folder pick.
        let path = url.resolvingSymlinksInPath().path
        refused = LeftOutFolders.refusal(path, in: settings.leftOutFolders)
        if refused == nil { change(settings.leftOutFolders + [path]) }
    }

    private func change(_ folders: [String]) {
        refused = app?.browsersUndoHold
        if refused == nil { app?.changeLeftOutFolders(folders) }
    }
}
