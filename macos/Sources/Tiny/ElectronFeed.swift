import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

// Where an app built with electron-builder looks for its own updates (D322): `app-update.yml` in its bundle names a GitHub repository or
// a folder on the web, and a small file there (`latest-mac.yml`) names the newest version. Read by the rules of the app's own updater,
// electron-updater, so TinySift offers what the app would. Only the version is read: the app installs the update itself.

/// A version as semver.org has it: `1.4.2`, `v0.3.0-nightly.12`. electron-updater reads no other.
struct SemanticVersion: Comparable {
    let numbers: [Int]
    let suffix: [String]
    /// As it was written, without the build number after a `+`.
    let text: String

    init?(_ text: String) {
        guard text.count <= 64 else { return nil }
        let whole = (text.hasPrefix("v") ? text.dropFirst() : text[...]).split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false)
        guard whole.count == 1 || Self.names(whole[1]) != nil else { return nil }
        let version = whole[0]
        let parts = version.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let numbers = parts[0].split(separator: ".", omittingEmptySubsequences: false).compactMap(Self.number)
        guard numbers.count == 3, parts[0].filter({ $0 == "." }).count == 2 else { return nil }
        guard let suffix = parts.count == 2 ? Self.names(parts[1]) : [],
              suffix.allSatisfy({ !$0.allSatisfy(\.isNumber) || Self.number($0[...]) != nil }) else { return nil }
        self.numbers = numbers
        self.suffix = suffix
        self.text = String(version)
    }

    /// `nightly` of `0.3.0-nightly.12`; nil for a release.
    var channel: String? { suffix.first }

    static func < (a: SemanticVersion, b: SemanticVersion) -> Bool {
        if a.numbers != b.numbers { return a.numbers.lexicographicallyPrecedes(b.numbers) }
        // A release comes after everything that led to it.
        if a.suffix.isEmpty || b.suffix.isEmpty { return !a.suffix.isEmpty && b.suffix.isEmpty }
        for (x, y) in zip(a.suffix, b.suffix) where x != y {
            switch (number(x[...]), number(y[...])) {
            case let (m?, n?): return m < n
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return x < y
            }
        }
        return a.suffix.count < b.suffix.count
    }

    /// Digits with no zero before them.
    private static func number(_ text: Substring) -> Int? {
        text.allSatisfy { $0.isASCII && $0.isNumber } && (text == "0" || text.first != "0") ? Int(text) : nil
    }

    /// The parts between dots, each of plain letters, digits and hyphens.
    private static func names(_ text: Substring) -> [String]? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        return parts.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } } ? parts : nil
    }
}

/// What `app-update.yml` says. A private repository, another host and every other kind of server are left out: they need a login or rules
/// of their own.
struct ElectronFeed: Equatable, Sendable {
    enum Place: Equatable, Sendable {
        case github(owner: String, repo: String)
        /// A folder, its address ending in `/`.
        case folder(URL)
    }

    let place: Place
    /// The channel's file, without `-mac.yml`.
    var channel = "latest"

    init?(_ text: String) {
        let values = Self.values(text)
        if let named = values["channel"] {
            guard Self.isName(named) else { return nil }
            channel = named
        }
        switch values["provider"] {
        case "github":
            guard let owner = values["owner"], let repo = values["repo"], Self.isName(owner), Self.isName(repo),
                  ["github.com", nil].contains(values["host"]), values["private"] != "true", values["token"] == nil else { return nil }
            place = .github(owner: owner, repo: repo)
        case "generic":
            guard let address = values["url"], let url = AppBundleFacts.feed(address), url.query == nil, url.fragment == nil else { return nil }
            place = .folder(url.absoluteString.hasSuffix("/") ? url : url.appendingPathComponent("", isDirectory: true))
        default: return nil
        }
    }

    static func read(contents: URL) -> ElectronFeed? {
        guard let data = try? Data(contentsOf: contents.appendingPathComponent("Resources/app-update.yml")) else { return nil }
        return String(data: data, encoding: .utf8).flatMap(ElectronFeed.init)
    }

