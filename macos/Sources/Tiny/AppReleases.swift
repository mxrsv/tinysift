import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

// Newer versions of apps Homebrew does not manage (D322): where one is read from, and what is newer. Nothing here installs.
// Read directly rather than through Sparkle's updater, which writes "last checked" into the other app's own settings and so would put off
// that app's own check each time TinySift looks. Sparkle does every check again before it replaces an app (`SparkleAppUpdate`); an Electron app
// is held to its hash and signature (`ElectronAppUpdate`).

/// A newer version of an installed app, and who can install it.
struct AppRelease: Identifiable, Equatable, Sendable {
    enum Way: Equatable, Sendable {
        /// TinySift, from the app's own Sparkle feed or, for an Electron app, the file its updater would take.
        case here
        /// The App Store alone: the app's page in it.
        case appStore(URL)
        /// The app, once it is opened.
        case itself
    }

    /// The bundle path.
    let path: String
    let name: String
    let from: String
    let to: String
    /// The installed `CFBundleVersion`: what tells whether the app was replaced.
    let build: String
    /// The feed the version was read from and its `CFBundleVersion`: Sparkle may install that one alone.
    var feed: URL?
    var offered = ""
    /// What an Electron app's own source names for this Mac.
    var download: ElectronDownload?
    let way: Way
    var id: String { path }

    /// Whether the bundle is still the one this was found for. Some apps keep one build number for every version.
    func isInstalledOver(_ now: AppBundleFacts) -> Bool { now.build == build && now.version == from }
}

/// What an app's bundle says about itself. Read from the file each time: `Bundle` keeps what an app said before its update.
struct AppBundleFacts: Equatable, Sendable {
    let path: String
    let name: String
    let identifier: String
    /// The version people see (`CFBundleShortVersionString`).
    let version: String
    /// `CFBundleVersion`, which Sparkle compares.
    let build: String
    let feed: URL?
    /// Where an app built with electron-builder looks.
    let electron: ElectronFeed?
    let fromAppStore: Bool
    /// The person owns the bundle, is in its group and may replace it: that takes a password otherwise. Never a link to an app.
    let replaceable: Bool

    init(path: String, name: String, identifier: String, version: String, build: String, feed: URL? = nil, electron: ElectronFeed? = nil,
         fromAppStore: Bool = false, replaceable: Bool = true) {
        self.path = path
        self.name = name
        self.identifier = identifier
        self.version = version
        self.build = build
        self.feed = feed
        self.electron = electron
        self.fromAppStore = fromAppStore
        self.replaceable = replaceable
    }

