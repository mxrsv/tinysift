import Foundation
import TinyEngine

// Settings › General › Export and Import (Settings spec S4, S14, S15): one JSON file with a format version. Logic only; the panels, the preview
// and the writes are `SettingsFileRows`' and `AppState.importSettings`'.
//
// Public API
//   SettingsFile.make(settings:keptPaths:home:)      what Export writes
//   SettingsFile.read(_:)                            a file's content, or why it is refused
//   SettingsFile.plan(_:settings:keptPaths:home:judged:)   what Import would change, and what it skips, before anything is written
//   SettingsFile.apply(_:to:)                        writes a plan's values
//
// A file can come from anywhere, so nothing in it is trusted: a value counts only when the setting reads it back as written, folders and kept
// paths are only ever added, and the switches that send something, or that let a scan clean by itself, are never in it (`SettingsFile.left`).

/// One value of a settings file.
enum SettingsValue: Codable, Equatable, Sendable {
    case flag(Bool), number(Int), text(String), list([String])
    /// JSON of another shape; no setting reads it.
    case unreadable

    init(from decoder: any Decoder) throws {
        let box = try decoder.singleValueContainer()
        if let value = try? box.decode(Bool.self) { self = .flag(value) }
        else if let value = try? box.decode(Int.self) { self = .number(value) }
        else if let value = try? box.decode(String.self) { self = .text(value) }
        else if let value = try? box.decode([String].self) { self = .list(value) }
        else { self = .unreadable }
    }

    func encode(to encoder: any Encoder) throws {
        var box = encoder.singleValueContainer()
        switch self {
        case .flag(let value): try box.encode(value)
        case .number(let value): try box.encode(value)
        case .text(let value): try box.encode(value)
        case .list(let value): try box.encode(value)
        case .unreadable: try box.encodeNil()
        }
    }
}

struct SettingsFile: Codable, Equatable, Sendable {
    static let format = 1
    static let app = "TinySift"
    /// Larger than any list of folders; a file over it is not read into memory.
    static let mostBytes = 1_000_000
    /// More values, folders or kept paths than any person has: the question lists each one.
    static let most = 500

    var app = Self.app
    var format = Self.format
    var settings: [String: SettingsValue]
    /// The three lists below hold paths, `~/` for the home, so they fit another Mac's user name.
    var leftOutFolders: [String]?
    var projectFolders: [String]?
    var keptPaths: [String]?

    enum Refusal: Error, Equatable {
        case notSettings, newer, unread, tooLong
        var text: String {
            switch self {
            case .notSettings: "That file isn’t TinySift settings. Nothing changed."
            case .newer: "That file comes from a newer version of TinySift. Update TinySift, then import it. Nothing changed."
            case .tooLong: "That file lists more than \(ResourceFormat.count(SettingsFile.most)) folders or paths, more than Import takes. Nothing changed."
            case .unread: "That file couldn’t be read. Nothing changed."
            }
        }
    }

    /// The keys never written, each with why. `SettingsFileTests` fails a key of `AppSettings.Key` that is neither here nor an item.
    static let left: Set<String> = [
        AppSettings.Key.globalShortcut,         // another app may use it on another Mac
        AppSettings.Key.addsToCleanedTotal, AppSettings.Key.sharesUsage, AppSettings.Key.asksClaudeServer,   // consent, given on each Mac
        AppSettings.Key.scanAlsoCleans,         // consent to clean unattended
        AppSettings.Key.hiddenSidebarPages,     // no page shows it any more
    ]

    // MARK: Export

    @MainActor static func make(settings: AppSettings, keptPaths: [String]?, home: String = NSHomeDirectory()) -> SettingsFile {
        let values = Dictionary(uniqueKeysWithValues: SettingsFileItem.all().map { ($0.key, $0.read(settings)) })
        return SettingsFile(settings: values,
                            leftOutFolders: CleanChoicesSwitch.isOn ? settings.leftOutFolders.map { shorten($0, home) } : nil,
                            projectFolders: settings.projectFolders.map { shorten($0, home) },
                            keptPaths: keptPaths?.map { shorten($0, home) })
    }

