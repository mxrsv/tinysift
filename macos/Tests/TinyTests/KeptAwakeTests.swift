import Foundation
import TinyEngine

/// Which apps keep the Mac awake, in Battery's popover (spec 2026-12-13-widget-board, D375). No check asks macOS.
@MainActor enum KeptAwakeTests {
    static func run() throws {
        try onlyWhatStopsSleepCounts()
        try soundBelongsToTheAppThatPlaysIt()
        try anAppIsOneRow()
        try aSessionComesBeforeItsTerminal()
        try macOSAndTinySiftAreLeftOut()
        try theRestAreNamed()
        try reasonsAreWords()
        try timesAreShort()
        try aNewProcessIsAskedFor()
        try aReleaseIsOff()
        print("PASS: 10 kept awake checks (what counts, sound's owner, one row an app, sessions, who is left out, the rest, reasons, times, a new process, the switch)")
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    private static func raw(_ kind: String, _ name: String = "x", level: Int = 255, more: [String: Any] = [:]) -> [String: Any] {
        ["AssertType": kind, "AssertName": name, "AssertLevel": level, "AssertStartWhen": ago(5)].merging(more) { $1 }
    }

    private static func process(_ pid: UInt32, _ name: String, path: String? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 1, startTime: 7, cpuPercent: 1, cpuMeasured: true, memoryBytes: 1,
                       executablePath: path, cpuTimeNs: nil, responsiblePid: nil, responsibleStartTime: nil, role: nil, refusal: nil)
    }

    private static func app(_ name: String, _ pids: UInt32..., folder: String = "/Applications") -> AppGroup {
        AppGroup(id: name, name: name, bundlePath: "\(folder)/\(name).app", members: pids.map { process($0, name) })
    }

    private static func hold(_ pid: UInt32, _ name: String? = nil, minutes: Double? = 5, _ resources: String...) -> PowerHold {
        PowerHold(pid: pid, since: minutes.map(ago), name: name, resources: resources)
    }

    private static func awake(_ holds: [PowerHold], _ groups: [AppGroup], sessions: [AgentSession] = []) -> KeptAwake? {
        KeptAwake(holds, groups: groups, sessions: sessions, now: now, own: "/Applications/TinySift.app", ownPID: 99)
    }

    private static func onlyWhatStopsSleepCounts() throws {
        let holds = PowerHold.parse([10: [raw("PreventUserIdleSystemSleep", "a"), raw("NoDisplaySleepAssertion", "b"), raw("UserIsActive"), raw("BackgroundTask"),
                                          raw("PreventUserIdleSystemSleep", "let go", level: 0), [:]],
                                     9: [raw("NoIdleSleepAssertion", "c")]])
        try check(holds.map(\.name) == ["c", "a", "b"] && holds.map(\.pid) == [9, 10, 10] && holds.allSatisfy { $0.since == ago(5) }, "\(holds)")
        try check(PowerHold.parse([-1: [raw("PreventSystemSleep")]]).isEmpty, "no process, no hold")
    }

    private static func soundBelongsToTheAppThatPlaysIt() throws {
        let sound = raw("PreventUserIdleSystemSleep", "com.apple.audio.BuiltInSpeakerDevice.context.preventuseridlesleep",
                        more: ["AssertionOnBehalfOfPID": 20, "ResourcesUsed": ["audio-out", "BuiltInSpeakerDevice"]])
        let holds = PowerHold.parse([5: [sound, raw("PreventUserIdleSystemSleep", more: ["AssertionOnBehalfOfPID": 0])]])
        try check(holds.map(\.pid) == [20, 5], "\(holds)")
        try check(awake(holds, [app("Music", 20)])?.rows.map(\.spoken) == ["Music, Audio, for 5m"], "the speaker's service is not the app")
    }

    private static func anAppIsOneRow() throws {
        let holds = [hold(2, "Playing audio", minutes: 72), hold(1, "Video Wake Lock", minutes: 71.5), hold(3, "Voice call", minutes: 8), hold(4, minutes: nil)]
        let rows = awake(holds, [app("Chrome", 1, 2), app("Telegram", 3), app("Old", 4)])?.rows
        try check(rows?.map(\.spoken) == ["Chrome, Video, for 1h 12m", "Telegram, Call, for 8m", "Old"], "longest first, an unread time last: \(String(describing: rows))")
        try check(rows?.allSatisfy(\.quits) == true && rows?.first?.id == "Chrome", "each can quit by its group")
        try check(awake([hold(1, "Playing audio", minutes: 72), hold(1, "Voice call", minutes: 3)], [app("Chrome", 1)])?.rows.first?.spoken == "Chrome, Audio, for 1h 12m",
                  "a young call takes no old time")
        try check(awake([], [app("Chrome", 1)]) == nil && awake([hold(7)], [app("Chrome", 1)]) == nil, "nobody, no group")
    }

