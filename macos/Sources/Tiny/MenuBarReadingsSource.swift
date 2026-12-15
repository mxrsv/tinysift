import Foundation
import Observation
import TinyEngine

/// What the status item draws in `Numbers` (BR2 to BR8, task 14): the style and the
/// values of the readings it shows. The item and Settings' preview track `values`; nothing here draws.
///
/// Pace (BR3, BR6). Free disk, Battery, the limit and Thermal come from what the app already keeps current: the recorder's 10 s tick
/// (disk every sixth, battery every tick), the limit read behind the alerts, and `ThermalState`'s notification. Only CPU, RAM and
/// Network need a faster whole-machine reading, so only while one of them is shown in `Numbers` this source reads
/// `MachineRecorder.readUsageNow` every `Update readings every` (1, 2 or 5 s): core's `machine_usage`, which walks no process, and the
/// window and the popover being closed changes nothing. With `Logo`, or with none of the three shown, no timer runs.
@MainActor @Observable
final class MenuBarReadingsSource {
    private let settings: AppSettings
    private let recorder: MachineRecorder
    private let state: AppState
    @ObservationIgnored private let now: () -> Date
    /// Whether this Mac has a battery; a check says so, the app asks the system once.
    @ObservationIgnored private let hasBattery: Bool
    /// The newest reading of the source's own, while it samples; `nil` otherwise, when the recorder's newest is the figure.
    private var ownUsage: FfiSystemUsage?
    /// The Readings order of a drag in progress in Settings, or `nil` (BR8): the item draws it as the Preview does, and it is gone on drop or
    /// cancel. It changes what is drawn only, never what is sampled.
    var heldOrder: [MenuBarReading]?
    /// Reads made since `start()`, for checks.
    private(set) var reads = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var pace: Int?
    @ObservationIgnored private var discardNext = false
    @ObservationIgnored private var started = false

    init(settings: AppSettings, recorder: MachineRecorder, state: AppState, hasBattery: Bool = NavigationSections.macHasBattery,
         now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.recorder = recorder
        self.state = state
        self.hasBattery = hasBattery
        self.now = now
    }

    isolated deinit {
        task?.cancel()
        recorder.feedFromMenuBar(false)
    }

    var style: MenuBarStyle { settings.menuBarStyle }

    var model: MenuBarReadingsModel { settings.menuBarModel(hasBattery: hasBattery) }

    /// The readings the item draws now: the settings' order, or the order a drag in Settings holds (BR8).
    var shownInItem: [MenuBarReading] {
        var shown = model
        if let heldOrder { shown.order = heldOrder }
        return shown.shownInItem
    }

    /// The values to draw, in the rows' order and at most two; empty with `Logo`. An agent limit with no limit known is left out (BR4).
    var values: [MenuBarReadingValue] { values(of: shownInItem) }

    /// The values of `readings` from the newest figures, for what the item draws and for Settings' rows and Preview (BR10), which show
    /// any reading, on or off, and the order of a drag in progress. A reading with nothing to show is left out.
    func values(of readings: [MenuBarReading]) -> [MenuBarReadingValue] {
        guard !readings.isEmpty else { return [] }
        let usage = ownUsage ?? recorder.latest
        let inputs = MenuBarReadingInputs(usage: usage, disk: recorder.disk, battery: BatteryPage.headline(recorder.battery),
                                          thermal: state.statsFacts.thermal.level, limits: state.menuBarLimits(now: now()),
                                          networkUnit: settings.networkUnit)
        return readings.compactMap { MenuBarReadingValue.make($0, inputs) }
    }

    /// The startup disk is almost full: the item's warning dot (MB1, M19, M26).
    var diskAlmostFull: Bool { recorder.diskAlmostFull }

    /// Whether the fast reading is wanted now: `Numbers` with CPU, RAM or Network shown.
    var wantsLiveUsage: Bool { model.shownInItem.contains { $0.needsLiveUsage } }

    /// A timer runs.
    var isSampling: Bool { task != nil }

    /// Follows the settings from now on: the style, the readings, their order and the pace start and stop the timer.
    func start() {
        guard !started else { return }
        started = true
        sync()
        observe()
    }

    func stop() {
        started = false
        halt()
    }

    private func observe() {
        guard started else { return }
        withObservationTracking {
            _ = settings.menuBarStyle
            _ = settings.menuBarReadingsOn
            _ = settings.menuBarReadingOrder
            _ = settings.refreshInterval
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.sync()
                self?.observe()
            }
        }
    }

    /// Starts, restarts at a new pace, or stops the timer to match the settings.
    func sync() {
        guard started, wantsLiveUsage else { halt(); return }
        let wanted = settings.refreshInterval
        guard pace != wanted || task == nil else { return }
        halt(keepingFeed: true)
        pace = wanted
        recorder.feedFromMenuBar(true)
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.readOnce()
                let seconds = Double(self.settings.refreshInterval)
                // `Task.sleep` throws only on cancellation, which ends the loop.
                guard (try? await Task.sleep(for: .seconds(seconds), tolerance: .seconds(seconds / 10))) != nil else { return }
            }
        }
    }

    /// `keepingFeed`: a restart at a new pace, which keeps the reads the recorder's next tick will average.
    private func halt(keepingFeed: Bool = false) {
        if !keepingFeed { recorder.feedFromMenuBar(false) }
        task?.cancel()
        task = nil
        pace = nil
        ownUsage = nil
        discardNext = false
    }

    /// One reading. Nothing is read while the Mac sleeps, and the first one after waking is thrown away: it averages the whole sleep.
    func readOnce() async {
        guard !state.asleep else { discardNext = true; return }
        let usage = await recorder.readUsageNow()
        // A read that finished after the timer stopped (a style change mid-read) is dropped; a check may call this without `start()`.
        guard task != nil || !started, !state.asleep, !Task.isCancelled else { return }
        reads += 1
        if discardNext { discardNext = false; return }
        ownUsage = usage
        recorder.keepMenuRead()
    }
}

extension AppState {
    /// The limit windows the menu bar's Agent limit reads: the background history's newest reading of each window still in force, of
    /// the tools that are on (AT1). That read is the one behind the alerts, and it runs while this reading is on.
    func menuBarLimits(now: Date) -> [AttentionLimit] {
        let tools = settings.agentToolsOn
        var byWindow: [String: AttentionLimit] = [:]
        for entry in statsFacts.limits.history.newest where tools.contains(entry.id.tool) && entry.resetsAt > now {
            let limit = AttentionLimit(tool: entry.id.tool, window: AgentLimitWindow.label(minutes: entry.id.minutes),
                                       percentLeft: max(0, 100 - entry.point.used))
            byWindow["\(limit.tool.rawValue)|\(limit.window)"] = limit
        }
        return byWindow.values.sorted { ($0.tool.rawValue, $0.window) < ($1.tool.rawValue, $1.window) }
    }

    /// The readings the item shows now (BR1): the ones on, on this Mac, in order, two at most; none with `Logo`.
    var menuBarShownReadings: [MenuBarReading] { settings.menuBarModel(hasBattery: menuBarHasBattery).shownInItem }

    /// Thermal is a menu bar reading: `ThermalState` observes while it is (BR11), as it does for Overview and the heat alert.
    var menuBarWatchesHeat: Bool { menuBarShownReadings.contains(.thermal) }

    /// Agent limit is a menu bar reading: the limit read runs whatever is on screen, as it does for a limit alert (UG-A4, AL6).
    var menuBarReadsLimits: Bool { menuBarShownReadings.contains(.agentLimit) }
}
