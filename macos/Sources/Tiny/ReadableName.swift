import Foundation

// A name a person reads, from the identifier macOS keeps (`com.acme.paint.helper`). Pure words: nothing is looked up and nothing is
// guessed, so what is left is always written in the identifier. Every place that shortens one keeps the whole in its tooltip.
//
// Public API
//   ReadableName.short(_:)          an identifier without its maker's prefix: `paint.helper`; any other name as it is
//   ReadableName.part(of:owner:)    which piece of `owner` a name is: `helper`; nil where the name only repeats the owner's
//   ReadableName.isIdentifier(_:)   the name is an identifier, not words someone wrote

enum ReadableName {
    /// `com.acme.paint.helper` is `paint.helper` and `com.raycast` is `raycast`. The maker stays where what follows says nothing alone:
    /// `spotify.client`, `zoom.xos`.
    static func short(_ name: String) -> String {
        guard let split = Identifier(name) else { return name }
        let saysLittle = split.rest.first.map { $0.count < 4 || $0.first!.isNumber || itself.contains($0.lowercased()) || pieces.contains($0.lowercased()) }
        return ((saysLittle ?? true ? [split.maker] : []) + split.rest).joined(separator: ".")
    }

    /// `helper` for `com.apphousekitchen.aldente-pro-setapp.helper` of AlDente Pro; nil for `com.lwouis.alt-tab-macos` of AltTab and
    /// `com.spotify.client` of Spotify, which say nothing their owner's name does not.
    static func part(of name: String, owner: String) -> String? {
        let known = letters(owner)
        guard let split = Identifier(name) else { return letters(name) == known ? nil : name }
        var rest = split.rest
        if let first = rest.first, matches(letters(first), known) || (itself.contains(first.lowercased()) && matches(letters(split.maker), known)) {
            rest.removeFirst()
        }
        if rest.isEmpty { return split.rest.isEmpty && !matches(letters(split.maker), known) ? split.maker : nil }
        return rest.joined(separator: ".")
    }

    static func isIdentifier(_ name: String) -> Bool { Identifier(name) != nil }

    /// Words an app's own identifier ends in, and words for a piece of an app: neither says which app.
    private static let itself: Set<String> = ["app", "client", "desktop", "mac", "macos", "main", "osx"]
    private static let pieces: Set<String> = ["agent", "daemon", "helper", "launcher", "service", "updater"]

    /// `com.acme.paint.helper`: its maker and what follows. Nil for words, a path, a file's name (`Notes.app`) or a version.
    private struct Identifier {
        let maker: String
        let rest: [String]

        init?(_ name: String) {
            let parts = name.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard parts.count > 1, !parts.contains(""), !name.contains(where: { $0.isWhitespace || $0 == "/" }),
                  parts[0].allSatisfy({ $0.isASCII && $0.isLowercase }), parts.count > 2 || Self.roots.contains(parts[0]) else { return nil }
            maker = parts[1]
            rest = Array(parts.dropFirst(2))
        }

        /// What an identifier of two parts starts with; one of three or more may start with anything (`homebrew.mxcl.redis`).
        private static let roots: Set<String> = ["ai", "app", "at", "co", "com", "de", "dev", "eu", "fr", "io", "me", "net", "org", "sh", "so", "us"]
    }

    /// Lower case letters and digits alone; `+` is written `plus`, as in `optionsplus` of Logi Options+.
    private static func letters(_ text: String) -> String {
        String(text.replacingOccurrences(of: "+", with: "plus").lowercased().filter { $0.isLetter || $0.isNumber })
    }

    /// One holds the other. Two letters match too much by chance.
    private static func matches(_ piece: String, _ owner: String) -> Bool {
        piece == owner || (min(piece.count, owner.count) > 2 && (piece.contains(owner) || owner.contains(piece)))
    }
}