    private static func aSessionComesBeforeItsTerminal() throws {
        let members = [process(30, "claude"), process(31, "caffeinate", path: "/usr/bin/caffeinate")]
        let session = AgentSession(id: "claude:30", tool: .claudeCode, root: members[0].identity, folder: "winch", directory: "/winch", label: "winch",
                                   usage: AppGroup(id: "claude:30", name: "winch", bundlePath: nil, members: members))
        let terminal = app("Terminal", 29, 30, 31), holds = [hold(31, "caffeinate command-line tool")]
        let row = awake(holds, [terminal], sessions: [session])?.rows.first
        try check(row?.spoken == "winch, caffeinate, for 5m" && row?.icon == .tool(.claudeCode) && row?.quits == false, "\(String(describing: row))")
        try check(awake(holds, [terminal])?.rows.first?.name == "Terminal", "with agents off it is the terminal's")
    }

    private static func macOSAndTinySiftAreLeftOut() throws {
        func bare(_ pid: UInt32, _ path: String) -> AppGroup {
            let name = (path as NSString).lastPathComponent
            return AppGroup(id: name, name: name, bundlePath: nil, members: [process(pid, name, path: path)])
        }
        let groups = [bare(1, "/System/Library/CoreServices/powerd.bundle/powerd"), app("TinySift", 99, 98), bare(3, "/usr/bin/caffeinate"),
                      bare(4, "/opt/homebrew/bin/ffmpeg"), app("ControlCenter", 5, folder: "/System/Library/CoreServices")]
        try check(awake([hold(1, "Powerd - Prevent sleep while display is on"), hold(99, "Scanning or cleaning"), hold(98), hold(5)], groups) == nil, "neither is an app to quit")
        let rows = awake([hold(3, "caffeinate command-line tool"), hold(4)], groups)?.rows
        try check(rows?.map(\.name) == ["caffeinate", "ffmpeg"] && rows?.contains(where: \.quits) == false, "\(String(describing: rows))")
        try check(rows?[0].reason == nil, "its name is its reason")
    }

    private static func theRestAreNamed() throws {
        let names = ["A", "B", "C", "D", "E", "F"]
        func more(_ count: Int) -> String? {
            let used = names.prefix(count).enumerated()
            return awake(used.map { hold(UInt32($0.offset + 1), minutes: Double(50 - $0.offset)) }, used.map { app($0.element, UInt32($0.offset + 1)) })?.more
        }
        try check([3, 4, 5, 6].map(more) == [nil, "Also D", "Also D and E", "Also D, E and F"], "\([3, 4, 5, 6].map(more))")
    }

    private static func reasonsAreWords() throws {
        func reason(_ name: String?, _ resources: String..., app: String = "App") -> String? {
            KeptAwake.reason([PowerHold(pid: 1, since: nil, name: name, resources: resources)], name: app)
        }
        try check(reason("WebRTC has active PeerConnections") == "Call" && reason("Ongoing A/V conference", "audio-out") == "Call", "a call before its sound")
        try check(reason("video-playing") == "Video" && reason("audio-playing") == "Audio" && reason("x", "audio-in", "audio-out") == "Microphone", "one word")
        try check(reason("Recalled callback") == "Recalled callback", "a word inside another is not it")
        try check(reason("Electron") == nil && reason("com.acme.sync engine") == nil && reason(nil) == nil && reason("/tmp/a b") == nil, "no identifiers")
        try check(reason("Copying  files\nto disk") == "Copying files to disk" && reason("My App", app: "My app") == nil, "the app's own words, unless they are its name")
    }

    private static func timesAreShort() throws {
        let words = [-3.0, 0.5, 8, 72, 1505, 69_240].map { KeptAwake.held(since: ago($0), now: now) }
        try check(words == ["<1m", "<1m", "8m", "1h 12m", "1d 1h", "48d 2h"], "\(words)")
    }

    private static func aNewProcessIsAskedFor() throws {
        let groups = [app("Chrome", 1, 2)]
        try check(KeptAwake.unlisted([hold(1), hold(7)], groups: groups) == [7] && KeptAwake.unlisted([hold(2)], groups: groups).isEmpty, "only a process the list lacks")
        try check(KeptAwake.unlisted([hold(7)], groups: []).isEmpty, "before the first list there is nothing to lack")
    }

    private static func aReleaseIsOff() throws {
        try check(!KeptAwakeSwitch.isOn && DevFlag.keptAwake.rawValue == "TinyDevKeptAwake", "off until the maintainer turns it on")
    }
}