    static func read(path: String, name: String) -> AppBundleFacts? {
        let contents = URL(fileURLWithPath: path).appendingPathComponent("Contents")
        guard let data = try? Data(contentsOf: contents.appendingPathComponent("Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let identifier = info["CFBundleIdentifier"] as? String, !identifier.isEmpty else { return nil }
        let files = FileManager.default
        let folder = (path as NSString).deletingLastPathComponent
        let attributes = try? files.attributesOfItem(atPath: path)
        // A link to an app kept elsewhere: Sparkle would put the new app in the link's place and leave the old one, which may be Homebrew's.
        let isLink = attributes?[.type] as? FileAttributeType == .typeSymbolicLink
        let owner = attributes?[.ownerAccountID] as? NSNumber, group = attributes?[.groupOwnerAccountID] as? NSNumber
        let build = info["CFBundleVersion"] as? String ?? ""
        return AppBundleFacts(path: path, name: name, identifier: identifier, version: info["CFBundleShortVersionString"] as? String ?? build,
                              build: build, feed: feed(info["SUFeedURL"] as? String), electron: ElectronFeed.read(contents: contents),
                              fromAppStore: files.fileExists(atPath: contents.appendingPathComponent("_MASReceipt/receipt").path),
                              replaceable: !isLink && mayGive(owner: owner?.uint32Value, group: group?.uint32Value)
                                  && files.isWritableFile(atPath: path) && files.isWritableFile(atPath: folder))
    }

    /// Whether the person can give a new bundle this owner and group without an administrator.
    static func mayGive(owner: uid_t?, group: gid_t?) -> Bool {
        guard let owner, let group, owner == getuid() else { return false }
        var groups = [gid_t](repeating: 0, count: max(0, Int(getgroups(0, nil))))
        let count = getgroups(Int32(groups.count), &groups)
        return group == getgid() || groups.prefix(max(0, Int(count))).contains(group)
    }

    /// A feed is read only over https and without a login in it.
    static func feed(_ text: String?) -> URL? {
        guard let text = text?.trimmingCharacters(in: CharacterSet(charactersIn: "'\" \n")), let parts = URLComponents(string: text),
              parts.scheme?.lowercased() == "https", parts.host?.isEmpty == false, parts.user == nil, parts.password == nil else { return nil }
        return parts.url
    }
}

/// Versions compared only when both are plain numbers with dots. Anything else (`1.2b3`, `latest`) is never called newer: a missed update
/// costs less than one that is not there.
enum AppVersion {
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let new = numbers(candidate), let old = numbers(current) else { return false }
        for index in 0..<max(new.count, old.count) {
            let a = index < new.count ? new[index] : 0, b = index < old.count ? old[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    /// Homebrew's list can carry more parts than the version an app shows (`2026.2.3.7` for `2026.2`), so extra parts alone are no news
    /// unless the app's build has them too.
    static func isNewer(listed: String, than app: AppBundleFacts) -> Bool {
        guard isNewer(listed, than: app.version), let new = numbers(listed), let shown = numbers(app.version) else { return false }
        guard new.count > shown.count, new.starts(with: shown) else { return true }
        guard let build = numbers(app.build), build.count == new.count, build.starts(with: shown) else { return false }
        return isNewer(listed, than: app.build)
    }

    /// Whether this macOS is at least `minimum`; an unreadable minimum is not met.
    static func runs(minimum: String?, on system: String) -> Bool {
        guard let minimum, !minimum.isEmpty else { return true }
        return numbers(minimum) != nil && !isNewer(minimum, than: system)
    }

    static var system: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    private static func numbers(_ text: String) -> [Int]? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part in part.allSatisfy { $0.isASCII && $0.isNumber } ? Int(part) : nil }
        return numbers.count == parts.count ? numbers : nil
    }
}

// MARK: Sparkle's feed

/// The newest release a Sparkle feed offers everyone on this macOS, by the rules Sparkle itself applies.
final class AppcastReader: NSObject, XMLParserDelegate {
    struct Item: Equatable {
        var build = "", version = "", minimum: String?, maximum: String?
        /// A beta or another channel, another system, or a page to read rather than an update.
        var apart = false
        /// There is something to download, in a form that replaces the app.
        var download = false
        /// The least build it updates, and the least one it updates without asking: a step to a new major version, often a paid one.
        var leastBuild: String?, leastBuildUnasked: String?
    }

    private var items: [Item] = []
    private var item: Item?
    private var text = ""

    /// `asks`: only a step the app itself must ask about is on offer.
    static func newest(in data: Data, system: String, installed: String) -> (item: Item, asks: Bool)? {
        let reader = AppcastReader(), parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { return nil }
        let offered = reader.items.filter { item in
            guard !item.apart, item.download, AppVersion.isNewer(item.build, than: installed), AppVersion.runs(minimum: item.minimum, on: system),
                  AppVersion.runs(minimum: item.leastBuild, on: installed) else { return false }
            guard let maximum = item.maximum, !maximum.isEmpty else { return true }
            return !AppVersion.isNewer(system, than: maximum)
        }
        let unasked = offered.filter { AppVersion.runs(minimum: $0.leastBuildUnasked, on: installed) }
        if let item = last(unasked) { return (item, false) }
        return last(offered).map { ($0, true) }
    }

    private static func last(_ items: [Item]) -> Item? {
        items.reduce(nil) { best, item in
            guard let best else { return item }
            return AppVersion.isNewer(item.build, than: best.build) ? item : best
        }
    }

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        text = ""
        switch element {
        case "item": item = Item()
        case "enclosure":
            // A smaller download from one older build, listed beside the whole one.
            guard attributes["sparkle:deltaFrom"] == nil else { break }
            let file = attributes["url"].flatMap { URL(string: $0) }
            item?.download = file != nil
            if ["pkg", "mpkg"].contains(file?.pathExtension.lowercased()) { item?.apart = true }
            if let build = attributes["sparkle:version"] { item?.build = build }
            if let version = attributes["sparkle:shortVersionString"] { item?.version = version }
            if let system = attributes["sparkle:os"], system != "macos" { item?.apart = true }
            // An installer package asks for a password and does more than replace the app.
            if let kind = attributes["sparkle:installationType"], kind != "application" { item?.apart = true }
        case "sparkle:informationalUpdate": item?.apart = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        switch element {
        case "sparkle:version": item?.build = value
        case "sparkle:shortVersionString": item?.version = value
        case "sparkle:minimumSystemVersion": item?.minimum = value
        case "sparkle:maximumSystemVersion": item?.maximum = value
        case "sparkle:minimumUpdateVersion": item?.leastBuild = value
        case "sparkle:minimumAutoupdateVersion": item?.leastBuildUnasked = value
        case "sparkle:channel": if !value.isEmpty { item?.apart = true }
        case "item":
            if let item { items.append(item) }
            item = nil
        default: break
        }
    }
}

// MARK: The App Store's lookup

/// What Apple's public lookup says of the Mac apps asked for, by bundle identifier.
enum AppStoreLookup {
    struct Entry: Equatable { let version: String, page: URL, minimum: String? }

    /// Identifiers asked for at once.
    static let batch = 50

    static func url(_ identifiers: [String], country: String) -> URL? {
        var parts = URLComponents(string: "https://itunes.apple.com/lookup")
        parts?.queryItems = [URLQueryItem(name: "bundleId", value: identifiers.joined(separator: ",")),
                             URLQueryItem(name: "entity", value: "desktopSoftware"), URLQueryItem(name: "country", value: country),
                             URLQueryItem(name: "limit", value: "200")]
        return parts?.url
    }

    static func entries(in data: Data) -> [String: Entry] {
        guard let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = answer["results"] as? [[String: Any]] else { return [:] }
        var entries: [String: Entry] = [:]
        for result in results {
            // An iPad app with the same identifier has versions of its own.
            guard result["kind"] as? String == "mac-software", let identifier = result["bundleId"] as? String,
                  let version = result["version"] as? String, let page = page(result["trackViewUrl"] as? String) else { continue }
            entries[identifier] = Entry(version: version, page: page, minimum: result["minimumOsVersion"] as? String)
        }
        return entries
    }

    /// The page in the App Store app, not in the browser.
    static func page(_ link: String?) -> URL? {
        guard let link, var parts = URLComponents(string: link), parts.scheme == "https", parts.host == "apps.apple.com" else { return nil }
        parts.scheme = "macappstore"
        parts.queryItems = nil
        return parts.url
    }
}

// MARK: Homebrew's public list

/// Versions of apps that update themselves, from the list Homebrew publishes. It is read as a list only: Homebrew need not be installed,
/// and nothing is installed from it.
struct SelfUpdatingApps: Equatable, Sendable {
    static let url = URL(string: "https://formulae.brew.sh/api/cask.json")!

    struct Entry: Equatable, Sendable { let version: String, minimum: String?, mentions: String }

    /// By the app's file name.
    private(set) var entries: [String: [Entry]] = [:]

    /// macOS names as Homebrew writes them. One newer than these reads the list's own first answer, which is for the newest macOS.
    private static let names = ["14": "sonoma", "15": "sequoia", "26": "tahoe"]

    private static func key(_ system: String) -> String? {
        let name = system.split(separator: ".").first.flatMap { names[String($0)] }
        #if arch(arm64)
        return name.map { "arm64_" + $0 }
        #else
        return name
        #endif
    }

    init(data: Data, system: String) throws {
        guard let casks = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw CocoaError(.fileReadCorruptFile) }
        for listed in casks {
            // What differs on this macOS, over what holds on the newest.
            let variation = Self.key(system).flatMap { (listed["variations"] as? [String: Any])?[$0] as? [String: Any] } ?? [:]
            let cask = listed.merging(variation) { _, here in here }
            guard cask["auto_updates"] as? Bool == true, let version = cask["version"] as? String,
                  let artifacts = cask["artifacts"] as? [[String: Any]] else { continue }
            // `1.2.3,456`: what follows the comma is the download's own number.
            let shown = version.split(separator: ",").first.map(String.init) ?? version
            let system = (cask["depends_on"] as? [String: Any])?["macos"] as? [String: Any]
            let mentions = String(data: (try? JSONSerialization.data(withJSONObject: artifacts)) ?? Data(), encoding: .utf8)?.lowercased() ?? ""
            let entry = Entry(version: shown, minimum: (system?[">="] as? [String])?.first, mentions: mentions)
            for name in artifacts.compactMap({ Self.app($0) }) { entries[name, default: []].append(entry) }
        }
    }

    private static func app(_ artifact: [String: Any]) -> String? {
        guard let parts = artifact["app"] as? [Any] else { return nil }
        let target = parts.lazy.compactMap { ($0 as? [String: Any])?["target"] as? String }.first ?? parts.first as? String
        return target.map { ($0 as NSString).lastPathComponent }
    }

    /// The one entry that names this app's file and its identifier: a name alone can be another developer's app.
    func entry(for app: AppBundleFacts) -> Entry? {
        let named = entries[(app.path as NSString).lastPathComponent] ?? []
        let identifier = app.identifier.lowercased()
        let same = named.filter { Self.names($0.mentions, identifier) }
        return same.count == 1 ? same.first : nil
    }

    /// `com.example.app` in the text, and not as the start of `com.example.app2` or the end of `x.com.example.app`.
    private static func names(_ text: String, _ identifier: String) -> Bool {
        var rest = text[...]
        while let found = rest.range(of: identifier) {
            let before = found.lowerBound == text.startIndex ? nil : text[text.index(before: found.lowerBound)]
            let after = found.upperBound == text.endIndex ? nil : text[found.upperBound]
            let joins: (Character?) -> Bool = { $0.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } ?? false }
            if !joins(before), before != ".", !joins(after) { return true }
            rest = rest[found.upperBound...]
        }
        return false
    }
}