    func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    // MARK: Import

    static func read(_ data: Data) throws(Refusal) -> SettingsFile {
        struct Head: Decodable { let app: String, format: Int }
        guard let head = try? JSONDecoder().decode(Head.self, from: data), head.app == app, head.format >= 1 else { throw .notSettings }
        guard head.format <= format else { throw .newer }
        guard let file = try? JSONDecoder().decode(SettingsFile.self, from: data) else { throw .notSettings }
        guard file.settings.count <= most, [file.leftOutFolders, file.projectFolders, file.keptPaths].allSatisfy({ ($0?.count ?? 0) <= most }) else { throw .tooLong }
        return file
    }

    struct Change: Equatable, Sendable {
        let key: String
        let title: String
        let from: String
        let to: String
        let value: SettingsValue
        var warns = false
    }

    struct Plan: Equatable, Sendable {
        var changes: [Change] = []
        var leftOutFolders: [String] = []
        var projectFolders: [String] = []
        var keptPaths: [String] = []
        /// What the file holds and Import will not take, with the reason.
        var skipped: [Skipped] = []

        struct Skipped: Equatable, Sendable {
            let title: String
            let reason: String
        }

        var changesNothing: Bool { changes.isEmpty && leftOutFolders.isEmpty && projectFolders.isEmpty && keptPaths.isEmpty }
        /// The file turns the schedule on.
        var schedulesScans: Bool { changes.contains { $0.key == "scanSchedule" && $0.value != .text(ScanSchedule.off.rawValue) } }
        /// The file turns an alert on: macOS is asked for permission then, as the switch itself does.
        var turnsAlertsOn: Bool { changes.contains { $0.key.hasPrefix(SettingsFileItem.notifyPrefix) && $0.value == .flag(true) } }
    }

    /// The project folders of the file this Mac does not have. `plan` takes what a scan does with them, asked for with the ones it has before
    /// them (`CleanState.checkProjectFolders`).
    @MainActor static func newProjectFolders(_ file: SettingsFile, settings: AppSettings, home: String = NSHomeDirectory()) -> [String] {
        var seen = Set(settings.projectFolders)
        return paths(file.projectFolders, home).filter { seen.insert($0).inserted }
    }

    @MainActor static func plan(_ file: SettingsFile, settings: AppSettings, keptPaths: [String], home: String = NSHomeDirectory(),
                                judged: [FfiProjectFolder]) -> Plan {
        var plan = Plan()
        let items = SettingsFileItem.all()
        // Everything is tried on a copy first, so the rows show what will be stored, a warning pushed down by its alert's level included.
        let suite = "tinysift-import-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let copy = AppSettings(defaults: defaults)
        settle(items.map { ($0, $0.read(settings)) }, in: copy)
        let failed = settle(items.compactMap { item in file.settings[item.key].map { (item, $0) } }, in: copy)

        for item in items {
            let now = item.read(settings), next = item.read(copy)
            if next != now {
                plan.changes.append(Change(key: item.key, title: item.title, from: item.show(now), to: item.show(next), value: next, warns: item.warns(next)))
            }
            if failed.contains(item.key) { plan.skipped.append(.init(title: item.title, reason: "The value in the file isn’t one of this setting’s choices.")) }
        }
        let known = Set(items.map(\.key))
        for key in file.settings.keys.sorted() where !known.contains(key) {
            plan.skipped.append(.init(title: key, reason: "This version doesn’t import it."))
        }

        if CleanChoicesSwitch.isOn {
            for path in paths(file.leftOutFolders, home) where !settings.leftOutFolders.contains(path) && !plan.leftOutFolders.contains(path) {
                switch LeftOutFolders.refusal(path, in: settings.leftOutFolders + plan.leftOutFolders, home: home) {
                case nil: plan.leftOutFolders.append(path)
                case LeftOutFolders.listed: break
                case let reason?: plan.skipped.append(.init(title: path, reason: reason))
                }
            }
        } else if file.leftOutFolders?.isEmpty == false {
            plan.skipped.append(.init(title: LeftOutFolders.title, reason: "This version doesn’t import it."))
        }
        for (path, found) in zip(newProjectFolders(file, settings: settings, home: home), judged) {
            switch found {
            // A project not on this Mac yet is searched once it is.
            case .searched, .missing: plan.projectFolders.append(path)
            case .alreadySearched: break
            case .outsideHome, .linked, .installed, .cloud: plan.skipped.append(.init(title: path, reason: ProjectFolders.refusal(found) ?? ""))
            }
        }
        for path in paths(file.keptPaths, home) where !keptPaths.contains(path) && !plan.keptPaths.contains(path) { plan.keptPaths.append(path) }
        return plan
    }

