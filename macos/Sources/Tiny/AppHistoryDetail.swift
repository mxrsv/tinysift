import Foundation
import TinyEngine

// What the popovers say from the app history (spec 2026-12-13-widget-board, D371). Logic only.
//
// Public API
//   AppHistoryRange     1h, 24h or 7d on CPU's and Memory's popovers
//   AppHistoryMoment    CPU at the moment picked on its chart, and the apps behind it
//   AppHistoryGrowth    Memory since its lowest point in the range, and the apps that grew
//   AppHistoryCharge    Battery since it was unplugged, and the apps that used the most energy
//   AppHistoryWords     times as the popovers write them

enum AppHistoryRange: String, CaseIterable, Sendable {
    case hour = "1h", day = "24h", week = "7d"

    var title: String { rawValue }

    /// After `over the last`.
    var spoken: String {
        switch self {
        case .hour: "hour"
        case .day: "24 hours"
        case .week: "7 days"
        }
    }

    var span: TimeInterval {
        switch self {
        case .hour: 3600
        case .day: AppHistoryRecord.day
        case .week: AppHistoryRecord.week
        }
    }

    /// The step of the Mac's own record it draws; the week has only the app history's quarters.
    var look: LookRange? {
        switch self {
        case .hour: .hour
        case .day: .day
        case .week: nil
        }
    }

    /// A longer step opens once there is more than the step before it to show.
    func isOpen(machine covered: TimeInterval, week: TimeInterval) -> Bool {
        switch self {
        case .hour: true
        case .day: covered > AppHistoryRange.hour.span
        case .week: week > AppHistoryRange.day.span
        }
    }

    var opensAfter: String? {
        switch self {
        case .hour: nil
        case .day: "Available after 1 hour of running"
        case .week: "Available after a day of running"
        }
    }
}

enum AppHistoryWords {
    /// `14:10`, or `Tue 14:10` on another day.
    static func time(_ date: Date, now: Date, calendar: Calendar = .current, locale: Locale = .autoupdatingCurrent) -> String {
        var clock = Date.FormatStyle.dateTime.hour().minute()
        clock.timeZone = calendar.timeZone
        let time = date.formatted(clock.locale(locale))
        guard !calendar.isDate(date, inSameDayAs: now) else { return time }
        var day = Date.FormatStyle.dateTime.weekday(.abbreviated)
        day.timeZone = calendar.timeZone
        return "\(date.formatted(day.locale(locale))) \(time)"
    }

    /// `38 min`, `3h 20m`, `2h`.
    static func length(_ seconds: TimeInterval) -> String {
        let minutes = max(Int((seconds / 60).rounded()), 1)
        guard minutes >= 60 else { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }

    /// The two ends under a chart of the range: `24 h ago`, `7 days ago`, and `Now`.
    static func axis(span: TimeInterval, empty: Bool) -> [String] {
        guard !empty else { return [] }
        if span >= 2 * AppHistoryRecord.day { return ["\(Int((span / AppHistoryRecord.day).rounded())) days ago", "Now"] }
        let labels = LookOverviewAxis.labels(span: span)
        return labels.count >= 2 ? [labels[0], labels[labels.count - 1]] : []
    }
}

extension AppHistoryApp {
    var icon: StatsRowIcon {
        if let tool { return .agent(tool) }
        return bundle.map { .item(.app(bundlePath: $0)) } ?? .item(.symbol("gearshape"))
    }

    /// Only an app that still runs can be asked to quit, and never TinySift itself.
    func quits(running: Set<String>, own: String) -> Bool {
        toolID == nil && bundle != nil && running.contains(id) && !BoardPopoverRow.isThisApp(icon, own: own)
    }
}

extension AppHistoryRecord {
    /// The week's line of one of the Mac's own readings, from the quarters.
    func weekLine(ceiling: Double, _ value: (AppHistorySlot) -> Double?) -> (line: LookLine, span: TimeInterval) {
        var runs: [[(at: Date, value: Double)]] = [], last: Date?
        for slot in quarters {
            guard let reading = value(slot), reading.isFinite else { continue }
            if runs.isEmpty || last.map({ slot.at.timeIntervalSince($0) > Self.quarterGap }) ?? true { runs.append([]) }
            runs[runs.count - 1].append((slot.at, reading))
            last = slot.at
        }
        guard let first = runs.first?.first?.at, let last, last > first else { return (.empty, 0) }
        let span = last.timeIntervalSince(first)
        return (LookLine(runs: runs, span: span, newest: last, ceiling: ceiling), span)
    }

