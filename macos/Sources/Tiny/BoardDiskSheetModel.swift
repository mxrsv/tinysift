import Foundation
import TinyEngine

// The Startup disk sheet (spec 2026-12-13-widget-board, D31; AC11), as logic: opened by the Startup disk tile and the disk chip, it
// shows a summary of the disk, then Measure Disk's seven groups largest first and `Not measured`, in the code's words
// (`LookDiskGroups`, `LookDiskItems`, `LookDiskGap`). Read-only: opening it never starts a measurement; only its Measure button does.
// No view, so the native checks compile it; `BoardDiskSheet.swift` draws it.
//
// Public API
//   BoardDiskSheet(inputs:level:)   the sheet at one level: the header's words, the summary, the crumb and the list
//   BoardDiskSheet.Level            the disk, one group, or `Not measured` (drill-down in place, D31)
//   BoardDiskSheet.change(_:)       `Last 24 hours: 3.2 GB more used`, from the samples kept across Quit (`DiskRecord`)
//   BoardDiskSheet.fullIn(_:)       `Full in about 21 days`, only while free space is falling and under a month

struct BoardDiskSheet: Equatable {
    /// Where the sheet is: the disk's groups, or one level below it. No stacked sheets (D31): a level replaces the list in place.
    enum Level: Hashable {
        case disk
        case group(FfiDiskGroup)
        case notMeasured
    }

    /// Everything the sheet reads, as plain values the window already holds.
    struct Inputs: Equatable {
        /// The startup disk's name (`Macintosh HD`).
        var diskName: String
        /// The last finished measurement and when it finished; nil before any (and none saved, A16).
        var report: FfiDiskBreakdown?
        var measuredAt: Date?
        var measuredWithAccess = false
        var measuring = false
        /// The walk's count while measuring (`1.3M of 9.5M files`).
        var progress: FfiProgress?
        /// A measurement that failed with no earlier result (`DiskBreakdownState.Phase.failed`).
        var failure: String?
        /// The disk's live reading: the summary before any measurement (the tile's own reading).
        var capacity: FfiDiskCapacity?
        var record = DiskRecord()
        /// Smart Clean's found figure as its tile writes it (`39.92 GB`); nil before a scan or when it found nothing.
        var smartCleanFound: String?
        /// Full Disk Access is observed now: `Not measured`'s action is Measure Again rather than the permission guide.
        var accessObserved = false
        /// Why Measure is held now (`DiskBreakdownState.heldReason`): the status line says it after its own words (D152).
        var measureHeld: String?
        /// When the last clean whose report stands ended (`AppState.boardLastCleanAt`): a measurement from before it says so (D159).
        var cleanedAt: Date?
        var now = Date()
    }
    static let measuredBeforeClean = "Measured before this clean"

    /// A part of the summary bar: a group in its shade, `Not measured` hatched, then what is free.
    struct Part: Equatable, Identifiable {
        enum Fill: Equatable {
            /// `BoardDiskShades.shade(rank)`: white for the largest group, darker down the ranks.
            case shade(Int)
            case hatched
            case free
        }

        let name: String
        let size: String
        let bytes: UInt64
        let fill: Fill
        var id: String { name }
    }

    /// One row of the list: a group, `Not measured`, an item of a group, or a cause of `Not measured`.
    struct Row: Equatable, Identifiable {
        enum Picture: Equatable {
            case symbol(String)
            /// An item's own picture (an app's logo, a folder, a file, a volume).
            case item(LookDiskItem.Picture)
            case none
        }

        let id: String
        let name: String
        /// The line under the name: a group's blurb, an item's place, a cause's folders.
        let detail: String?
        /// The size; nil for a cause.
        let size: String?
        /// The swatch before the row: the bar part it lights (its `Part.name`), nil for no swatch.
        let part: String?
        let fill: Part.Fill?
        let picture: Picture
        /// A size that is not a group's own (`Not measured`, `84 smaller apps`) draws quiet.
        let quietSize: Bool
        /// The level a click opens; nil for a row that does not open.
        let opens: Level?
        /// Show in Finder on hover or keyboard focus; nil when the row is not one place.
        let reveal: String?
        /// The name and place come from the disk, whose length the app does not choose.
        let mayCut: Bool
        /// A cause in the warning state (macOS privacy closed folders Full Disk Access would open, WF12).
        var warning = false
    }