    /// Writes the plan's values, no folder and no path.
    @MainActor static func apply(_ plan: Plan, to settings: AppSettings) {
        let items = Dictionary(uniqueKeysWithValues: SettingsFileItem.all().map { ($0.key, $0) })
        settle(plan.changes.compactMap { change in items[change.key].map { ($0, change.value) } }, in: settings)
    }

    /// Writes each value that its setting reads back as given and returns the keys of the others, which keep what they had. One value can make
    /// room for another (the last Smart Clean group on, a warning under its alert's level), so what fails is tried once more at the end.
    @MainActor @discardableResult
    private static func settle(_ values: [(item: SettingsFileItem, value: SettingsValue)], in settings: AppSettings) -> Set<String> {
        var left = values
        for _ in 0..<2 {
            left = left.filter { entry in
                let before = entry.item.read(settings)
                guard before != entry.value else { return false }
                entry.item.write(settings, entry.value)
                if entry.item.read(settings) == entry.value { return false }
                entry.item.write(settings, before)
                return true
            }
        }
        return Set(left.map(\.item.key))
    }

    // MARK: Paths

    private static func shorten(_ path: String, _ home: String) -> String { path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path }

    /// The file's paths as this Mac's; anything but a plain absolute path is dropped (`..`, a doubled or closing slash).
    private static func paths(_ stored: [String]?, _ home: String) -> [String] {
        (stored ?? []).map { $0.hasPrefix("~/") ? home + $0.dropFirst() : $0 }.filter { path in
            path.hasPrefix("/") && path != "/" && !path.contains("\0")
                && path.dropFirst().split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
        }
    }

    // MARK: Words

    static let exportTitle = "Export settings"
    static let importTitle = "Import settings"
    static let fileName = "TinySift Settings.json"
    static let note = "Settings, folders and kept paths. Not the global shortcut, permissions, what you share or automatic cleaning."
    static let same = "Nothing to import: this Mac already has these settings."
    static let busy = "Wait for the current operation to finish before importing."
    static let imported = "Settings imported."
    static let withoutKept = "Settings exported without kept paths, which can’t be read now."
    static func exported(_ name: String) -> String { "Settings exported to \(name)." }
    static func exportFailed(_ error: any Error) -> String { "Settings weren’t exported: \(error.localizedDescription)" }

