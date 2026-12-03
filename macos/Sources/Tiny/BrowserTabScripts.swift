import Foundation
import TinyEngine

// The AppleScript the Browsers page sends to list and close tabs (B14, B26; R10), and how its
// answer is read. Every script first asks whether the browser runs (`application id … is running` launches nothing) and answers
// `not-running` if it does not, so reading tabs never opens a browser; each runs inside AppleScript's own timeout. A window the list
// cannot read (Safari's Settings) is left out, but a timeout is never swallowed: it fails the whole read, which the page says.
//
// Checked against the dictionaries on 2026-11-22:
//   Chrome 157 and Brave (`Contents/Resources/scripting.sdef`, identical): windows › tabs, tab `id`/`title`/`URL` (text), window `mode`
//   ("normal" or "incognito"), `close`. Edge and Vivaldi ship Chromium's same dictionary; not installed here, so unverified.
//   Safari (`Safari.sdef` + CocoaStandard): windows › tabs, tab `name`/`URL`/`index`, window `id` (integer), `close`. Tabs have no id,
//   so a close names the window and the place, and closes only when the address there is still the one listed, compared with case
//   (AppleScript ignores case by default); the page reads the list again after every close, so a place is never used twice.
//   Arc: not installed here. Its dictionary is read from its public scripting use (windows › tabs with `id`, `title`, `URL`, and
//   `close` on a tab found by id); unverified on this Mac.
//
// Public API
//   BrowserTabScripts.list(kind:bundleID:)          the script that lists a browser's tabs
//   BrowserTabScripts.close(_:kind:bundleID:)       the script that closes one tab
//   BrowserTabScripts.tabs(from:kind:)              reads a list script's answer
//   BrowserTabScripts.literal(_:)                   a Swift string as an AppleScript string literal

enum BrowserTabScripts {
    static let notRunning = "not-running"
    static let closed = "closed"
    static let gone = "gone"

    static func list(kind: FfiBrowserKind, bundleID: String) -> String {
        let body: String
        switch kind {
        case .safari:
            // A window with no tabs (Settings) fails the read and is left out.
            body = """
                    repeat with w in windows
                        try
                            set end of out to {(id of w) as text, name of every tab of w, URL of every tab of w}
                        \(reraiseTimeout)
                        end try
                    end repeat
            """
        case .arc:
            body = """
                    repeat with w in windows
                        try
                            set end of out to {id of every tab of w, title of every tab of w, URL of every tab of w}
                        \(reraiseTimeout)
                        end try
                    end repeat
            """
        case .chrome, .brave, .edge, .vivaldi, .opera, .firefox:
            // Incognito windows are left out: the page never lists a private window's tabs.
            body = """
                    repeat with w in windows
                        set isPrivate to false
                        try
                            set isPrivate to ((mode of w) is "incognito")
                        \(reraiseTimeout)
                        end try
                        if not isPrivate then
                            try
                                set end of out to {id of every tab of w, title of every tab of w, URL of every tab of w}
                            \(reraiseTimeout)
                            end try
                        end if
                    end repeat
            """
        }
        return wrap(bundleID: bundleID, """
                set out to {}
        \(body)
                return out
        """)
    }

    static func close(_ tab: BrowserTab, kind: FfiBrowserKind, bundleID: String) -> String {
        switch tab.address {
        case .id(let id):
            return wrap(bundleID: bundleID, """
                    repeat with w in windows
                        repeat with t in (tabs of w)
                            if ((id of t) as text) is \(literal(id)) then
                                close t
                                return "\(closed)"
                            end if
                        end repeat
                    end repeat
                    return "\(gone)"
            """)
        case .place(let window, let index):
            return wrap(bundleID: bundleID, """
                    repeat with w in windows
                        if ((id of w) as text) is \(literal(window)) then
                            if (count of tabs of w) < \(index) then return "\(gone)"
                            set t to tab \(index) of w
                            set u to URL of t
                            if u is missing value then set u to ""
                            considering case
                                set same to (u is \(literal(tab.url)))
                            end considering
                            if same then
                                close t
                                return "\(closed)"
                            end if
                        end if
                    end repeat
                    return "\(gone)"
            """)
        }
    }

    /// AppleScript's timeout error (-1712): a per-window `try` passes it on instead of leaving the window out.
    static let timeoutError: Int32 = -1712

    private static let reraiseTimeout = """
    on error errText number errNum
        if errNum is \(timeoutError) then error errText number errNum
    """

    private static func wrap(bundleID: String, _ body: String) -> String {
        """
        if not (application id \(literal(bundleID)) is running) then return "\(notRunning)"
        with timeout of \(SystemBrowserTabSource.scriptTimeout) seconds
            tell application id \(literal(bundleID))
        \(body)
            end tell
        end timeout
        """
    }

    /// `text` as an AppleScript string literal: only `\` and `"` need escaping there, so an id, a URL or a title can never end the
    /// literal and run as script.
    static func literal(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    // MARK: Reading the answer

    /// A list script's answer: per window, Safari `{window id, names, URLs}`, the others `{ids, titles, URLs}`. A row whose lists differ
    /// in length is read as far as they agree; an item that is `missing value` reads as empty.
    static func tabs(from answer: NSAppleEventDescriptor, kind: FfiBrowserKind) -> [BrowserTab] {
        var tabs: [BrowserTab] = []
        for window in items(answer) {
            let parts = items(window)
            if kind == .safari {
                guard parts.count == 3, let windowID = parts[0].stringValue else { continue }
                let names = texts(parts[1]), urls = texts(parts[2])
                for index in 0..<min(names.count, urls.count) {
                    tabs.append(BrowserTab(address: .place(window: windowID, index: index + 1), title: names[index], url: urls[index]))
                }
            } else {
                guard parts.count == 3 else { continue }
                let ids = texts(parts[0]), titles = texts(parts[1]), urls = texts(parts[2])
                for index in 0..<min(ids.count, titles.count, urls.count) where !ids[index].isEmpty {
                    tabs.append(BrowserTab(address: .id(ids[index]), title: titles[index], url: urls[index]))
                }
            }
        }
        return tabs
    }

    private static func items(_ list: NSAppleEventDescriptor) -> [NSAppleEventDescriptor] {
        guard list.numberOfItems > 0 else { return [] }
        return (1...list.numberOfItems).compactMap { list.atIndex($0) }
    }

    /// A list of texts; a lone text (a one-item answer AppleScript did not wrap) reads as one.
    private static func texts(_ value: NSAppleEventDescriptor) -> [String] {
        if value.descriptorType == typeAEList { return items(value).map(text) }
        return [text(value)]
    }

    private static func text(_ value: NSAppleEventDescriptor) -> String {
        value.descriptorType == typeType ? "" : (value.stringValue ?? "")
    }
}