    /// How far back the week's line reaches.
    var weekCovered: TimeInterval {
        guard let first = quarters.first, let last = quarters.last else { return 0 }
        return last.at.timeIntervalSince(first.start)
    }

    /// Whether it runs now: after a launch or a wake the newest slot is an old one until the first minute is read.
    func isCurrent(at now: Date) -> Bool { minutes.last.map { now.timeIntervalSince($0.at) <= Self.minuteGap } ?? false }

    /// The slots of a range, oldest first: minutes up to a day, quarters beyond.
    func slots(_ range: AppHistoryRange, now: Date) -> [AppHistorySlot] {
        (range == .week ? quarters : minutes).filter { $0.at > now.addingTimeInterval(-range.span) }
    }
}

extension LookLine {
    /// The reading a press at `x` (0 to 1) means: the highest within one column of it, since a column shows its highest reading and a press
    /// is no finer than its neighbours. Nil where the chart is empty.
    func picked(at x: Double, columns: Int) -> Point? {
        guard columns > 0 else { return nil }
        func column(_ x: Double) -> Int { min(max(Int(x * Double(columns)), 0), columns - 1) }
        let pressed = column(x)
        let near = runs.joined().filter { abs(column($0.x) - pressed) <= 1 }
        return near.max { ($0.y, -abs($0.x - x)) < ($1.y, -abs($1.x - x)) } ?? nearest(to: x).flatMap { inside(x) ? $0 : nil }
    }

    /// Whether `x` lies on a run, not in a gap.
    private func inside(_ x: Double) -> Bool {
        runs.contains { run in run.first.map { $0.x <= x } ?? false && run.last.map { $0.x >= x } ?? false }
    }

    /// The point of a moment picked earlier, where the line has moved to since; nil once it slid off.
    func point(at date: Date) -> Point? {
        let points = runs.joined()
        guard let first = points.first, let last = points.last, date >= first.at, date <= last.at else { return nil }
        return points.min { abs($0.at.timeIntervalSince(date)) < abs($1.at.timeIntervalSince(date)) }
    }

    var highest: Point? { runs.joined().max { ($0.y, $0.at) < ($1.y, $1.at) } }
}

/// The range control of CPU's and Memory's popovers.
struct AppHistoryRanges: Equatable {
    let picked: AppHistoryRange
    let open: Set<AppHistoryRange>

    /// A step that is not open yet draws the longest one that is.
    init(_ picked: AppHistoryRange, machine covered: TimeInterval, week: TimeInterval) {
        let open = Set(AppHistoryRange.allCases.filter { $0.isOpen(machine: covered, week: week) })
        self.open = open
        self.picked = open.contains(picked) ? picked : AppHistoryRange.allCases.last(where: open.contains) ?? .hour
    }
}

/// CPU at the moment picked on its chart.
struct AppHistoryMoment: Equatable {
    let figure: String
    /// `at 14:10`.
    let time: String
    /// `Busy for 38 min · now 22%`.
    let caption: String?
    /// Where the pick stands on the chart, 0 to 1.
    let x: Double
    let title: String
    let rows: [BoardPopoverRow]
    /// What the rows' place says without one.
    let note: String?