// MARK: One check of every app

/// Fetches a public file. The app's asks the network; checks answer from memory.
protocol ReleaseFetching: Sendable {
    func fetch(_ url: URL) async throws -> Data
}

struct WebReleaseFetcher: ReleaseFetching {
    /// Homebrew's list is about 15 MB; a feed far less.
    static let limit = 40 * 1024 * 1024

    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 30
        settings.httpShouldSetCookies = false
        settings.httpCookieAcceptPolicy = .never
        return URLSession(configuration: settings)
    }()

    func fetch(_ url: URL) async throws -> Data {
        let (data, response) = try await Self.session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= Self.limit else { throw URLError(.badServerResponse) }
        return data
    }
}

enum AppReleaseCheck {
    struct Answer: Equatable, Sendable {
        var releases: [AppRelease] = []
        /// Nothing answered: the Mac is most likely offline.
        var offline = false
        /// The App Store, Homebrew's list or every one of several feeds of one kind did not answer: the check is worth repeating soon. One
        /// dead feed is no reason to.
        var incomplete = false
        /// Apps whose source did not answer: what was known of them still stands.
        var unanswered: Set<String> = []
    }

    /// Feeds asked at once.
    static let feedsAtOnce = 6

    /// Where each app is looked for: the App Store for an app from it, else the app's own feed, else Homebrew's list. That list also
    /// answers for an Electron app whose own source did not.
    static func run(_ apps: [AppBundleFacts], with fetcher: any ReleaseFetching, country: String, system: String = AppVersion.system) async -> Answer {
        let store = apps.filter(\.fromAppStore), others = apps.filter { !$0.fromAppStore }
        let fed = others.filter { $0.feed != nil }, plain = others.filter { $0.feed == nil }
        async let bought = appStore(store, fetcher, country: country, system: system)
        async let own = feeds(fed, fetcher, system: system)
        async let electron = electronFeeds(plain.filter { $0.electron != nil }, fetcher)
        async let listed = selfUpdating(plain, fetcher, system: system)
        var asking = await electron, list = await listed
        // One of the two speaks for an Electron app: its own source, else the list when it knows the app.
        let known = Set(asking?.heard ?? [])
        list?.releases.removeAll { known.contains($0.path) }
        list?.unanswered.removeAll { known.contains($0) }
        let spoken = Set(list?.heard ?? [])
        asking?.unanswered.removeAll { spoken.contains($0) }
        let parts = await [bought, own, list, asking]
        let asked = parts.compactMap { $0 }
        let releases = asked.flatMap(\.releases).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let offline = !asked.isEmpty && asked.allSatisfy { !$0.answered }
        let feedsFailed = [parts[1], parts[3]].contains { $0.map { $0.asked > 1 && !$0.answered } ?? false }
        let incomplete = offline || feedsFailed || [parts[0], parts[2]].contains { $0?.unanswered.isEmpty == false }
        return Answer(releases: releases, offline: offline, incomplete: incomplete, unanswered: Set(asked.flatMap(\.unanswered)))
    }

