import Foundation

// The toast an alert drops from the menu bar item (spec 2026-12-16-menubar-toasts): its words, where its click goes, and the queue of
// its one slot. Pure, so the checks read it; `MenuBarController` shows it and `MenuBarToastView` draws it.
//
// Public API
//   MenuBarToast                 one toast: its icon, tone, title and one line with its figure
//   MenuBarToastCopy.toast(...)  the toast of an alert that starts, from the readings its notification reads
//   AlertTarget                  where an alert's toast and notification open (T2, T16)
//   MenuBarToastQueue            the slot's waiting toasts, one per subject

/// One toast (T1, T4, T5): the reading's own icon in the alert's tone, the alert's name, and one line whose figure takes the tone.
struct MenuBarToast: Equatable, Sendable, Identifiable {
    enum Icon: Equatable, Sendable {
        /// An SF Symbol: the reading's own (`internaldrive`, `cpu`, `memorychip`, `thermometer.medium`).
        case symbol(String)
        /// Smart Clean's broom (`BroomGlyph`), for a scheduled scan.
        case broom
        /// The agent's own logo, tinted with the tone (AGENTS.md: never a mark drawn for it).
        case tool(AgentTool)
    }

    /// The alert's subject (`AlertNotice.id`): a later toast for the same subject replaces one still waiting.
    let id: String
    let kind: AlertKind
    let icon: Icon
    /// The icon's and the figure's tone; `nil` for a scan that found space, which is no warning: its icon is quiet and its figure is
    /// the cleanable green.
    let severity: Severity?
    let title: String
    /// The line: `before`, the figure in the tone, `after`.
    let before: String
    let figure: String
    let after: String
    /// What VoiceOver reads for the line: `~` as "about", `+` as "at least", no `·`.
    let spokenLine: String

    var line: String { before + figure + after }
    var spoken: String { "\(title). \(spokenLine)" }
}

/// The toast's words for each alert (inferred lines of the spec): the notification's sentence less what the title already says, in the
/// window's own units, with the figure the tone marks.
enum MenuBarToastCopy {
    static func toast(_ notice: (id: String, kind: AlertKind), readings: AlertReadings, limit: AlertReadings.Limit?, at now: Date,
                      tuning: AlertTuning = .standard) -> MenuBarToast {
        let kind = notice.kind
        func make(_ icon: MenuBarToast.Icon, _ severity: Severity?, _ before: String, _ figure: String, _ after: String,
                  spoken: String? = nil) -> MenuBarToast {
            MenuBarToast(id: notice.id, kind: kind, icon: icon, severity: severity, title: tuning.title(kind, readings: readings), before: before, figure: figure, after: after,
                         spokenLine: spoken ?? before + figure + after)
        }
        switch kind {
        case .diskFull:
            // T15: orange, as the board's chip and the popover's Disk card, whatever `Severity.disk` says.
            guard let used = readings.diskUsed, let total = readings.diskTotal, total > 0 else {
                return make(.symbol("internaldrive"), .warning, "", "", "Your startup disk is almost full")
            }
            let free = total > used ? total - used : 0
            // The Disk tile's two strings on one line (menubar-board M30): `16.6 GB free of 494.4 GB`.
            return make(.symbol("internaldrive"), .warning, "", ResourceFormat.diskSize(free), " free of \(ResourceFormat.diskSize(total))")
        case .cpuMaxed:
            let percent = readings.cpu ?? 0
            return make(.symbol("cpu"), max(Severity.cpu(percent), .warning), "", "\(whole(percent))%", " of all cores")
        case .memoryCritical:
            let severity: Severity = readings.memoryPressure == .warning ? .warning : .critical
            guard let used = readings.memoryUsed, let total = readings.memoryTotal else {
                return make(.symbol("memorychip"), severity, "Memory pressure ", severity == .warning ? "high" : "critical", "")
            }
            return make(.symbol("memorychip"), severity, "", LookOverviewModel.gigabytes(Double(used)),
                        " of \(LookOverviewModel.gigabytes(Double(total), digits: 0)) \(ResourceFormat.gb) used")
        case .hot:
            // T9: the app's own thermal severity, Serious orange and Critical red.
            return make(.symbol("thermometer.medium"), max(ActiveWarnings.severity(of: readings.thermal), .warning), "Thermal state ",
                        readings.thermal.word, "")
        case .limitLow:
            guard let limit else { return make(.symbol("gauge.with.dots.needle.0percent"), .warning, "", "", kind.title) }
            let left = whole(100 - limit.usedPercent)
            // T10 and the sixth review's S1: a limit at 0% is spent and red; any other low limit is orange.
            return make(.tool(limit.tool), left == 0 ? .critical : .warning, "\(window(limit)): ", "\(left)%",
                        " left, resets \(OverviewLimit.clock(limit.resetsAt, now: now))")
        case .limitRunOut:
            guard let limit, case .runsOut(let runOut) = limit.forecast else {
                return make(.symbol("gauge.with.dots.needle.0percent"), .warning, "", "", kind.title)
            }
            let runsOut = OverviewLimit.clock(runOut.runsOutAt, now: now)
            let resets = ", resets \(OverviewLimit.clock(runOut.resetsAt, now: now))"
            // T10: orange, as the popover's Agents mark and Overview's count.
            return make(.tool(limit.tool), .warning, "\(window(limit)) runs out ", "~\(runsOut)", resets,
                        spoken: "\(window(limit)) runs out at about \(runsOut)\(resets)")
        case .scheduledScan, .lowSpace:
            return make(.broom, nil, "", "", kind.title)
        }
    }