    init(_ point: LookLine.Point, on line: LookLine, range: AppHistoryRange, record: AppHistoryRecord, current: Double?, running: Set<String>, now: Date,
         own: String = BoardPopoverRow.ownBundle, calendar: Calendar = .current, locale: Locale = .autoupdatingCurrent) {
        let clock = AppHistoryWords.time(point.at, now: now, calendar: calendar, locale: locale)
        figure = ResourceFormat.percent(min(max(point.value, 0), 100))
        time = "at \(clock)"
        x = point.x
        let busy = Self.busy(around: point, on: line).map { "Busy for \(AppHistoryWords.length($0))" }
        caption = [busy, current.map { "now \(ResourceFormat.percent(min(max($0, 0), 100)))" }].compactMap { $0 }.joined(separator: " · ").capitalizedFirst
        // The slot is a minute's mean and the chart's reading may be ten seconds', so the list says around.
        title = "Using the most around \(clock)"
        let slot = record.slot(holding: point.at, quarterly: range == .week)
        let most = (slot?.uses ?? []).compactMap { use in use.cpu.map { (use.app, $0) } }.sorted { ($0.1, $1.0.id) > ($1.1, $0.0.id) }
        rows = most.prefix(BoardPopoverRow.count).map { app, cpu in
            BoardPopoverRow(id: app.id, name: app.name, icon: app.icon, figure: ResourceFormat.percent(cpu, digits: 1, locale: locale),
                            quits: app.quits(running: running, own: own))
        }
        note = !rows.isEmpty ? nil : slot == nil ? "Apps were not recorded then" : "No app was using much"
    }

    /// The least that counts as busy.
    static let busyFrom = 50.0

    /// How long the Mac stayed busy around the point: at half its height or more, and never under `busyFrom`. Nil for a shorter burst.
    static func busy(around point: LookLine.Point, on line: LookLine) -> TimeInterval? {
        guard point.value >= busyFrom, let run = line.runs.first(where: { $0.contains(point) }), let middle = run.firstIndex(of: point) else { return nil }
        let floor = max(point.value / 2, busyFrom)
        let first = run[..<middle].lastIndex { $0.value < floor }.map { $0 + 1 } ?? run.startIndex
        let last = run[middle...].firstIndex { $0.value < floor }.map { $0 - 1 } ?? run.endIndex - 1
        let length = run[last].at.timeIntervalSince(run[first].at)
        return length >= 120 ? length : nil
    }
}

/// Memory since its lowest point in the range.
struct AppHistoryGrowth: Equatable {
    /// `up 4.1 GB since 09:30`.
    let caption: String
    /// `Grew the most since 09:30`.
    let title: String
    let rows: [BoardPopoverRow]

    /// Less than this is the day's own movement, for the Mac and for one app.
    static let leastWhole: UInt64 = 512 << 20
    static let leastApp: UInt64 = 100 << 20

    /// Nil while memory has not grown, no app accounts for it, or the record is not of now.
    init?(_ record: AppHistoryRecord, range: AppHistoryRange, running: Set<String>, now: Date, own: String = BoardPopoverRow.ownBundle,
          calendar: Calendar = .current, locale: Locale = .autoupdatingCurrent) {
        let slots = record.slots(range, now: now)
        guard record.isCurrent(at: now), let newest = slots.last, let used = newest.memory,
              let low = slots.filter({ $0.memory != nil }).min(by: { ($0.memory ?? 0, $1.at) < ($1.memory ?? 0, $0.at) }), let least = low.memory,
              low.at < newest.at, used >= least, used - least >= Self.leastWhole else { return nil }
        let before = Dictionary(low.uses.compactMap { use in use.memory.map { (use.app.id, $0) } }, uniquingKeysWith: max)
        let grown: [(app: AppHistoryApp, bytes: UInt64)] = newest.uses.compactMap { use in
            guard let memory = use.memory else { return nil }
            // An app the low slot does not list held at most its floor, so this is the least it grew.
            let held = before[use.app.id] ?? low.memoryFloor
            return memory > held && memory - held >= Self.leastApp ? (use.app, memory - held) : nil
        }.sorted { ($0.bytes, $1.app.id) > ($1.bytes, $0.app.id) }
        guard !grown.isEmpty else { return nil }
        let clock = AppHistoryWords.time(low.at, now: now, calendar: calendar, locale: locale)
        caption = "up \(ResourceFormat.bytes(Double(used - least))) since \(clock)"
        title = "Grew the most since \(clock)"
        rows = grown.prefix(BoardPopoverRow.count).map { app, bytes in
            BoardPopoverRow(id: app.id, name: app.name, icon: app.icon, figure: "+" + ResourceFormat.bytes(Double(bytes)), quits: app.quits(running: running, own: own))
        }
    }
}

/// Battery since it was unplugged.
struct AppHistoryCharge: Equatable {
    /// `unplugged for 3h 20m`; nil where the unplugging itself was not seen.
    let unplugged: String?
    let line: LookLine
    let axis: [String]
    /// `Used the most since 11:02`.
    let title: String
    /// What the figures are a share of: CPU energy, which is not the whole battery's.
    static let unit = "Share of apps’ CPU energy"
    let rows: [BoardDetailRow]

