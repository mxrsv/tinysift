import Foundation

// What the person tells Smart Clean to leave out (Settings spec S8, S25, S26): whole groups, and folders. Logic only: no view.
// A choice only takes away from what a scan lists; no safety rule reads it.
//
// Public API
//   SmartCleanGroups                         the groups with a switch, and what a click on one stores
//   LeftOutFolders                           the folder list's rules: what may be added, which folder is gone
//   AppState.setSmartCleanGroup(_:on:)       one group's switch, from Settings or a group's menu on the Review sheet
//   AppState.changeLeftOutFolders(_:)        the new list, to core first; false, with a notice, while core or a page holds it
//   AppState.applyCleanChoices()             what is stored now, after any other change (Reset, the Develop menu)

enum SmartCleanGroups {
    /// Every group that can be off, in catalogue order. Recent Projects is Project Output's second row and follows it;
    /// Caches of unknown apps is App Caches' own.
    static var all: [CleanCatalog.Card] { CleanCatalog.smartCards.filter { $0.part == .idle }.map(\.card) }

    static func name(_ card: CleanCatalog.Card) -> String { CleanCatalog.cardNames[card.id] ?? card.title }

    /// The stored IDs that are groups; one a later version dropped does nothing. A list of them all reads as none: Smart Clean always has
    /// something to look at.
    static func valid(_ stored: Set<String>) -> Set<String> {
        guard !stored.isEmpty else { return [] }
        let known = Set(all.map(\.id))
        let off = stored.intersection(known)
        return off == known ? [] : off
    }

    /// The groups off after a click on `id`; nil when it would leave none on.
    static func setting(_ id: String, on: Bool, in off: Set<String>) -> Set<String>? {
        let known = Set(all.map(\.id))
        guard known.contains(id) else { return nil }
        let next = on ? off.subtracting([id]) : off.union([id])
        return next.isSuperset(of: known) ? nil : next
    }

    /// The cards `off` hides.
    static func hiddenCards(_ off: Set<String>) -> Set<String> {
        var hidden = off
        if off.contains(CleanCatalog.projectOutputID) { hidden.insert(CleanCatalog.recentProjectsID) }
        if off.contains(CleanCatalog.appCachesID) { hidden.insert(FoundMore.unknownID) }
        return hidden
    }

    static func value(_ off: Set<String>) -> String { off.isEmpty ? "All on" : "\(off.count) off" }

    /// The Review sheet's line; nil with every group on.
    static func offLine(_ off: Int) -> String? {
        off == 0 ? nil : off == 1 ? "1 group is off in Settings" : "\(off) groups are off in Settings"
    }

    static let title = "Smart Clean groups"
    static let intro = "Smart Clean doesn’t list, select or clean a group that is off, by hand or on a schedule."
    static let lastOne = "Smart Clean needs at least one group."
    static let leaveOut = "Leave Out of Smart Clean"
    static func leftOut(_ name: String) -> String { "Smart Clean leaves out \(name). Turn it on again in Settings › Clean." }
}

enum LeftOutFolders {
    /// How long to wait before core is asked again to take the list.
    static let retryPause: Duration = .seconds(1)
    static let title = "Folders to leave alone"
    static let intro = "Smart Clean, Projects, Browsers, Large Files and Duplicates list nothing in these folders. Storage still counts them, and neither Uninstall nor Leftovers reads this list."
    static let none = "No folders yet."
    static let missing = "This folder isn’t there now. It is left alone again when it comes back."
    static let homeRefused = "That would leave out your whole home folder. Choose a folder inside it."
    static let busy = "The folders to leave alone didn’t change: wait for the current operation to finish."
    static let undoStands = "The folders to leave alone didn’t change: Browsers still offers Undo. Press Undo or Scan Again there first."
    static let undoFailed = "The folders to leave alone didn’t change: an Undo in Browsers didn’t finish. Press Try Undo again there first."
    static let listed = "That folder is already left alone."

    static func value(_ count: Int) -> String { count == 0 ? "None" : count == 1 ? "1 folder" : "\(ResourceFormat.count(count)) folders" }

    /// Why `path` cannot join `list`; nil when it can. The home, or a folder above it, would leave nothing to scan.
    static func refusal(_ path: String, in list: [String], home: String = NSHomeDirectory()) -> String? {
        let homes = [home, URL(fileURLWithPath: home).resolvingSymlinksInPath().path]
        guard path.hasPrefix("/"), path != "/", !homes.contains(where: { StorageState.contains(path, $0) }) else { return homeRefused }
        return list.contains { StorageState.contains($0, path) } ? listed : nil
    }

