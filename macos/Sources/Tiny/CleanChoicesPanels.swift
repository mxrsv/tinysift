import AppKit
import SwiftUI
import TinyEngine

// The lists Settings › Clean opens over itself (`CleanProtectionPanel` draws the scrim and the card): Smart Clean's groups, the folders to
// leave alone and the folders to search for projects. `CleanChoices` and `ProjectFolders` hold their rules.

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
    @State private var refused: String?

    var body: some View {
        let folders = settings.leftOutFolders
        CleanChoicesPanel(title: LeftOutFolders.title, intro: LeftOutFolders.intro, height: height, done: done) {
            if let refused { FolderRefusal(text: refused) }
            if folders.isEmpty {
                Text(LeftOutFolders.none).foregroundStyle(Theme.textSecondary)
            }
            ForEach(folders, id: \.self, content: row)
        } leading: {
            Button("Add Folder…", action: add).buttonStyle(PillButtonStyle()).disabled(!clean.canChangeIdleDays)
        }
    }

    private func row(_ path: String) -> some View {
        FolderLine(path: path, note: LeftOutFolders.isMissing(path) ? LeftOutFolders.missing : nil, canRemove: clean.canChangeIdleDays,
                   remove: "Stop leaving \(path) alone", hint: "Scans may list what is in it again. Nothing is selected or cleaned.") {
            change(settings.leftOutFolders.filter { $0 != path })
        }
    }

    private func add() {
        // Said before the picker opens, never after a folder is chosen in vain.
        refused = app?.browsersUndoHold
        guard refused == nil else { return }
        guard let path = pickFolder(prompt: "Leave Alone") else { return }
        refused = LeftOutFolders.refusal(path, in: settings.leftOutFolders)
        if refused == nil { change(settings.leftOutFolders + [path]) }
    }

    private func change(_ folders: [String]) {
        refused = app?.browsersUndoHold
        if refused == nil { app?.changeLeftOutFolders(folders) }
    }
}

struct ProjectFoldersPanel: View {
    let clean: CleanState
    let height: CGFloat
    let done: () -> Void
    @Environment(\.appSettings) private var settings
    @State private var refused: String?
    /// What the next scan does with each folder, once core said so.
    @State private var found: [String: FfiProjectFolder] = [:]
    @State private var adding = false

    var body: some View {
        let folders = settings.projectFolders
        CleanChoicesPanel(title: ProjectFolders.title, intro: ProjectFolders.intro, height: height, done: done) {
            if let refused { FolderRefusal(text: refused) }
            if folders.isEmpty { Text(ProjectFolders.none).foregroundStyle(Theme.textSecondary) }
            ForEach(folders, id: \.self) { path in
                FolderLine(path: path, note: found[path].flatMap(ProjectFolders.note), canRemove: clean.canChangeIdleDays, remove: "Stop searching \(path) for projects",
                           hint: "Nothing in it is deleted.") {
                    refused = nil
                    settings.projectFolders = settings.projectFolders.filter { $0 != path }
                }
            }
        } leading: {
            Button("Add Folder…", action: add).buttonStyle(PillButtonStyle()).disabled(adding || !clean.canChangeIdleDays)
        }
        .task(id: folders) {
            let states = await clean.checkProjectFolders(folders)
            found = Dictionary(zip(folders, states), uniquingKeysWith: { first, _ in first })
        }
    }

    private func add() {
        refused = nil
        guard let path = pickFolder(prompt: "Search Here") else { return }
        adding = true
        Task {
            defer { adding = false }
            guard let state = await clean.checkProjectFolders(settings.projectFolders + [path]).last else { return }
            refused = ProjectFolders.refusal(state)
            if refused == nil { settings.projectFolders += [path] }
        }
    }
}

// MARK: Shared by the two folder lists

/// Why the last change was not made.
private struct FolderRefusal: View {
    let text: String

    var body: some View {
        Label(text, systemImage: Severity.warning.symbol).font(.scaled(.caption)).foregroundStyle(Theme.warning.text)
            .fixedSize(horizontal: false, vertical: true).padding(.bottom, Theme.Space.s2)
            .task(id: text) { AccessibilityNotification.Announcement(text).post() }
    }
}

private struct FolderLine: View {
    let path: String
    /// What the scans do with it now, when that is not what the list promises.
    let note: String?
    let canRemove: Bool
    /// Remove's name and hint for VoiceOver.
    let remove: String
    let hint: String
    let action: @MainActor () -> Void
    @Environment(\.reviewHome) private var home

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.s3) {
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    Text(CleanReviewPresentation.abbreviate(path, home: home)).font(.scaled(.caption, design: .monospaced))
                        .lineLimit(2).truncationMode(.middle).mayCutOff().help(path)
                    if let note {
                        Label(note, systemImage: "questionmark.folder").font(.scaled(.caption))
                            .foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: Theme.Space.s2)
                LookButton(title: "Remove", height: Theme.LookSize.smallControl, action: action)
                    .fixedSize().disabled(!canRemove).accessibilityLabel(remove).accessibilityHint(hint)
            }
            .padding(.vertical, Theme.Space.s2)
            .accessibilityElement(children: .contain)
            Divider()
        }
    }
}

/// A folder from the system's picker, opened at the home: the folder a link reaches, as every other folder pick. Nil when it is cancelled.
@MainActor private func pickFolder(prompt: String) -> String? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    panel.prompt = prompt
    guard panel.runModal() == .OK, let url = panel.url else { return nil }
    return url.resolvingSymlinksInPath().path
}