    static func question(_ plan: Plan, home: String = NSHomeDirectory()) -> ConfirmationCopy {
        func row(_ path: String, _ caption: String) -> ConfirmationCopy.Row {
            ConfirmationCopy.Row(id: caption + path, title: CleanReviewPresentation.abbreviate(path, home: home), caption: caption)
        }
        var copy = ConfirmationCopy(title: "Import these settings?",
                                    message: "Settings the file doesn’t name stay as they are. Folders and kept paths are added, never removed.",
                                    confirmLabel: "Import", isDestructive: false)
        copy.rows = plan.changes.map { change in
            ConfirmationCopy.Row(id: change.key, title: change.title, caption: "From \(change.from) to \(change.to)", warns: change.warns)
        }
        copy.rows += plan.leftOutFolders.map { row($0, "Added to \(LeftOutFolders.title)") }
        copy.rows += plan.projectFolders.map { row($0, "Added to \(ProjectFolders.title)") }
        copy.rows += plan.keptPaths.map { row($0, "Added to Kept paths") }
        copy.rows += plan.skipped.enumerated().map { index, skipped in
            ConfirmationCopy.Row(id: "skipped-\(index)", title: CleanReviewPresentation.abbreviate(skipped.title, home: home), warning: "Skipped. " + skipped.reason)
        }
        return copy
    }

    /// What Import says when it is done; `refused` are the folders and paths that did not go in, with why.
    static func done(_ refused: [(path: String, reason: String)]?, home: String = NSHomeDirectory()) -> String {
        guard let refused else { return busy }
        guard !refused.isEmpty else { return imported }
        return imported + " Not added: " + refused.map { "\(CleanReviewPresentation.abbreviate($0.path, home: home)) (\($0.reason))" }.joined(separator: "; ")
    }
}

/// One setting of the file: how it is read, written and shown.
@MainActor
struct SettingsFileItem {
    let key: String
    let title: String
    let read: (AppSettings) -> SettingsValue
    /// Writes a value of its own shape and leaves the setting alone for any other.
    let write: (AppSettings, SettingsValue) -> Void
    let show: (SettingsValue) -> String
    /// The value deserves a second look.
    var warns: (SettingsValue) -> Bool = { _ in false }

    nonisolated static let notifyPrefix = "alertNotify."

    /// Every setting this build shows, in Settings' order. Alert levels come before the warnings under them, and readings before their style.
    static func all(hasGlass: Bool = LookMaterial.systemHasGlass) -> [SettingsFileItem] {
        var items = [flag("menuBarOnlyAtLogin", "Open in the menu bar only at login", \.menuBarOnlyAtLogin)]
        if hasGlass { items.append(choice("look", "Look", \.look, title: \.title)) }
        items += [
            SettingsFileItem(key: "menuBarReadingOrder", title: "Menu bar readings’ order",
                             read: { .list($0.menuBarReadingOrder.map(\.rawValue)) },
                             write: { if case .list(let names) = $1 { $0.menuBarReadingOrder = names.compactMap(MenuBarReading.init(rawValue:)) } },
                             show: { titles($0) }),
            SettingsFileItem(key: "menuBarReadingsOn", title: "Menu bar readings",
                             read: { settings in .list(settings.menuBarReadingsOn.map(\.rawValue).sorted()) },
                             write: { if case .list(let names) = $1 { $0.menuBarReadingsOn = Set(names.compactMap(MenuBarReading.init(rawValue:))) } },
                             show: { titles($0) }),
            choice("menuBarStyle", "Menu bar shows", \.menuBarStyle, title: \.title),
            number("refreshInterval", "Update readings every", \.refreshInterval) { "\($0) s" },
            choice("networkUnit", "Network speed", \.networkUnit, title: \.title),
            choice("sizeUnit", SizeUnit.rowTitle, \.sizeUnit, title: \.title),
            choice("processOrder", ProcessOrder.title, \.processOrder, title: \.title),
        ]
        items += alerts
        items += AgentTool.allCases.map { tool in
            member("agentTools." + tool.rawValue, tool.displayName, tool, \.agentToolsOn)
        }
        items += [
            choice("scanSchedule", ScanScheduleCopy.title, \.scanSchedule, title: \.title),
            SettingsFileItem(key: "scanHour", title: ScanScheduleCopy.notBefore,
                             read: { $0.scanHour.map(SettingsValue.number) ?? .text(anyHour) },
                             write: { settings, value in
                                 switch value {
                                 case .number(let hour) where (0...23).contains(hour): settings.scanHour = hour
                                 case .text(anyHour): settings.scanHour = nil
                                 default: break
                                 }
                             },
                             show: { if case .number(let hour) = $0 { ScanScheduleCopy.clock(hour) } else { ScanScheduleCopy.noHour } }),
            flag("scanNeedsPower", ScanScheduleCopy.power, \.scanNeedsPower),
            number("buildOutputIdleDays", "Build output is idle after", \.buildOutputIdleDays) { "\($0) days" },
        ]
        var forGood = flag("startsDeletingForGood", DeleteForGood.settingTitle, \.startsDeletingForGood)
        forGood.warns = { $0 == .flag(true) }
        items.append(forGood)
        if CleanChoicesSwitch.isOn {
            items += SmartCleanGroups.all.map { group in
                SettingsFileItem(key: "smartCleanGroups." + group.id, title: SmartCleanGroups.name(group),
                                 read: { .flag(!$0.smartCleanGroupsOff.contains(group.id)) },
                                 write: { settings, value in
                                     guard case .flag(let on) = value,
                                           let next = SmartCleanGroups.setting(group.id, on: on, in: settings.smartCleanGroupsOff) else { return }
                                     settings.smartCleanGroupsOff = next
                                 }, show: onOff)
            }
        }
        return items
    }

