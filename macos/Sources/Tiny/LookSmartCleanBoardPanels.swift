import AppKit
import SwiftUI
import TinyEngine

// Smart Clean board's `Not cleaned` panel and Scan automatically menu (R10, R12, R13, D8,
// D9, D12, D16); drawn by `LookSmartCleanBoard`.

// MARK: Done's lines (R10, D16)

/// One line Done leaves for the `Not cleaned` panel (D16; the band is gone): a card's in-use part with Show, a cause with its action,
/// why core stopped, or a prune's result.
struct LookSmartCleanLeftLine: Identifiable {
    let id: String
    let text: String
    let warning: Bool
    let action: String?
    let run: () -> Void
}

// MARK: Not cleaned panel (R12)

/// `Not cleaned` in the right column (D9, D16): after a run, what it left (`left`); then the apps whose groups the scan skipped with
/// one Scan Again (HC35 to HC37), then what TinySift cannot remove, each with its size, its whole sentence and its one action (MN1).
struct LookSmartCleanNotCleanedPanel: View {
    var left: [LookSmartCleanLeftLine] = []
    let skipped: [(app: String, names: [String])]
    let manual: [SmartCleanManualLine]
    var scanBlockedReason: String?
    let actions: SmartCleanActions
    let close: () -> Void
    @State private var copied: Set<String> = []

    var body: some View {
        CleanReviewLookFrame(title: LookSmartCleanBoard<EmptyView>.notCleanedTitle, onClose: close) {
            if left.contains(where: \.warning) {
                LookStateIcon(severity: .warning)
            } else {
                Image(systemName: "info.circle").font(.icon(.medium)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
            }
        } trailing: {
            EmptyView()
        } content: {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Theme.Space.s2) {
                    if !left.isEmpty {
                        section("Left by this clean") { EmptyView() }
                        ForEach(left) { line in
                            LookSmartCleanNoteLine(text: line.text, warning: line.warning, action: line.action, run: line.run)
                        }
                    }
                    if !skipped.isEmpty {
                        section("Skipped: these apps were open") {
                            LookButton(title: LookSmartCleanPage<EmptyView>.scanAgain, height: Theme.LookSize.smallControl, action: actions.scan)
                                .fixedSize().disabled(scanBlockedReason != nil).help(scanBlockedReason ?? "")
                        }
                        ForEach(skipped, id: \.app) { app in appRow(app.app, names: app.names) }
                    }
                    if !manual.isEmpty {
                        section(SmartCleanManual.title) {
                            Text(CleanCopy.bytes(manual.reduce(UInt64(0)) { $0 + $1.bytes })).font(.scaled(.label)).numerals()
                                .foregroundStyle(Theme.Look.ink3)
                        }
                        ForEach(manual) { manualRow($0) }
                    }
                }
                .padding(.horizontal, Theme.Space.s4).padding(.bottom, Theme.Space.s3)
            }
            .scrollIndicators(.visible)
        } footer: {
            EmptyView()
        }
    }

    private func section<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Text(title).font(.scaled(.label, .title)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
            trailing()
        }
        .padding(.top, Theme.Space.s2)
        .accessibilityAddTraits(.isHeader)
    }

    private func appRow(_ app: String, names: [String]) -> some View {
        HStack(spacing: Theme.Space.s3) {
            Image(nsImage: Self.icon(app)).resizable().interpolation(.high)
                .frame(width: LookSmartCleanBoardLayout.appIcon, height: LookSmartCleanBoardLayout.appIcon).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(app).font(.scaled(.label)).lineLimit(1).truncationMode(.tail).help(app)
                Text("\(SmartCleanCards.list(names)) not scanned").font(.scaled(.body)).foregroundStyle(Theme.Look.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.Space.s1)
        .accessibilityElement(children: .combine)
    }

    /// The app's Finder icon where it is installed in /Applications; the system's app icon otherwise.
    @MainActor static func icon(_ app: String) -> NSImage {
        let path = "/Applications/\(app).app"
        return FileManager.default.fileExists(atPath: path) ? NSWorkspace.shared.icon(forFile: path) : NSWorkspace.shared.icon(for: .applicationBundle)
    }

    private func manualRow(_ line: SmartCleanManualLine) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(line.name).font(.scaled(.label)).lineLimit(1).truncationMode(.tail).help(line.name)
                Spacer(minLength: 0)
                Text(line.size).font(.scaled(.label, .value)).numerals().foregroundStyle(Theme.Look.ink2).lineLimit(1).fixedSize()
            }
            Text(line.sentence).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3).fixedSize(horizontal: false, vertical: true)
            LookButton(title: copied.contains(line.id) ? SmartCleanManual.scanAgainTitle : line.actionTitle, height: Theme.LookSize.smallControl) {
                act(line)
            }
            .fixedSize().padding(.top, Theme.Space.s1)
        }
        .padding(.vertical, Theme.Space.s2)
        .accessibilityElement(children: .contain).accessibilityLabel(line.spoken)
    }

    private func act(_ line: SmartCleanManualLine) {
        if copied.contains(line.id) {
            copied.remove(line.id)
            actions.scan()
            return
        }
        switch line.action {
        case .getXcode: actions.open(SmartCleanManual.xcodeStoreURL)
        case .copyCommand(let command):
            actions.copy(command)
            copied.insert(line.id)
        }
    }
}

// MARK: Scan automatically (R13, D8)

/// The toolbar's boxed calendar button (D8): it opens the app's menu with the three choices, the current one checked, then the next and
/// the last scan as disabled items. A choice writes `AppSettings.scanSchedule` as `ScanAutomaticallyCard` does (L2, L8).
struct LookSmartCleanScheduleButton: View {
    let lastScan: CleanLastScan?
    let scanning: Bool
    var store = ScheduledScanStore()
    @Environment(\.appSettings) private var settings

    var body: some View {
        let schedule = settings.scanSchedule
        LookMenuButton(items: Self.items(schedule: schedule, settings: settings, lastScan: lastScan, store: store, scanning: scanning, now: .now) {
            settings.scanSchedule = $0
        }, label: ScanAutomaticallyCard.title, boxed: true, height: LookToolbarLayout.control, symbol: ScanAutomaticallyCard.symbol,
                       alignment: .trailing)
            .help("\(ScanAutomaticallyCard.title): \(schedule.title)")
    }

    /// The menu's items (AC3, `SmartCleanScheduleMenu`): the choices with the current one checked, then the next scan (when on, L6)
    /// and the last one, disabled.
    @MainActor static func items(schedule: ScanSchedule, settings: AppSettings, lastScan: CleanLastScan?, store: ScheduledScanStore,
                                 scanning: Bool, now: Date, pick: @escaping (ScanSchedule) -> Void) -> [LookMenuItem] {
        let lines = ScanAutomaticallyCard.lines(schedule: schedule, settings: settings, lastScan: lastScan, store: store, scanning: scanning,
                                                hasBattery: NavigationSections.macHasBattery, onMains: true, now: now)
        return SmartCleanScheduleMenu.items(schedule: schedule, lines: lines, pick: pick)
    }
}
