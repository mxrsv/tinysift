import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

// Where an app built with electron-builder looks for its own updates (D322): `app-update.yml` in its bundle names a GitHub repository or
// a folder on the web, and a small file there (`latest-mac.yml`) names the newest version. Read by the rules of the app's own updater,
// electron-updater, so TinySift offers what the app would, and downloads the file the app would (`ElectronAppUpdate`).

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

/// The zip the app's own updater would download, and what its file must hash to.
struct ElectronDownload: Equatable, Sendable {
    let url: URL
    let sha512: Data
    var size: Int64?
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

    // MARK: The file to download

    /// The `files:` list of a `latest-mac.yml`: each item's `key: value` lines. Older files name one file at the top level instead.
    static func files(_ text: String) -> [[String: String]] {
        var files: [[String: String]] = [], inside = false
        for line in text.split(whereSeparator: \.isNewline) {
            let plain = line.drop { $0 == " " }
            if plain.count == line.count, !plain.hasPrefix("-") { inside = line.hasPrefix("files:"); continue }
            guard inside else { continue }
            if plain.hasPrefix("- ") { files.append([:]) }
            guard !files.isEmpty else { continue }
            files[files.count - 1].merge(values(String(plain.hasPrefix("- ") ? plain.dropFirst(2).drop { $0 == " " } : plain))) { first, _ in first }
        }
        if files.isEmpty {
            let top = values(text)
            if let path = top["path"] { files = [["url": path, "sha512": top["sha512"] ?? ""]] }
        }
        return files
    }

    /// The zip electron-updater takes on this Mac: one named for Apple silicon there, else one that is not. nil when it is not named plainly
    /// or has no hash to hold it to; then the app updates itself.
    static func download(in text: String, beside folder: URL, appleSilicon: Bool = Self.appleSilicon) -> ElectronDownload? {
        let files = files(text), named = files.filter { $0["url"]?.contains("arm64") == true }
        let fitting = appleSilicon && !named.isEmpty ? named : files.filter { $0["url"]?.contains("arm64") != true }
        guard let file = fitting.first(where: { $0["url"]?.lowercased().hasSuffix(".zip") == true }), let name = file["url"],
              let hash = file["sha512"].flatMap({ Data(base64Encoded: $0) }), hash.count == 64 else { return nil }
        let url: URL?
        let onGitHub = folder.host == "github.com"
        if name.contains("://") {
            // A release's files are all beside its list.
            url = onGitHub ? nil : AppBundleFacts.feed(name)
        } else {
            // GitHub keeps a file's spaces as hyphens.
            let plain = onGitHub ? name.replacingOccurrences(of: " ", with: "-") : name
            url = isName(plain.replacingOccurrences(of: " ", with: "-")) ? folder.appendingPathComponent(plain) : nil
        }
        return url.map { ElectronDownload(url: $0, sha512: hash, size: file["size"].flatMap { Int64($0) }) }
    }

    private static var appleSilicon: Bool {
        #if arch(arm64)
        true
        #else
        false
        #endif
    }

    // MARK: Asking

    enum Answer: Equatable, Sendable {
        /// Without a download only the app itself can install it.
        case newer(String, ElectronDownload?), newest
        /// No version there, or one older than the app: a source its developer left behind. It says nothing of the app.
        case useless
    }

    /// The newest version this app would find, read as the app's own updater reads it. Throws only when the source did not answer.
    func answer(for installed: SemanticVersion, _ fetcher: any ReleaseFetching, darwin: String = Self.darwin) async throws -> Answer {
        guard let (file, folder) = try await file(for: installed, fetcher) else { return .useless }
        let text = String(decoding: file, as: UTF8.self), values = Self.values(text)
        guard let version = values["version"].flatMap({ SemanticVersion($0) }), version >= installed else { return .useless }
        // An update still rolling out may not reach this Mac yet, and only the app knows.
        if let part = values["stagingPercentage"].flatMap({ Int($0.prefix { $0.isNumber }) }), part < 100 { return .newest }
        // Like the app's updater, a system it cannot read holds nothing back.
        if let least = values["minimumSystemVersion"].flatMap({ SemanticVersion($0) }), let system = SemanticVersion(darwin), system < least { return .newest }
        return version > installed ? .newer(version.text, Self.download(in: text, beside: folder)) : .newest
    }

    /// The file, and the folder its downloads are in. nil when the list has no release for this app.
    private func file(for installed: SemanticVersion, _ fetcher: any ReleaseFetching) async throws -> (Data, URL)? {
        switch place {
        case .folder(let folder): return (try await fetcher.fetch(folder.appendingPathComponent("\(channel)-mac.yml")), folder)
        case .github(let owner, let repo):
            let releases = "https://github.com/\(owner)/\(repo)/releases"
            func fetch(_ address: String) async throws -> (Data, URL) {
                guard let url = URL(string: releases + address) else { throw URLError(.badURL) }
                return (try await fetcher.fetch(url), url.deletingLastPathComponent())
            }
            // An app on a release looks at the newest release alone; one on a beta or a nightly follows its channel in the list.
            guard let follows = installed.channel else { return try await fetch("/latest/download/\(channel)-mac.yml") }
            guard let tag = Self.tag(in: ReleaseTags.read(try await fetch(".atom").0), following: follows) else { return nil }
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