    private static let anyHour = "any"

    private static var alerts: [SettingsFileItem] {
        var items = [flag("alertsPaused", AlertTuningCopy.pause, \.alertsPaused),
                     flag("quietHoursOn", AlertTuningCopy.quiet, \.quietHoursOn),
                     SettingsFileItem(key: "quietHours", title: "Quiet hours’ times",
                                      read: { .list([String($0.quietHours.from), String($0.quietHours.to)]) },
                                      write: { settings, value in
                                          guard let (from, to) = hours(value) else { return }
                                          settings.quietHours = AlertMute.Hours(from: from, to: to)
                                      },
                                      show: { value in hours(value).map { "\(ScanScheduleCopy.clock($0.0))–\(ScanScheduleCopy.clock($0.1))" } ?? "" }),
                     flag("alertToasts", AlertsCopy.toastsTitle, \.alertToasts)]
        items += AlertKind.allCases.map { kind in member(notifyPrefix + kind.rawValue, "Notify: \(AlertTuning.standard.title(kind))", kind, \.alertsNotifying) }
        items += AlertKind.allCases.compactMap { kind in
            kind.level.map { level in
                SettingsFileItem(key: "alertLevels." + kind.rawValue, title: "Alert at: \(AlertTuning.standard.title(kind))",
                                 read: { .number($0.alertLevels[kind] ?? level.standard) },
                                 write: { settings, value in
                                     guard case .number(let new) = value else { return }
                                     var levels = settings.alertLevels
                                     levels[kind] = new
                                     settings.alertLevels = levels
                                 }, show: { shown($0) { "\($0)\(level.unit)" } })
            }
        }
        items += [number("warningLevels.cpu", AlertTuningCopy.cpuWarning, \.warningLevels.cpu) { "\($0)%" },
                  number("warningLevels.disk", AlertTuningCopy.diskWarning, \.warningLevels.disk) { "\($0)% used" },
                  number("alertCPUMinutes", AlertTuningCopy.cpuHold, \.alertCPUMinutes, AlertTuningCopy.minutes),
                  flag("alertMemoryAtWarning", "Memory alert at Warning", \.alertMemoryAtWarning),
                  number("alertAgainMinutes", AlertTuningCopy.again, \.alertAgainMinutes, AlertTuningCopy.minutes)]
        return items
    }

    // MARK: Shapes

    private static func flag(_ key: String, _ title: String, _ path: ReferenceWritableKeyPath<AppSettings, Bool>) -> SettingsFileItem {
        SettingsFileItem(key: key, title: title, read: { .flag($0[keyPath: path]) },
                         write: { if case .flag(let on) = $1 { $0[keyPath: path] = on } }, show: onOff)
    }

