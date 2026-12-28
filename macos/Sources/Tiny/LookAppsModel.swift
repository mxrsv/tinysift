
import Foundation
import TinyEngine

/// Where an app came from, as far as the app can tell (NL-F42, DS80). Core says when an app is a Homebrew cask (its `homebrew`, or with
/// `HomebrewUninstallSwitch` off its `blockedReason`) or part of macOS (`blockedReason`); an App Store app carries Apple's receipt in its bundle. Anything else is unknown, and the card shows no line.
enum LookAppSource: Equatable, Sendable {
    case homebrew, macOS, appStore

    var title: String {
        switch self {
        case .homebrew: "Homebrew"
        case .macOS: "macOS"
        case .appStore: "App Store"
        }
    }

    /// What core's refusal says, in the same words `UninstallCopy.blocked` reads; nil when core does not refuse the app.
    static func engine(_ blockedReason: String?) -> LookAppSource? {
        guard let blockedReason else { return nil }
        if blockedReason.contains("system app") { return .macOS }
        if blockedReason.contains("Homebrew") { return .homebrew }
        return nil
    }

    static func of(_ app: FfiInstalledApp, bundle: LookBundleFacts) -> LookAppSource? {
        engine(app.blockedReason) ?? (app.homebrew != nil ? .homebrew : bundle.appStore ? .appStore : nil)
    }
}

/// What an app's bundle says about itself (NL-F42, DS80): its version, the category it declares and whether the App Store installed
/// it. Read from `Contents/Info.plist` and the receipt, never from the network.
struct LookBundleFacts: Equatable, Sendable {
    var version: String?
    /// The declared category's name (`Developer Tools`), from `LSApplicationCategoryType`.
    var category: String?
    var appStore = false

    static func read(path: String) -> LookBundleFacts {
        let contents = URL(fileURLWithPath: path).appendingPathComponent("Contents")
        let info = NSDictionary(contentsOf: contents.appendingPathComponent("Info.plist")) as? [String: Any] ?? [:]
        let version = (info["CFBundleShortVersionString"] as? String ?? info["CFBundleVersion"] as? String)
            .map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
        let receipt = contents.appendingPathComponent("_MASReceipt/receipt").path
        return LookBundleFacts(version: version, category: (info["LSApplicationCategoryType"] as? String).flatMap(categoryName),
                               appStore: FileManager.default.fileExists(atPath: receipt))
    }

    /// `public.app-category.developer-tools` reads `Developer Tools`; Apple's names with `&` are written out.
    static func categoryName(_ identifier: String) -> String? {
        let prefix = "public.app-category."
        guard identifier.hasPrefix(prefix) else { return nil }
        let key = String(identifier.dropFirst(prefix.count))
        if let named = ampersand[key] { return named }
        let words = key.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    private static let ampersand = ["graphics-design": "Graphics & Design", "health-fitness": "Health & Fitness", "food-drink": "Food & Drink"]
}

/// Applications · Installed (NL-F40, NL-F41, AC-A2): the summary's total and parts, the list's rows and footer, from one list read.
/// The summary's total is the rows' sizes added up. A logic type: the checks read it.
struct LookInstalled {
    /// A part of the summary's stacked bar: one of the four largest apps (its hue the `index`-th of `Theme.Look.parts`), or the rest.
    struct Part: Equatable {
        let name: String
        let bytes: UInt64
        /// nil: `N others`, drawn in `well`.
        let hue: Int?
    }

    /// UR-A1: the Installed table's filter prompt (matches on the app's name).
    static let filterPrompt = "Filter apps"

    /// Largest first.
    let apps: [FfiInstalledApp]
    let rows: [LookTableRow]
    let totalBytes: UInt64
    let runningCount: Int
    let parts: [Part]

    init(apps listed: [FfiInstalledApp], running: Set<String>) {
        apps = listed.sorted { $0.sizeBytes != $1.sizeBytes ? $0.sizeBytes > $1.sizeBytes : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let largest = max(apps.first?.sizeBytes ?? 1, 1)
        rows = LookRowOrder.ranked(apps.map { app in
            let isRunning = running.contains(app.path)
            return LookTableRow(id: app.appId, name: app.name, processes: 1, icon: .item(.app(bundlePath: app.path)), category: .apps,
                                figure: ResourceFormat.fileBytes(app.sizeBytes), share: Double(app.sizeBytes) / Double(largest),
                                last: .text(UninstallCopy.lastUsed(days: app.lastUsedDays, running: isRunning)), value: Double(app.sizeBytes),
                                lastValue: Self.lastUsedRank(days: app.lastUsedDays, running: isRunning), running: isRunning,
                                note: app.homebrew != nil || LookAppSource.engine(app.blockedReason) == .homebrew ? Self.homebrewNote : nil)
        })
        totalBytes = apps.reduce(0) { $0.saturatingAdd($1.sizeBytes) }
        runningCount = apps.filter { running.contains($0.path) }.count
        let top = apps.prefix(Self.namedParts)
        let rest = apps.dropFirst(Self.namedParts)
        let restBytes = rest.reduce(UInt64(0)) { $0.saturatingAdd($1.sizeBytes) }
        parts = top.enumerated().map { Part(name: $1.name, bytes: $1.sizeBytes, hue: $0) }
            + (rest.isEmpty ? [] : [Part(name: "\(rest.count) \(rest.count == 1 ? "other" : "others")", bytes: restBytes, hue: nil)])
    }

    /// The stacked bar names the four largest apps (NL-F40).
    static let namedParts = 4
    static let homebrewNote = "Installed with Homebrew"
    /// `[I 41]`: the list sorts by Size (largest first), Name (A to Z) or Last used (most recent first).
    static let sorts: [(key: LookTableSort.Key, title: String)] = [(.main, "Size"), (.name, "Name"), (.last, "Last used")]

    /// `in 16 apps`.
    var appsLine: String { "in \(apps.count) \(apps.count == 1 ? "app" : "apps")" }
    /// The list's footer: `16 applications · 14.45 GB` (NL-F41).
    var footer: String { "\(apps.count) \(apps.count == 1 ? "application" : "applications") · \(ResourceFormat.fileBytes(totalBytes))" }

    /// The app the detail card shows: the picked one while it is listed, else the first row the table shows now (`shown`: filtered and sorted,
    /// DS65), so a typed query never leaves another app's card beside the table. Nothing shown and nothing picked: no card.
    func picked(_ id: String?, shown: [LookTableRow]) -> FfiInstalledApp? {
        func app(_ id: String) -> FfiInstalledApp? { apps.first { $0.appId == id } }
        return id.flatMap(app) ?? shown.first.flatMap { app($0.id) }
    }

    /// Whether this card is for TinySift itself: its own bundle or a process of this very app. It cannot quit itself, so it offers no Quit.
    static func isThisApp(path: String, group: AppGroup?, ownPID: UInt32 = UInt32(ProcessInfo.processInfo.processIdentifier),
                          ownBundlePath: String = Bundle.main.bundleURL.path) -> Bool {
        path == ownBundlePath || group?.members.contains { $0.pid == ownPID } == true
    }

    /// Sorting by `Last used`, most recent first: running (`Now`) above today, then fewer days ago; no record sorts last.
    static func lastUsedRank(days: UInt64?, running: Bool) -> Double? {
        if running { return 1 }
        return days.map { -Double($0) }
    }
}

