import AppKit
import ApplicationServices
import Foundation
import TinyEngine
import os

// Where the Browsers page reads and closes open tabs (B3, B14, B22, B26; R10;
// task 09). A tab is its title and address, never a figure: no browser says what one tab uses (B3).
// Safari, Chrome, Brave, Edge, Vivaldi and Arc answer AppleScript; Firefox has no such dictionary, and Opera waits for a check (B26).
// Nothing here can raise a system prompt except `requestAccess`, which the page calls only from the person's `Allow…` (B22).
//
// Public API
//   BrowserTabSupport, FfiBrowserKind.tabSupport   which browsers list tabs
//   BrowserTabsAccess                              what macOS answers for Automation of one browser
//   BrowserTab                                     one open tab: where it is, its title and its address
//   BrowserTabsError                               why a read or a close gave nothing
//   BrowserTabSource                               the four calls; `SystemBrowserTabSource` is the real one

enum BrowserTabSupport: Equatable, Sendable {
    /// The browser answers AppleScript for its windows and tabs.
    case scriptable
    /// Firefox: no AppleScript dictionary, so the page says it cannot list them.
    case firefox
    /// Not listed yet (Opera, B26): no tab card.
    case none
}

extension FfiBrowserKind {
    var tabSupport: BrowserTabSupport {
        switch self {
        case .safari, .chrome, .brave, .edge, .vivaldi, .arc: .scriptable
        case .firefox: .firefox
        case .opera: .none
        }
    }
}

/// What macOS answers for sending Apple Events to one browser (`AEDeterminePermissionToAutomateTarget`).
enum BrowserTabsAccess: Equatable, Sendable {
    case granted
    /// Not asked yet: asking would show macOS's prompt.
    case notDetermined
    case denied
    /// The browser is not running: macOS cannot say until it is.
    case notRunning
    case unknown(Int32)
}

struct BrowserTab: Equatable, Hashable, Sendable, Identifiable {
    enum Address: Hashable, Sendable {
        /// Chromium browsers and Arc: the tab's own id, unique in the browser.
        case id(String)
        /// Safari, whose tabs have no id: the window's id and the tab's place in it; the address is checked before a close.
        case place(window: String, index: Int)
    }

    let address: Address
    let title: String
    let url: String

    var id: Address { address }

    /// The row's quiet line: the host without `www.`, or the address itself when it has none (`about:blank`).
    var host: String { Self.host(of: url) }

    /// The row's name: the title, else the host.
    var name: String { title.isEmpty ? host : title }