    /// The least stretch worth ranking.
    static let least: TimeInterval = 5 * 60

    /// Nil while plugged in, just unplugged, or with nothing recorded: the popover then ranks since it opened, as before.
    init?(_ record: AppHistoryRecord, percent: Int?, running: Set<String>, now: Date, own: String = BoardPopoverRow.ownBundle,
          calendar: Calendar = .current, locale: Locale = .autoupdatingCurrent) {
        let minutes = record.minutes
        guard let newest = minutes.last, newest.onBattery == true, record.isCurrent(at: now) else { return nil }
        // Back to the last slot on the charger; a slot that does not say is no sign of one.
        let plugged = minutes.lastIndex { $0.onBattery == false }
        var start = plugged.map { $0 + 1 } ?? 0
        // Charged where nothing was recorded (asleep, TinySift quit): a fuller battery after a silence starts another stretch.
        var charged = false
        for index in minutes.indices.dropFirst(start + 1) where minutes[index].start.timeIntervalSince(minutes[index - 1].at) > AppHistoryRecord.minuteGap {
            guard let after = minutes[index].battery, let before = minutes[..<index].last(where: { $0.battery != nil })?.battery, after > before else { continue }
            (start, charged) = (index, true)
        }
        let slots = Array(minutes[start...])
        guard let first = slots.first, newest.at.timeIntervalSince(first.start) >= Self.least else { return nil }
        // Unplugged while TinySift was not running or the Mac slept: when is not known, only since when it was recorded.
        let seen = !charged && (plugged.map { first.start.timeIntervalSince(minutes[$0].at) <= AppHistoryRecord.minuteGap } ?? false)
        let clock = AppHistoryWords.time(first.start, now: now, calendar: calendar, locale: locale)
        unplugged = seen ? "unplugged for \(AppHistoryWords.length(now.timeIntervalSince(first.start)))" : nil
        title = "Used the most since \(clock)"
        axis = [seen ? "Unplugged \(clock)" : clock, "Now"]
        var runs: [[(at: Date, value: Double)]] = [], last: Date?
        for slot in slots {
            guard let charge = slot.battery else { continue }
            if runs.isEmpty || last.map({ slot.at.timeIntervalSince($0) > AppHistoryRecord.minuteGap }) ?? true { runs.append([]) }
            runs[runs.count - 1].append((slot.at, charge))
            last = slot.at
        }
        if let percent, !runs.isEmpty, let last, now > last { runs[runs.count - 1].append((now, Double(percent))) }
        line = LookLine(runs: runs, span: now.timeIntervalSince(first.start), newest: now, ceiling: 100)
        var spent: [String: (app: AppHistoryApp, energy: UInt64)] = [:]
        for use in slots.flatMap(\.uses) {
            guard let energy = use.energy else { continue }
            spent[use.app.id] = (use.app, AppHistorySlot.sum(spent[use.app.id]?.energy ?? 0, energy))
        }
        let whole = slots.reduce(UInt64(0)) { AppHistorySlot.sum($0, $1.energy) }
        let ranked = spent.values.sorted { ($0.energy, $1.app.id) > ($1.energy, $0.app.id) }
        guard whole > 0, let most = ranked.first?.energy, most > 0 else { return nil }
        rows = ranked.prefix(BoardPopoverRow.count).compactMap { app, energy in
            let share = Double(energy) / Double(whole)
            guard share >= 0.005 else { return nil }
            return BoardDetailRow(id: app.id, name: app.name, icon: app.icon, share: Double(energy) / Double(most),
                                  figure: ResourceFormat.percent(min(share, 1) * 100), quits: app.quits(running: running, own: own))
        }
    }
}

extension String {
    /// The first letter large, for a caption that starts with a word of its own.
    fileprivate var capitalizedFirst: String? { isEmpty ? nil : prefix(1).uppercased() + dropFirst() }
}