    private struct Part: Sendable {
        var releases: [AppRelease] = [], answered = false, unanswered: [String] = []
        /// Apps this source knows, with something newer or not.
        var heard: [String] = []
        /// How many sources of their own the apps have.
        var asked = 0
    }

    private static func appStore(_ apps: [AppBundleFacts], _ fetcher: any ReleaseFetching, country: String, system: String) async -> Part? {
        guard !apps.isEmpty else { return nil }
        var part = Part()
        for start in stride(from: 0, to: apps.count, by: AppStoreLookup.batch) {
            let batch = apps[start..<min(start + AppStoreLookup.batch, apps.count)]
            guard let url = AppStoreLookup.url(batch.map(\.identifier), country: country), let data = try? await fetcher.fetch(url) else {
                part.unanswered += batch.map(\.path)
                continue
            }
            part.answered = true
            let entries = AppStoreLookup.entries(in: data)
            for app in batch {
                guard let entry = entries[app.identifier], AppVersion.runs(minimum: entry.minimum, on: system),
                      AppVersion.isNewer(entry.version, than: app.version) else { continue }
                part.releases.append(AppRelease(path: app.path, name: app.name, from: app.version, to: entry.version, build: app.build,
                                               way: .appStore(entry.page)))
            }
        }
        return part
    }