    /// What fills the list's place when there is no list.
    enum Body: Equatable {
        case rows([Row])
        /// Never measured: the intro and the one filled Measure Disk (A17).
        case intro(title: String, text: String)
        /// Measuring: the walk's words and count (`Measuring · 1.3M of 9.5M files`) and, once core knows the volume's count, the share
        /// walked for the white bar (D153); nil keeps a small spinner beside the words. An earlier result waits until the walk ends or
        /// stops, as Storage's rows wait.
        case measuring(String, share: Double?)
        /// The measurement failed with no earlier result.
        case failed(String)
    }

    /// The header's measure button: Measure Disk before any result, Stop while measuring, Measure Again after.
    enum Measure: Equatable {
        case measure, stop, again

        var title: String {
            switch self {
            case .measure: "Measure Disk"
            case .stop: "Stop"
            case .again: "Measure Again"
            }
        }
    }

    /// `Not measured`'s one action (WF12), shown under its causes.
    enum Action: Equatable {
        case grantAccess, measureAgain

        var title: String {
            switch self {
            case .grantAccess: PermissionCopy.allowFullDisk
            case .measureAgain: "Measure Again"
            }
        }
    }

    let level: Level
    let title: String
    /// `Measured 2 days ago`, `Not measured yet`, `Measuring · 1.3M of 9.5M files`; while Measure is held, its reason after them
    /// (`Measured 2 days ago · Wait for Large Files to finish.`, D152).
    let status: String
    let measure: Measure
    /// `69.5 GB free` over `of 494.4 GB`; nil while the disk has not been read.
    let free: String?
    let total: String?
    /// What stands in the free figure's place when it is nil: `Collecting…` before the first read, `Unavailable` once a read came back
    /// empty, as the Startup disk tile says (D38).
    let missing: String
    /// The bar; empty before any reading.
    let parts: [Part]
    let change: String?
    let fullIn: String?
    /// `Smart Clean found 39.92 GB`, with a way into Review.
    let smartClean: String?
    /// The crumb, hidden at the disk's level where it would only repeat the title (spec, inferred): each step and the level it opens.
    let crumbs: [(name: String, level: Level)]
    let body: Body
    /// `Not measured`'s action and closing line at its level.
    let action: Action?
    let footnote: String?

    static func == (lhs: BoardDiskSheet, rhs: BoardDiskSheet) -> Bool {
        lhs.level == rhs.level && lhs.title == rhs.title && lhs.status == rhs.status && lhs.measure == rhs.measure && lhs.free == rhs.free
            && lhs.total == rhs.total && lhs.parts == rhs.parts && lhs.change == rhs.change && lhs.fullIn == rhs.fullIn
            && lhs.smartClean == rhs.smartClean && lhs.crumbs.map(\.name) == rhs.crumbs.map(\.name)
            && lhs.crumbs.map(\.level) == rhs.crumbs.map(\.level) && lhs.body == rhs.body && lhs.action == rhs.action
            && lhs.footnote == rhs.footnote
    }

    static let notMeasured = LookDiskBar.gapName
    static let freeName = "Free"
    static let gapBlurb = "What TinySift could not read."
    static let introTitle = "See what holds your disk"

