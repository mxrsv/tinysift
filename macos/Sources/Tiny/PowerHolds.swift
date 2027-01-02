import Foundation
import IOKit.pwr_mgt

// What keeps an idle Mac from sleeping, as `pmset -g assertions` lists it: each app asks macOS for a hold and lets go of it. Read only;
// TinySift never releases another app's hold.
//
// Public API
//   PowerHold                one hold: who it is for, since when, and the words and devices that say why
//   PowerHold.parse(_:)      the holds in macOS's answer that stop sleep
//   PowerHoldReader.read()   asks macOS

struct PowerHold: Equatable, Sendable {
    /// The process it is for. Sound is held by `coreaudiod` for the app that plays it, which macOS names.
    let pid: UInt32
    /// When it was taken; nil when macOS did not say.
    let since: Date?
    /// The app's own words for it (`Video Wake Lock`).
    let name: String?
    /// What it uses, in macOS's words (`audio-out`).
    let resources: [String]

    /// The kinds that keep an idle Mac, or its display, awake, under their old names and their new ones. The others (a push being
    /// handled, background work, a person at the keyboard) end by themselves and are not an app's choice.
    static let kinds: Set<String> = ["PreventUserIdleSystemSleep", "PreventUserIdleDisplaySleep", "PreventSystemSleep", "NoIdleSleepAssertion",
                                     "NoDisplaySleepAssertion"]

    /// The names in Apple's `IOPMLib.h` and `IOPMLibPrivate.h` (IOKitUser). A private one that goes missing only leaves its field out.
    enum Key {
        static let kind = "AssertType", level = "AssertLevel", name = "AssertName"
        static let since = "AssertStartWhen", onBehalf = "AssertionOnBehalfOfPID", resources = "ResourcesUsed"
    }

    static func parse(_ holds: [Int: [[String: Any]]]) -> [PowerHold] {
        holds.sorted { $0.key < $1.key }.flatMap { owner, list in
            list.compactMap { hold in
                // Level 0 is a hold its app has let go of for now.
                guard let kind = hold[Key.kind] as? String, kinds.contains(kind), (hold[Key.level] as? NSNumber)?.intValue != 0 else { return nil }
                let behalf = (hold[Key.onBehalf] as? NSNumber)?.intValue
                guard let pid = UInt32(exactly: behalf.flatMap { $0 > 0 ? $0 : nil } ?? owner) else { return nil }
                return PowerHold(pid: pid, since: hold[Key.since] as? Date, name: hold[Key.name] as? String, resources: hold[Key.resources] as? [String] ?? [])
            }
        }
    }
}

/// The only place that asks macOS for the holds. One call to `powerd`: made off the main actor, and only while Battery's popover is open.
enum PowerHoldReader {
    /// Nil when macOS did not answer, which is not nobody holding.
    static func read() -> [PowerHold]? {
        var answer: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&answer) == kIOReturnSuccess, let holds = answer?.takeRetainedValue() as? [Int: [[String: Any]]] else { return nil }
        return PowerHold.parse(holds)
    }
}