    private static func number(_ key: String, _ title: String, _ path: ReferenceWritableKeyPath<AppSettings, Int>,
                               _ words: @escaping (Int) -> String) -> SettingsFileItem {
        SettingsFileItem(key: key, title: title, read: { .number($0[keyPath: path]) },
                         write: { if case .number(let value) = $1 { $0[keyPath: path] = value } }, show: { shown($0, words) })
    }

    private static func choice<Value: RawRepresentable>(_ key: String, _ title: String, _ path: ReferenceWritableKeyPath<AppSettings, Value>,
                                                        title words: @escaping (Value) -> String) -> SettingsFileItem where Value.RawValue == String {
        SettingsFileItem(key: key, title: title, read: { .text($0[keyPath: path].rawValue) },
                         write: { if case .text(let name) = $1, let value = Value(rawValue: name) { $0[keyPath: path] = value } },
                         show: { if case .text(let name) = $0 { Value(rawValue: name).map(words) ?? name } else { "" } })
    }

    /// One member of a set of things switched on.
    private static func member<Value: Hashable>(_ key: String, _ title: String, _ value: Value,
                                                _ path: ReferenceWritableKeyPath<AppSettings, Set<Value>>) -> SettingsFileItem {
        SettingsFileItem(key: key, title: title, read: { .flag($0[keyPath: path].contains(value)) },
                         write: { settings, on in
                             guard case .flag(let on) = on else { return }
                             let now = settings[keyPath: path]
                             settings[keyPath: path] = on ? now.union([value]) : now.subtracting([value])
                         }, show: onOff)
    }

    private static func onOff(_ value: SettingsValue) -> String { value == .flag(true) ? "On" : "Off" }

    private static func shown(_ value: SettingsValue, _ words: (Int) -> String) -> String {
        if case .number(let number) = value { words(number) } else { "" }
    }

    private static func titles(_ value: SettingsValue) -> String {
        guard case .list(let names) = value, !names.isEmpty else { return "None" }
        return names.compactMap { MenuBarReading(rawValue: $0)?.title }.joined(separator: ", ")
    }

    private static func hours(_ value: SettingsValue) -> (Int, Int)? {
        guard case .list(let both) = value, both.count == 2, let from = Int(both[0]), let to = Int(both[1]) else { return nil }
        return (from, to)
    }
}

extension AppState {
    /// Import, once confirmed. Folders go in the way Settings adds them, and each kept path through core, which can refuse it. Returns what did
    /// not go in; nil when something runs and nothing was imported.
    func importSettings(_ plan: SettingsFile.Plan) async -> [(path: String, reason: String)]? {
        guard clean.canChangeIdleDays else { return nil }
        importsSettings = true
        var refused: [(path: String, reason: String)] = []
        // A schedule that was off may still hold an old yes to cleaning by itself, which no row of the question showed.
        if plan.schedulesScans, settings.scanSchedule == .off { settings.scanAlsoCleans = false }
        SettingsFile.apply(plan, to: settings)
        applyCleanChoices()
        settings.projectFolders += plan.projectFolders.filter { !settings.projectFolders.contains($0) }
        let folders = plan.leftOutFolders.filter { !settings.leftOutFolders.contains($0) }
        if !folders.isEmpty, !changeLeftOutFolders(settings.leftOutFolders + folders) {
            refused += folders.map { ($0, browsersUndoHold ?? LeftOutFolders.busy) }
        }
        refused += await clean.keep(paths: plan.keptPaths)
        // Before macOS asks about notifications, which can stay unanswered.
        importsSettings = false
        await alerts?.imported(asks: plan.turnsAlertsOn || (plan.schedulesScans && settings.alertsNotifying.contains(.scheduledScan)))
        await refreshLimits()
        return refused
    }
}
