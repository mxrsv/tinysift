import AppKit
import SwiftUI

/// `Scan automatically` on Smart Clean, showing and holding the whole schedule;
/// it replaced the three-step card of 2026-11-21. The three steps; while a step
/// is picked, `Time`, `Only on power` (a Mac with a battery) and `Notify at`; then what the schedule did and will do, and the note that a
/// schedule only reads. It writes settings and the scan alert's level and switch, never a scan: `ScheduledScan` decides when the
/// read-only scan runs, so the card can change at any time.
struct ScanAutomaticallyCard: View {
    let lastScan: CleanLastScan?
    /// Clean is scanning: with the schedule's own attempt the newest fact, the entry reads `Scanning now`.
    let scanning: Bool
    var store = ScheduledScanStore()
    var hasBattery = NavigationSections.macHasBattery
    var power: any PowerSource = SystemPowerSource()
    /// A scene's fixed clock; nil reads the time each minute.
    var clock: Date?
    @Environment(\.appSettings) private var settings
    @Environment(\.alertMonitor) private var alerts

    var body: some View {
        let schedule = settings.scanSchedule
        SmartCleanRailCard(title: Self.title, symbol: Self.symbol) {
            VStack(alignment: .leading, spacing: 0) {
                // The full step names where the column has room, the short ones in a narrow window or beside a wide sidebar.
                ViewThatFits(in: .horizontal) {
                    steps(schedule, \.title)
                    steps(schedule, \.shortTitle)
                }
                if schedule != .off { controls.padding(.top, Theme.Space.s2) }
                TimelineView(.periodic(from: .now, by: Self.refresh)) { context in
                    status(schedule: schedule, now: clock ?? context.date)
                }
                Text(Self.note).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, Theme.Space.s3)
            }
            .padding(.bottom, Theme.Space.s1)
        }
        // R9: what macOS allows, read when the card shows and when TinySift comes back, as Settings › Alerts does, so the notice
        // goes once the person allows notifications in System Settings.
        .task { await alerts?.refreshPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await alerts?.refreshPermission() }
        }
    }

    private static let refresh: TimeInterval = 60

    private func steps(_ schedule: ScanSchedule, _ name: KeyPath<ScanSchedule, String>) -> some View {
        LookSegmented(items: ScanSchedule.allCases.map { LookSegmented<ScanSchedule>.Item(id: $0, title: $0[keyPath: name], spoken: $0.title) },
                      picked: schedule, label: Self.title, height: Theme.LookSize.control, font: .body, compact: true) {
            settings.scanSchedule = $0
        }
        .fixedSize()
    }

    // MARK: Controls (R2, R4, R5, R9)

    @ViewBuilder private var controls: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            row(Self.timeTitle) {
                LookMenuButton(items: hourItems, label: Self.timeTitle, title: settings.scanHour.map(ScanScheduleLines.clock) ?? Self.anyTime)
                    .fixedSize()
            }
            if hasBattery {
                row(Self.powerTitle) {
                    Toggle(Self.powerTitle, isOn: Binding(get: { settings.scanNeedsPower }, set: { settings.scanNeedsPower = $0 }))
                        .labelsHidden().toggleStyle(LookSwitchStyle()).fixedSize()
                }
            }
            if let alerts { notify(alerts) }
        }
    }

    @ViewBuilder private func notify(_ alerts: AlertMonitor) -> some View {
        let kind = AlertKind.scheduledScan
        let on = alerts.notifies(kind)
        if let spec = kind.level, let value = alerts.level(kind) {
            row(Self.notifyTitle) {
                HStack(spacing: Theme.Space.s2) {
                    AlertLevelField(title: Self.notifyTitle, spec: spec, value: value, width: Self.fieldWidth) { alerts.setLevel(kind, $0) }
                        .disabled(!on).opacity(on ? 1 : LookFieldDim.opacity)
                    Toggle("Notify, \(kind.title)", isOn: Binding(get: { on }, set: { new in Task { await alerts.setNotifies(kind, new) } }))
                        .labelsHidden().toggleStyle(LookSwitchStyle()).fixedSize()
                }
            }
        }
        // R9: the notice Settings › Alerts shows, here under the switch it concerns.
        if on, alerts.permission == .turnedOff {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                LookStateIcon(severity: .warning)
                VStack(alignment: .leading, spacing: Theme.Space.s1) {
                    Text(AlertsCopy.turnedOff).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
                    LookButton(title: PermissionCopy.openSettings, height: Theme.LookSize.smallControl) { alerts.openSystemSettings() }
                        .fixedSize()
                }
            }
            .padding(.top, Theme.Space.s1)
        }
    }

    private func row<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Text(title).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
            Spacer(minLength: 0)
            control()
        }
        .frame(height: Theme.LookSize.smallControl)
    }

    /// `Any time`, then the day's hours under their heading (the menu draws the line between).
    private var hourItems: [LookMenuItem] {
        let picked = settings.scanHour
        return [LookMenuItem(title: Self.anyTime, checked: picked == nil) { settings.scanHour = nil }]
            + (0...23).map { hour in
                LookMenuItem(title: ScanScheduleLines.clock(hour), checked: picked == hour, section: Self.hoursHeading) { settings.scanHour = hour }
            }
    }

    // MARK: Status (R7, R8)

    @ViewBuilder private func status(schedule: ScanSchedule, now: Date) -> some View {
        let lines = Self.lines(schedule: schedule, settings: settings, lastScan: lastScan, store: store, scanning: scanning,
                               hasBattery: hasBattery, onMains: power.isOnMains, now: now)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                ForEach(lines.indices, id: \.self) { entry(lines[$0]) }
            }
            .padding(.horizontal, Theme.Space.s3).padding(.vertical, Theme.Space.s2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            .padding(.top, Theme.Space.s3)
        }
    }

    /// The block's entries: the last scan, then the next step; either may be absent.
    static func lines(schedule: ScanSchedule, settings: AppSettings, lastScan: CleanLastScan?, store: ScheduledScanStore, scanning: Bool,
                      hasBattery: Bool, onMains: Bool, now: Date) -> [ScanScheduleLine] {
        let last = ScanScheduleLines.last(lastScan: lastScan, lastRunAt: store.lastRunAt)
        let next = ScanScheduleLines.next(schedule: schedule, hour: settings.scanHour, needsPower: settings.scanNeedsPower, hasBattery: hasBattery,
                                          lastFinished: ScheduledScan.lastFinished(lastScan: lastScan?.finishedAt, store: store),
                                          lastAttempt: store.lastAttemptAt, scanning: scanning, onMains: onMains, now: now)
        return [last, next].compactMap { $0 }
    }

    /// Two rows whatever the words, so the block keeps its height: the mark, what, then its figure or condition in `ink3`.
    private func entry(_ line: ScanScheduleLine) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            mark(line.mark).frame(width: Theme.Space.s4)
            VStack(alignment: .leading, spacing: 0) {
                Text(line.what).foregroundStyle(Theme.Look.ink2)
                Text(line.detail.isEmpty ? " " : line.detail).foregroundStyle(Theme.Look.ink3)
            }
            .font(.scaled(.body)).monospacedDigit().lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func mark(_ mark: ScanScheduleLine.Mark) -> some View {
        switch mark {
        case .running: ProgressView().controlSize(.mini)
        default:
            let (symbol, tone): (String, Color) = switch mark {
            case .done: ("checkmark.circle.fill", Theme.Look.ok)
            case .next: ("clock", Theme.Look.ink3)
            case .missed: ("clock.arrow.circlepath", Theme.Look.ink3)
            case .waitsPower: ("bolt.fill", Theme.Look.warning)
            case .failed, .running: ("exclamationmark.triangle.fill", Theme.Look.warning)
            }
            Image(systemName: symbol).font(.icon(.small)).foregroundStyle(tone).accessibilityHidden(true)
        }
    }

    static let title = SmartCleanScheduleMenu.title
    static let symbol = "calendar"
    static let note = "Scans only read. Nothing is removed until you clean."
    static let timeTitle = "Time"
    static let anyTime = "Any time"
    static let hoursHeading = "From"
    static let powerTitle = "Only on power"
    static let notifyTitle = "Notify at"
    /// The level field in the card's narrow column (R5); Settings › Alerts draws it at `AlertsLayout.fieldWidth`.
    static let fieldWidth: CGFloat = 80
}