    static func isMissing(_ path: String) -> Bool {
        var folder: ObjCBool = false
        return !(FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue)
    }
}

extension AppSettings {
    /// The cards Smart Clean leaves out now: none while the feature is off.
    var hiddenSmartCleanCards: Set<String> { CleanChoicesSwitch.isOn ? SmartCleanGroups.hiddenCards(smartCleanGroupsOff) : [] }
    /// The folders core is given now: none while the feature is off.
    var appliedLeftOutFolders: [String] { CleanChoicesSwitch.isOn ? leftOutFolders : [] }
}

extension AppState {
    /// Turns a group on or off, unless it is the last one on or Smart Clean is busy.
    @discardableResult
    func setSmartCleanGroup(_ id: String, on: Bool) -> Bool {
        guard clean.canChangeIdleDays, let next = SmartCleanGroups.setting(id, on: on, in: settings.smartCleanGroupsOff) else { return false }
        settings.smartCleanGroupsOff = next
        applyCleanChoices()
        return true
    }

    func turnOnEverySmartCleanGroup() {
        guard clean.canChangeIdleDays else { return }
        settings.smartCleanGroupsOff = []
        applyCleanChoices()
    }

    /// Core takes the list before it is stored, so a stored folder is always one the next scan leaves alone.
    @discardableResult
    func changeLeftOutFolders(_ folders: [String]) -> Bool {
        guard giveCoreLeftOutFolders(folders) else {
            actions.post(ActionNotice(tone: .warning, text: browsersUndoHold ?? LeftOutFolders.busy))
            return false
        }
        settings.leftOutFolders = folders
        return true
    }

    func applyCleanChoices() {
        let hidden = settings.hiddenSmartCleanCards
        if hidden != appliedHiddenCards {
            let turnedOff = hidden.subtracting(appliedHiddenCards)
            appliedHiddenCards = hidden
            clean.hiddenCardsChanged(turnedOff: turnedOff)
        }
        // Only the Develop menu can change this while core or a page holds the list: until core has it, no scheduled Clean runs
        // (`leftOutFoldersStand`).
        guard !giveCoreLeftOutFolders(settings.appliedLeftOutFolders), leftOutRetry == nil else { return }
        leftOutRetry = Task { [weak self] in
            try? await Task.sleep(for: LeftOutFolders.retryPause)
            self?.leftOutRetry = nil
            self?.applyCleanChoices()
        }
    }

    /// Core has the folders the person chose.
    var leftOutFoldersStand: Bool { appliedLeftOutFolders == settings.appliedLeftOutFolders }

    /// A page reads or writes, or has yet to take what core answered (Projects groups its folders after core's scan): it could then not drop
    /// what the old list had found.
    private var holdsLeftOutFolders: Bool {
        if ([clean] + smartCleanFolderStates + pageCleanStates).contains(where: \.isBusy) { return true }
        if projects.isScanning || projects.cleaning || projects.worktrees?.isMoving == true { return true }
        if browsers.isScanning || browsers.ownScanRunning || browsers.isWorking || browsers.undoStands { return true }
        if largeFiles.isBusy || largeFilesFolder?.files.isBusy == true { return true }
        return duplicates.isBusy || duplicatesFolder?.state.isBusy == true
    }

    /// Why the list waits for Browsers; nil when it does not. A new list empties the page, and the line with a privacy clean's Undo is on
    /// that page's list: the person uses the Undo, or ends it with a scan, first. A failed one holds the scan too.
    var browsersUndoHold: String? {
        guard browsers.undoStands else { return nil }
        return browsers.offersUndoRetry ? LeftOutFolders.undoFailed : LeftOutFolders.undoStands
    }

    /// False when core or a page holds the list: core still has the old one.
    @discardableResult
    private func giveCoreLeftOutFolders(_ folders: [String]) -> Bool {
        guard folders != appliedLeftOutFolders else { return true }
        guard !holdsLeftOutFolders else { return false }
        guard (try? clean.useLeftOutFolders(folders)) != nil else { return false }
        appliedLeftOutFolders = folders
        // Core dropped the lists found under the old folders; what is on screen, or kept from an earlier session, goes with them.
        for state in [clean] + smartCleanFolderStates + pageCleanStates { state.leftOutFoldersChanged() }
        for files in [largeFiles, largeFilesFolder?.files] { files?.forgetList() }
        for copies in [duplicates, duplicatesFolder?.state] { copies?.forgetList() }
        projects.forgetList()
        browsers.forgetList()
        forgetKeptLists()
        return true
    }
}
