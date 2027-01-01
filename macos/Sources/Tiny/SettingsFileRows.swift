import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings › General › Export and Import (S4). Import shows what would change, row by row, and writes nothing before it is confirmed.
struct SettingsFileRows: View {
    @Environment(\.appSettings) private var settings
    @Environment(\.agentLimitsControl) private var app
    /// What the last export or import came to.
    @State private var said: String?
    @State private var importing = false

    var body: some View {
        SettingsGroup("Settings file") {
            SettingsRow(icon: .symbol("square.and.arrow.up"), title: SettingsFile.exportTitle, note: SettingsFile.note) {
                SettingsButton(title: "Export…", action: export).disabled(importing || app == nil)
            }
            SettingsRow(icon: .symbol("square.and.arrow.down"), title: SettingsFile.importTitle) {
                SettingsButton(title: "Import…", action: choose).disabled(importing || app == nil)
            }
            if let said {
                SettingsNote(said).padding(.horizontal, Theme.Space.s1).padding(.vertical, Theme.Space.s1)
                    .task(id: said) { AccessibilityNotification.Announcement(said).post() }
            }
        }
        // Both read the kept paths, which are otherwise read with the first scan.
        .task { readKeptPaths() }
    }

    private func readKeptPaths() {
        if let clean = app?.clean, clean.protection.status == .notLoaded { clean.loadProtection() }
    }

    private func export() {
        guard let app else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = SettingsFile.fileName
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let protection = app.clean.protection
        let kept = protection.status == .available ? protection.rules.map(\.path) : nil
        do {
            try SettingsFile.make(settings: settings, keptPaths: kept).data().write(to: url, options: .atomic)
            said = kept == nil ? SettingsFile.withoutKept : SettingsFile.exported(url.lastPathComponent)
        } catch {
            said = SettingsFile.exportFailed(error)
        }
    }

    private func choose() {
        guard let app, ConfirmDialog.current == nil else { return }
        said = app.clean.canChangeIdleDays ? nil : SettingsFile.busy
        guard said == nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do throws(SettingsFile.Refusal) {
            let file = try SettingsFile.read(Self.content(of: url))
            importing = true
            Task {
                await ask(file, app)
                importing = false
            }
        } catch {
            said = error.text
        }
    }

    private func ask(_ file: SettingsFile, _ app: AppState) async {
        let known = settings.projectFolders
        let judged = await app.clean.checkProjectFolders(known + SettingsFile.newProjectFolders(file, settings: settings)).dropFirst(known.count)
        guard ConfirmDialog.current == nil else { return }
        let plan = SettingsFile.plan(file, settings: settings, keptPaths: app.clean.protection.rules.map(\.path), judged: Array(judged))
        guard !plan.changesNothing || !plan.skipped.isEmpty else { said = SettingsFile.same; return }
        confirm(plan, app)
    }

    private func confirm(_ plan: SettingsFile.Plan, _ app: AppState) {
        ConfirmDialog.present(SettingsFile.question(plan), on: ConfirmDialog.hostWindow()) { response in
            guard response == .confirm else { return }
            importing = true
            Task {
                let refused = await app.importSettings(plan)
                importing = false
                // New folders to leave alone dropped what was read.
                readKeptPaths()
                said = SettingsFile.done(refused)
            }
        }
    }

    private static func content(of url: URL) throws(SettingsFile.Refusal) -> Data {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { throw .unread }
        guard size <= SettingsFile.mostBytes else { throw .notSettings }
        guard let data = try? Data(contentsOf: url) else { throw .unread }
        return data
    }
}