    @MainActor init(inputs: Inputs, level requested: Level = .disk, apps: LookDiskApps = .system) {
        let report = inputs.measuring ? nil : inputs.report
        // A level below the disk needs a result to show; without one (a new measurement started) the sheet is back at the disk.
        let level = report == nil ? .disk : requested
        self.level = level
        title = inputs.diskName
        measure = inputs.measuring ? .stop : (inputs.report != nil ? .again : .measure)
        status = Self.status(inputs)
        // One measurement for every number of the summary (AGENTS.md): the result's own capacity beside its groups, the live reading
        // only before any result.
        let freeBytes: UInt64?, totalBytes: UInt64?
        if let report {
            freeBytes = report.availableBytes
            totalBytes = report.containerBytes
        } else if let capacity = inputs.capacity, capacity.totalBytes > 0 {
            freeBytes = min(capacity.availableBytes, capacity.totalBytes)
            totalBytes = capacity.totalBytes
        } else {
            freeBytes = nil
            totalBytes = nil
        }
        free = freeBytes.map { "\(BoardSystem.size($0)) free" }
        missing = report == nil && inputs.capacity != nil && totalBytes == nil ? LookRegionStatus.unavailable : LookRegionStatus.collecting
        total = totalBytes.map { "of \(BoardSystem.size($0))" }
        parts = Self.parts(report: report, free: freeBytes, total: totalBytes, measuredWithAccess: inputs.measuredWithAccess)
        // The last day's change and the days to full are today's disk; beside a measurement they show only while it is under an hour
        // old (`DiskRecord.minimumSpan`), so an older figure on screen is never set against today's pace.
        let current = report == nil || inputs.measuredAt.map { inputs.now.timeIntervalSince($0) < DiskRecord.minimumSpan } == true
        change = current ? Self.change(inputs.record) : nil
        fullIn = current ? Self.fullIn(inputs.record) : nil
        smartClean = inputs.smartCleanFound.map { "Smart Clean found \($0)" }
        crumbs = level == .disk ? [] : [(inputs.diskName, .disk), (Self.name(of: level), level)]
        guard let report else {
            action = nil
            footnote = nil
            if inputs.measuring {
                let share = inputs.progress.flatMap { progress in
                    progress.total.flatMap { $0 > 0 ? min(1, Double(progress.completed) / Double($0)) : nil }
                }
                body = .measuring(Self.measuringWords(inputs.progress), share: share)
            } else if let failure = inputs.failure {
                body = .failed(DiskBreakdownState.failureDetail(failure))
            } else {
                body = .intro(title: Self.introTitle, text: LookStorageIntro.text(diskName: inputs.diskName))
            }
            return
        }
        switch level {
        case .disk:
            body = .rows(Self.groupRows(report, measuredWithAccess: inputs.measuredWithAccess))
            action = nil
            footnote = nil
        case .group(let group):
            let items = report.groups.first { $0.group == group }.map { LookDiskItems.items(of: $0, apps: apps) } ?? []
            body = .rows(items.map(Self.itemRow))
            action = nil
            footnote = nil
        case .notMeasured:
            let gap = LookDiskGap(report: report, accessObserved: inputs.accessObserved, measuredWithAccess: inputs.measuredWithAccess)
            body = .rows(gap.causes.map(Self.causeRow))
            action = gap.action.map { $0 == .grantAccess ? .grantAccess : .measureAgain }
            footnote = gap.line
        }
    }

    static func name(of level: Level) -> String {
        switch level {
        case .disk: ""
        case .group(let group): LookDiskGroups.name(group)
        case .notMeasured: notMeasured
        }
    }

    private static func status(_ inputs: Inputs) -> String {
        if inputs.measuring { return measuringWords(inputs.progress) }
        let words: String = if let at = inputs.measuredAt, inputs.report != nil {
            // D159: a measurement from before the clean the Result sheet speaks for says so in place of its age; Measure Again is the
            // button, so the person sees why the free figure and the groups differ from that sheet's `Free now`.
            inputs.cleanedAt.map { at < $0 } == true ? measuredBeforeClean : "Measured \(LookDiskRows.age(of: at, at: inputs.now))"
        } else {
            "Not measured yet"
        }
        // D152: a held Measure says why on the sheet, in the line it already has.
        return [words, inputs.measureHeld].compactMap { $0 }.joined(separator: " · ")
    }

    /// `Measuring · 1.3M of 9.5M files`, or `Measuring` before core's first count.
    static func measuringWords(_ progress: FfiProgress?) -> String {
        ["Measuring", progress.map(LookDiskRows.walked)].compactMap { $0 }.joined(separator: " · ")
    }