    /// The top level's `key: value` lines, which is all these two files need of YAML. Lists and nested keys are passed over.
    static func values(_ text: String) -> [String: String] {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let first = line.first, !first.isWhitespace, first != "#", first != "-", let colon = line.firstIndex(of: ":") else { continue }
            var value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if let quote = value.first, quote == "'" || quote == "\"" {
                guard let end = value.dropFirst().firstIndex(of: quote) else { continue }
                value = String(value[value.index(after: value.startIndex)..<end])
            } else if let note = value.range(of: " #") {
                value = value[..<note.lowerBound].trimmingCharacters(in: .whitespaces)
            }
            if !value.isEmpty { values[String(line[..<colon])] = value }
        }
        return values
    }

    /// Fits in an address as it is, and is no step up in it.
    private static func isName(_ text: String) -> Bool {
        !text.isEmpty && !text.allSatisfy { $0 == "." } && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.+".contains($0)) }
    }

    // MARK: Asking

    enum Answer: Equatable, Sendable {
        case newer(String), newest
        /// No version there, or one older than the app: a source its developer left behind. It says nothing of the app.
        case useless
    }

    /// The newest version this app would find, read as the app's own updater reads it. Throws only when the source did not answer.
    func answer(for installed: SemanticVersion, _ fetcher: any ReleaseFetching, darwin: String = Self.darwin) async throws -> Answer {
        guard let file = try await file(for: installed, fetcher) else { return .useless }
        let values = Self.values(String(decoding: file, as: UTF8.self))
        guard let version = values["version"].flatMap({ SemanticVersion($0) }), version >= installed else { return .useless }
        // An update still rolling out may not reach this Mac yet, and only the app knows.
        if let part = values["stagingPercentage"].flatMap({ Int($0.prefix { $0.isNumber }) }), part < 100 { return .newest }
        // Like the app's updater, a system it cannot read holds nothing back.
        if let least = values["minimumSystemVersion"].flatMap({ SemanticVersion($0) }), let system = SemanticVersion(darwin), system < least { return .newest }
        return version > installed ? .newer(version.text) : .newest
    }

    /// nil when the list has no release for this app.
    private func file(for installed: SemanticVersion, _ fetcher: any ReleaseFetching) async throws -> Data? {
        switch place {
        case .folder(let folder): return try await fetcher.fetch(folder.appendingPathComponent("\(channel)-mac.yml"))
        case .github(let owner, let repo):
            let releases = "https://github.com/\(owner)/\(repo)/releases"
            func fetch(_ address: String) async throws -> Data {
                guard let url = URL(string: releases + address) else { throw URLError(.badURL) }
                return try await fetcher.fetch(url)
            }
            // An app on a release looks at the newest release alone; one on a beta or a nightly follows its channel in the list.
            guard let follows = installed.channel else { return try await fetch("/latest/download/\(channel)-mac.yml") }
            guard let tag = Self.tag(in: ReleaseTags.read(try await fetch(".atom")), following: follows) else { return nil }
            let own = SemanticVersion(tag)?.channel ?? channel
            guard own != "latest" else { return try await fetch("/download/\(tag)/latest-mac.yml") }
            do { return try await fetch("/download/\(tag)/\(own)-mac.yml") } catch { return try await fetch("/download/\(tag)/latest-mac.yml") }
        }
    }

    /// The first tag, newest first, an app on `channel` takes: its own channel's, and for an alpha or a beta also a step nearer to release.
    static func tag(in tags: [String], following channel: String) -> String? {
        tags.first { tag in
            guard isName(tag), let version = SemanticVersion(tag) else { return false }
            if version.channel == channel { return true }
            guard ["alpha", "beta"].contains(channel) else { return false }
            return version.channel == nil || (channel == "alpha" && version.channel == "beta")
        }
    }

    /// The kernel's version, which is what `minimumSystemVersion` is held against in these files.
    static var darwin: String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.release) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

/// The tags in GitHub's public list of a repository's releases, in its order.
private final class ReleaseTags: NSObject, XMLParserDelegate {
    private var tags: [String] = []
    private var inEntry = false

    static func read(_ data: Data) -> [String] {
        let reader = ReleaseTags(), parser = XMLParser(data: data)
        parser.delegate = reader
        return parser.parse() ? reader.tags : []
    }

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        if element == "entry" { inEntry = true }
        guard inEntry, element == "link", let link = attributes["href"], let mark = link.range(of: "/releases/tag/") else { return }
        tags.append(String(link[mark.upperBound...]))
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        if element == "entry" { inEntry = false }
    }
}