    static func host(of url: String) -> String {
        guard let host = URL(string: url)?.host(), !host.isEmpty else { return url }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

enum BrowserTabsError: Error, Equatable, Sendable {
    /// The browser did not answer in time (AppleScript's own timeout); a close may still happen.
    case timedOut
    /// The page stopped waiting at its deadline (`BrowserTabsDeadline`); the call itself may still finish.
    case pastDeadline
    case denied
    case notRunning
    case failed(String)
}

protocol BrowserTabSource: Sendable {
    /// What macOS would answer, without asking the person. Never shows a prompt.
    func access(bundleID: String) async -> BrowserTabsAccess
    /// Asks macOS, which shows its prompt the first time for this browser. Called only from the person's `Allow…` (B22).
    func requestAccess(bundleID: String) async -> BrowserTabsAccess
    /// The browser's open tabs, front window first; private windows are left out where the browser says which they are.
    func tabs(kind: FfiBrowserKind, bundleID: String) async throws -> [BrowserTab]
    /// Closes one tab; false when it was already gone or its place holds another address now (nothing closed).
    func close(_ tab: BrowserTab, kind: FfiBrowserKind, bundleID: String) async throws -> Bool
    /// Opens `url` again in that browser (Undo, B14), without bringing it to the front.
    func reopen(_ url: String, bundleID: String) async throws
}

/// The real source: `AEDeterminePermissionToAutomateTarget` for access, `NSAppleScript` for tabs, `NSWorkspace` for Undo. Scripts run
/// one at a time per browser, on that browser's own queue (a slow browser never delays another), never on the main thread, each inside
/// AppleScript's own timeout; the page adds its own deadline so a browser that hangs never holds the page (`BrowserTabsState`).
struct SystemBrowserTabSource: BrowserTabSource {
    /// AppleScript's timeout for each script, in seconds; the page's deadline is a little longer.
    static let scriptTimeout = 6

    /// One serial queue per browser, made the first time that browser is scripted.
    private static let queues = OSAllocatedUnfairLock<[String: DispatchQueue]>(initialState: [:])

    static func queue(for bundleID: String) -> DispatchQueue {
        queues.withLock { queues in
            if let queue = queues[bundleID] { return queue }
            let queue = DispatchQueue(label: "com.mxrsv.tiny.browser-tabs.\(bundleID)", qos: .userInitiated)
            queues[bundleID] = queue
            return queue
        }
    }

    func access(bundleID: String) async -> BrowserTabsAccess {
        await Self.determine(bundleID: bundleID, ask: false)
    }

    func requestAccess(bundleID: String) async -> BrowserTabsAccess {
        await Self.determine(bundleID: bundleID, ask: true)
    }

    func tabs(kind: FfiBrowserKind, bundleID: String) async throws -> [BrowserTab] {
        try await Self.run(BrowserTabScripts.list(kind: kind, bundleID: bundleID), on: bundleID) { result in
            if result.stringValue == BrowserTabScripts.notRunning { throw BrowserTabsError.notRunning }
            return BrowserTabScripts.tabs(from: result, kind: kind)
        }
    }

    func close(_ tab: BrowserTab, kind: FfiBrowserKind, bundleID: String) async throws -> Bool {
        try await Self.run(BrowserTabScripts.close(tab, kind: kind, bundleID: bundleID), on: bundleID) { result in
            switch result.stringValue {
            case BrowserTabScripts.closed?: return true
            case BrowserTabScripts.notRunning?: throw BrowserTabsError.notRunning
            default: return false
            }
        }
    }

    func reopen(_ url: String, bundleID: String) async throws {
        guard let address = URL(string: url), address.scheme != nil,
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            throw BrowserTabsError.failed("That address can't be opened again.")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            NSWorkspace.shared.open([address], withApplicationAt: app, configuration: configuration) { _, error in
                if let error { continuation.resume(throwing: BrowserTabsError.failed(error.localizedDescription)) } else { continuation.resume() }
            }
        }
    }

    // MARK: macOS

    private static let eventNotPermitted: OSStatus = -1743
    private static let wouldRequireConsent: OSStatus = -1744
    private static let processNotFound: OSStatus = -600
    private static let connectionInvalid: OSStatus = -609
    private static let timedOut: OSStatus = -1712

    /// `askUserIfNeeded` true blocks until the person answers macOS's prompt, so it never runs on the main thread.
    private static func determine(bundleID: String, ask: Bool) async -> BrowserTabsAccess {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
                let status = target.aeDesc.map { AEDeterminePermissionToAutomateTarget($0, typeWildCard, typeWildCard, ask) } ?? processNotFound
                continuation.resume(returning: access(status))
            }
        }
    }

    static func access(_ status: OSStatus) -> BrowserTabsAccess {
        switch status {
        case noErr: .granted
        case wouldRequireConsent: .notDetermined
        case eventNotPermitted: .denied
        case processNotFound: .notRunning
        default: .unknown(status)
        }
    }

    /// Runs `source` on the browser's queue and reads its answer there: a descriptor never leaves that queue.
    private static func run<Value: Sendable>(_ source: String, on bundleID: String,
                                             read: @escaping @Sendable (NSAppleEventDescriptor) throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            queue(for: bundleID).async {
                var info: NSDictionary?
                guard let script = NSAppleScript(source: source) else {
                    continuation.resume(throwing: BrowserTabsError.failed("The script could not be made."))
                    return
                }
                let result = script.executeAndReturnError(&info)
                if let info {
                    continuation.resume(throwing: error(info))
                    return
                }
                continuation.resume(with: Result { try read(result) })
            }
        }
    }

    static func error(_ info: NSDictionary) -> BrowserTabsError {
        let number = (info[NSAppleScript.errorNumber] as? NSNumber)?.int32Value ?? 0
        switch number {
        case eventNotPermitted, wouldRequireConsent: return .denied
        case processNotFound, connectionInvalid: return .notRunning
        case timedOut: return .timedOut
        default: return .failed((info[NSAppleScript.errorMessage] as? String) ?? "AppleScript error \(number)")
        }
    }
}