    /// The groups largest first, each in its shade, `Not measured` hatched, then what is free (WF10's bar in the board's grays).
    private static func parts(report: FfiDiskBreakdown?, free: UInt64?, total: UInt64?, measuredWithAccess: Bool) -> [Part] {
        guard let total, total > 0 else { return [] }
        guard let report else {
            // Before a result: what is used, then what is free, from the live reading.
            let freeBytes = free ?? 0
            let used = total - min(freeBytes, total)
            return [Part(name: "Used", size: BoardSystem.size(used), bytes: used, fill: .shade(0)),
                    Part(name: freeName, size: BoardSystem.size(freeBytes), bytes: freeBytes, fill: .free)].filter { $0.bytes > 0 }
        }
        var parts: [Part] = LookDiskRows.rows(report, measuring: false, measuredWithAccess: measuredWithAccess).compactMap { row in
            guard case .group = row.kind, let bytes = row.bytes, bytes > 0 else { return nil }
            return Part(name: row.name, size: BoardSystem.size(bytes), bytes: bytes, fill: .shade(row.rank ?? 0))
        }
        if report.notMeasuredBytes > 0 {
            parts.append(Part(name: notMeasured, size: BoardSystem.size(report.notMeasuredBytes), bytes: report.notMeasuredBytes, fill: .hatched))
        }
        if report.availableBytes > 0 {
            parts.append(Part(name: freeName, size: BoardSystem.size(report.availableBytes), bytes: report.availableBytes, fill: .free))
        }
        return parts
    }

    private static func groupRows(_ report: FfiDiskBreakdown, measuredWithAccess: Bool) -> [Row] {
        LookDiskRows.rows(report, measuring: false, measuredWithAccess: measuredWithAccess).compactMap { row in
            switch row.kind {
            case .group(let group):
                let bytes = row.bytes ?? 0
                return Row(id: row.id, name: row.name, detail: LookDiskGroups.blurb(group), size: BoardSystem.size(bytes),
                           part: bytes > 0 ? row.name : nil, fill: bytes > 0 ? .shade(row.rank ?? 0) : nil,
                           picture: .symbol(LookDiskGroups.symbol(group)), quietSize: false, opens: .group(group), reveal: nil,
                           mayCut: false)
            case .gap:
                // A disk measured whole has nothing here to show.
                guard let bytes = row.bytes, bytes > 0 else { return nil }
                return Row(id: row.id, name: notMeasured, detail: gapBlurb, size: BoardSystem.size(bytes), part: notMeasured,
                           fill: .hatched, picture: .none, quietSize: true, opens: .notMeasured, reveal: nil, mayCut: false,
                           warning: row.warning)
            }
        }
    }

    private static func itemRow(_ item: LookDiskItem) -> Row {
        let smaller = item.picture == .smaller
        // The place under the name, unless the name already is it (`~/.cargo`).
        let place = item.path.map { ($0 as NSString).abbreviatingWithTildeInPath }
        return Row(id: item.id, name: item.name, detail: place == item.name ? nil : place,
                   size: BoardSystem.size(item.bytes), part: nil, fill: nil, picture: smaller ? .none : .item(item.picture),
                   quietSize: smaller, opens: nil, reveal: item.path, mayCut: !smaller)
    }

    private static func causeRow(_ cause: LookDiskGap.Cause) -> Row {
        let more = cause.more > 0 ? ["and \(cause.more.formatted()) more"] : []
        return Row(id: cause.id, name: cause.title, detail: (cause.paths + more).joined(separator: ", "), size: nil, part: nil, fill: nil,
                   picture: .symbol(cause.symbol), quietSize: false, opens: nil, reveal: nil, mayCut: true, warning: cause.warning)
    }

    /// `Last 24 hours: 3.2 GB more used`, `Last 7 hours: 1.1 GB freed`, `Last hour: no change`; nil with under an hour of samples. The
    /// span is the record's real one, so a shorter record is never scaled up to a day (Overview's rule, SP103). Words, not `h`
    /// (owner, 2026-12-17).
    static func change(_ record: DiskRecord) -> String? {
        guard let change = record.change else { return nil }
        let hours = change.coversFullDay ? 24 : max(1, Int((change.span / 3_600).rounded()))
        let amount = BoardSystem.size(UInt64(change.delta.magnitude))
        let what = change.delta == 0 ? "no change" : change.delta < 0 ? "\(amount) more used" : "\(amount) freed"
        return "\(hours == 1 ? "Last hour" : "Last \(hours) hours"): \(what)"
    }

    /// `Full in about 21 days`: only while free space is falling and the answer is under a month (`DiskRecord.daysToFull`).
    static func fullIn(_ record: DiskRecord) -> String? {
        record.daysToFull.map { days in
            let whole = max(1, Int(days.rounded()))
            return whole == 1 ? "Full in about 1 day" : "Full in about \(whole) days"
        }
    }
}