    /// A scheduled scan's toast: what starts ticked, in the words of Smart Clean's tile (`3 GB+` when the scan is a lower bound).
    static func scanToast(id: String, bytes: UInt64, isLowerBound: Bool) -> MenuBarToast {
        let uncertainty = CleanSizeUncertainty(unreadable: isLowerBound)
        let after = " ready to clean · nothing was removed"
        return MenuBarToast(id: id, kind: .scheduledScan, icon: .broom, severity: nil, title: AlertKind.scheduledScan.title,
                            before: "", figure: CleanCopy.amount(bytes, uncertainty: uncertainty), after: after,
                            spokenLine: "\(CleanCopy.spokenAmount(bytes, uncertainty: uncertainty)) ready to clean, nothing was removed")
    }

    /// `Claude Code 5-hour`, `Codex weekly`: the window's name in lower case mid-sentence.
    private static func window(_ limit: AlertReadings.Limit) -> String {
        "\(limit.tool.displayName) \(AgentLimitWindow.label(minutes: limit.minutes).lowercased())"
    }

    private static func whole(_ value: Double) -> Int { Int(max(0, value).rounded()) }
}

/// Where an alert's toast and its notification open (T2, T16).
enum AlertTarget: Equatable, Sendable {
    /// The board's Startup disk sheet.
    case diskSheet
    /// The board's Smart Clean Review sheet.
    case reviewSheet
    /// The board's CPU or Memory popover under its tile.
    case boardPopover(BoardPopoverKind)
    /// The menu bar popover, whose Agents row shows the limits (T16).
    case menuBarPopover

    /// What VoiceOver says the toast opens.
    var place: String {
        switch self {
        case .diskSheet: "Disk"
        case .reviewSheet: "Smart Clean’s review"
        case .boardPopover(.cpu): "CPU"
        case .boardPopover(.memory): "Memory"
        case .menuBarPopover: "the menu bar popover"
        }
    }
}

extension LowSpacePlace {
    /// Where its click opens, as `AlertTarget.place` says the others.
    var words: String {
        switch self {
        case .review: AlertTarget.reviewSheet.place
        case .result: "what the last Clean removed"
        case .largeFiles: "Large Files"
        }
    }
}

extension AlertKind {
    /// T2 and T16: the disk to its sheet, CPU and a hot Mac to CPU, memory to Memory, a limit to the menu bar popover, a scan to Smart
    /// Clean's review.
    var target: AlertTarget {
        switch self {
        case .diskFull: .diskSheet
        case .scheduledScan, .lowSpace: .reviewSheet
        case .cpuMaxed, .hot: .boardPopover(.cpu)
        case .memoryCritical: .boardPopover(.memory)
        case .limitLow, .limitRunOut: .menuBarPopover
        }
    }
}

extension ThermalLevel {
    /// macOS's state in words: `Fair` is ordinary warmth (SP25).
    var word: String {
        switch self {
        case .nominal: "Normal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        }
    }
}

/// The one slot's waiting toasts (T5): shown in turn; a newer toast for the same subject replaces one still waiting, so two tools'
/// limits both show.
struct MenuBarToastQueue: Equatable {
    private(set) var waiting: [MenuBarToast] = []

    mutating func add(_ toast: MenuBarToast) {
        if let index = waiting.firstIndex(where: { $0.id == toast.id }) { waiting[index] = toast } else { waiting.append(toast) }
    }

    mutating func next() -> MenuBarToast? { waiting.isEmpty ? nil : waiting.removeFirst() }

    /// A toast AppKit could not show yet goes back to the front, unless a newer one for its subject came meanwhile.
    mutating func putBack(_ toast: MenuBarToast) {
        guard !waiting.contains(where: { $0.id == toast.id }) else { return }
        waiting.insert(toast, at: 0)
    }

    mutating func clear() { waiting = [] }
}