    private static func feeds(_ apps: [AppBundleFacts], _ fetcher: any ReleaseFetching, system: String) async -> Part? {
        guard !apps.isEmpty else { return nil }
        return await withTaskGroup(of: (String?, AppRelease?).self) { group in
            var part = Part(asked: apps.count), waiting = apps[...]
            func next() {
                guard let app = waiting.popFirst(), let feed = app.feed else { return }
                group.addTask {
                    guard let data = try? await fetcher.fetch(feed) else { return (app.path, nil) }
                    return (nil, release(of: app, in: data, system: system))
                }
            }
            for _ in 0..<feedsAtOnce { next() }
            while let (unanswered, release) = await group.next() {
                if let unanswered { part.unanswered.append(unanswered) } else { part.answered = true }
                if let release { part.releases.append(release) }
                next()
            }
            return part
        }
    }

    /// The feed's newest release, when its build is newer. An app TinySift may not replace still updates itself.
    static func release(of app: AppBundleFacts, in feed: Data, system: String) -> AppRelease? {
        guard let (item, asks) = AppcastReader.newest(in: feed, system: system, installed: app.build) else { return nil }
        return AppRelease(path: app.path, name: app.name, from: app.version, to: item.version.isEmpty ? item.build : item.version,
                          build: app.build, feed: app.feed, offered: item.build, way: app.replaceable && !asks ? .here : .itself)
    }

    private static func electronFeeds(_ apps: [AppBundleFacts], _ fetcher: any ReleaseFetching) async -> Part? {
        // An app whose own version cannot be compared is not asked for, so it says nothing of the network either.
        let sources = apps.compactMap { app in
            if let feed = app.electron, let installed = SemanticVersion(app.version) { (app: app, feed: feed, installed: installed) } else { nil }
        }
        guard !sources.isEmpty else { return nil }
        return await withTaskGroup(of: (AppBundleFacts, ElectronFeed.Answer?).self) { group in
            var part = Part(asked: sources.count), waiting = sources[...]
            func next() {
                guard let (app, feed, installed) = waiting.popFirst() else { return }
                group.addTask { (app, try? await feed.answer(for: installed, fetcher)) }
            }
            for _ in 0..<feedsAtOnce { next() }
            while let (app, answer) = await group.next() {
                if answer == nil { part.unanswered.append(app.path) } else { part.answered = true }
                if answer != nil, answer != .useless { part.heard.append(app.path) }
                if case .newer(let version, let download) = answer {
                    part.releases.append(AppRelease(path: app.path, name: app.name, from: app.version, to: version, build: app.build, download: download,
                                                   way: app.replaceable && download != nil ? .here : .itself))
                }
                next()
            }
            return part
        }
    }

    private static func selfUpdating(_ apps: [AppBundleFacts], _ fetcher: any ReleaseFetching, system: String) async -> Part? {
        guard !apps.isEmpty else { return nil }
        guard let data = try? await fetcher.fetch(SelfUpdatingApps.url), let list = try? SelfUpdatingApps(data: data, system: system) else {
            return Part(unanswered: apps.map(\.path))
        }
        let known = apps.compactMap { app in list.entry(for: app).map { (app, $0) } }
        let releases = known.compactMap { app, entry -> AppRelease? in
            guard AppVersion.runs(minimum: entry.minimum, on: system),
                  AppVersion.isNewer(listed: entry.version, than: app) else { return nil }
            return AppRelease(path: app.path, name: app.name, from: app.version, to: entry.version, build: app.build, way: .itself)
        }
        return Part(releases: releases, answered: true, heard: known.map(\.0.path))
    }
}
