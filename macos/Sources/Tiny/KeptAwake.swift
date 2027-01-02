import Foundation
import TinyEngine

// "Keeping this Mac awake" in Battery's popover (spec 2026-12-13-widget-board, D375): which apps hold off sleep, why, and for how long.
// Logic only; `BoardAwakeView` draws it.
//
// Public API
//   KeptAwakeSwitch   whether the feature is on
//   KeptAwake         the rows, the longest first, and the names of those past the last row; nil with none

/// Off for release until the maintainer says so; the Develop menu turns it off and on. While off, macOS is not asked.
enum KeptAwakeSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.keptAwake) }
}

struct KeptAwake: Equatable {
    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        let icon: StatsRowIcon
        /// `Video`, `Call`, or the app's own words; nil when they say nothing to a person.
        let reason: String?
        /// `1h 12m`; nil when macOS did not say since when.
        let held: String?
        let quits: Bool

        var spoken: String { [name, reason, held.map { "for \($0)" }].compactMap { $0 }.joined(separator: ", ") }
    }

    static let title = "Keeping this Mac awake"
    /// The popover also lists five apps by energy: more than this and the list that matters less pushes the other away.
    static let shown = 3

    let rows: [Row]
    /// `Also Slack and Zoom`; nil when every app has its row.
    let more: String?
}

extension KeptAwake {
    private struct Holder {
        let id: String
        let name: String
        let icon: StatsRowIcon
        let quits: Bool
    }

    /// One row for each app or agent session with a hold. macOS's own parts are left out, since nobody can quit them and one of them
    /// always holds while the display is on; so is TinySift, which holds only while it scans or cleans and shows that on its own tiles.
    init?(_ holds: [PowerHold], groups: [AppGroup], sessions: [AgentSession], now: Date, own: String = BoardPopoverRow.ownBundle,
          ownPID: UInt32 = UInt32(ProcessInfo.processInfo.processIdentifier)) {
        var apps: [(holder: Holder, holds: [PowerHold])] = []
        for hold in holds where hold.pid != ownPID {
            guard let holder = Self.holder(of: hold.pid, groups: groups, sessions: sessions, own: own) else { continue }
            if let index = apps.firstIndex(where: { $0.holder.id == holder.id }) { apps[index].holds.append(hold) } else { apps.append((holder, [hold])) }
        }
        guard !apps.isEmpty else { return nil }
        let ranked = apps.map { (holder: $0.holder, holds: $0.holds, since: $0.holds.compactMap(\.since).min()) }
            .sorted { ($0.since ?? .distantFuture, $0.holder.name, $0.holder.id) < ($1.since ?? .distantFuture, $1.holder.name, $1.holder.id) }
        rows = ranked.prefix(Self.shown).map { app in
            Row(id: app.holder.id, name: app.holder.name, icon: app.holder.icon, reason: Self.reason(app.holds, name: app.holder.name),
                held: app.since.map { Self.held(since: $0, now: now) }, quits: app.holder.quits)
        }
        let rest = ranked.dropFirst(Self.shown).map(\.holder.name)
        more = rest.last.map { last in "Also " + (rest.count == 1 ? last : rest.dropLast().joined(separator: ", ") + " and " + last) }
    }

    /// The agent session a process belongs to, before the terminal the session runs in, as the list below does; or its app.
    private static func holder(of pid: UInt32, groups: [AppGroup], sessions: [AgentSession], own: String) -> Holder? {
        if let session = sessions.first(where: { $0.members.contains { $0.pid == pid } }) {
            return Holder(id: session.id, name: session.label, icon: .tool(session.tool), quits: false)
        }
        guard let group = groups.first(where: { $0.members.contains { $0.pid == pid } }), lists(group, own: own) else { return nil }
        return Holder(id: group.id, name: group.name, icon: group.mark, quits: group.bundlePath != nil)
    }

    /// Where macOS keeps the apps that are parts of it (Control Center, the Dock).
    private static let services = "/System/Library/CoreServices/"
    private static let together: TimeInterval = 60
    private static let caffeinate = "caffeinate"

    private static func lists(_ group: AppGroup, own: String) -> Bool {
        if let bundle = group.bundlePath { return bundle != own && !bundle.hasPrefix(services) }
        // macOS's own command whose whole purpose is this, run by a person with no app above it (tmux, a login item).
        return StatsCategory.of(group) != .macOS || group.name == caffeinate
    }

    /// A hold belongs to a process the last list does not have yet: it started since, and the next list names its app.
    static func unlisted(_ holds: [PowerHold], groups: [AppGroup]) -> Set<UInt32> {
        guard !holds.isEmpty, !groups.isEmpty else { return [] }
        return Set(holds.map(\.pid)).subtracting(groups.flatMap { $0.members.map(\.pid) })
    }

    // MARK: Words

    /// What an app's holds are for, in one word where they say it, the most telling first: a call also plays sound. Only the oldest and those
    /// taken within a minute of it speak, since the row's time is theirs: a call after an hour of music is not an hour's call.
    static func reason(_ all: [PowerHold], name: String) -> String? {
        let oldest = all.compactMap(\.since).min()
        let holds = all.filter { hold in oldest.map { oldest in hold.since.map { $0.timeIntervalSince(oldest) < together } ?? false } ?? true }
        let words = Set(holds.compactMap(\.name).flatMap { $0.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) })
        let uses = Set(holds.flatMap(\.resources).map { $0.lowercased() })
        if !words.isDisjoint(with: ["call", "webrtc", "conference", "meeting"]) { return "Call" }
        if !words.isDisjoint(with: ["video", "movie"]) { return "Video" }
        if uses.contains("camera") { return "Camera" }
        if uses.contains("audio-in") { return "Microphone" }
        if uses.contains("audio-out") || !words.isDisjoint(with: ["audio", "music"]) { return "Audio" }
        if !words.isDisjoint(with: ["download", "downloading", "downloads"]) { return "Download" }
        let plain = words.contains(caffeinate) ? caffeinate : holds.lazy.compactMap(\.name).compactMap(readable).first
        return plain?.caseInsensitiveCompare(name) == .orderedSame ? nil : plain
    }

    /// The app's own words, where they are words: not `com.apple.audio.context`, and not one bare name such as `Electron`.
    private static func readable(_ name: String) -> String? {
        let text = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.contains(" ") && text.range(of: #"\w\.\w+\.\w|[/:_{]"#, options: .regularExpression) == nil ? text : nil
    }

    /// `<1m`, `8m`, `1h 12m`, `3d 4h`.
    static func held(since: Date, now: Date) -> String {
        let minutes = Int(max(now.timeIntervalSince(since), 0) / 60)
        if minutes < 1 { return "<1m" }
        return minutes < 24 * 60 ? OverviewBattery.duration(minutes) : "\(minutes / (24 * 60))d \(minutes / 60 % 24)h"
    }
}
