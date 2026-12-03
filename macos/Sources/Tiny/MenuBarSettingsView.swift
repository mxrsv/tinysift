import SwiftUI

/// The Menu Bar page of Settings (BR1, BR7, BR10, PP1 to PP3, SW6): one column. The Preview
/// is pinned under the title while the rest scrolls; below it `Show` (the item's style), `Readings` (up to two), `Popover`'s `Opens
/// on` and the popover's pages. Both lists reorder by dragging a whole row (`MenuBarReorderList`), and a row's `⋯` moves it one place
/// for the keyboard and VoiceOver. Order and switches go to the store; the Preview follows the order of a drag in progress.
struct MenuBarSettingsView: View {
    @Environment(\.appSettings) private var settings
    @Environment(\.menuBarLive) private var live
    /// The readings' order while a row is held, so the Preview follows the drag; `nil` otherwise.
    @State private var heldReadings: [MenuBarReading]?
    @State private var systemLight = MenuBarLiveReadings.systemMenuBarIsLight

    var body: some View {
        let model = settings.menuBarModel(hasBattery: live.hasBattery)
        let light = live.menuBarLight ?? systemLight
        SettingsPage(title: "Menu Bar", pinned: { MenuBarPreviewStrip(state: previewState(model), light: light) }) {
            SettingsGroup("Show") {
                MenuBarStyleCards(picked: model.style, light: light) { style in
                    let before = settings.menuBarReadingsOn
                    settings.chooseMenuBarStyle(style, hasBattery: live.hasBattery)
                    // `Numbers` with nothing on turns two readings on: say which, since the switches change out of sight.
                    let added = MenuBarReading.allCases.filter { settings.menuBarReadingsOn.contains($0) && !before.contains($0) }
                    if !added.isEmpty {
                        AccessibilityNotification.Announcement("\(added.map(\.title).joined(separator: " and ")) turned on").post()
                    }
                }
            }
            readings(model)
            SettingsGroup("Popover") { opensOn }
            // The new popover's tabs are fixed (UG-PO2), so its page order and switches would do nothing there.
            if !NewPopoverSwitch.built { pages }
        }
        .onDisappear { live.hold(nil) }
        .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name("AppleInterfaceThemeChangedNotification"))) { _ in
            systemLight = MenuBarLiveReadings.systemMenuBarIsLight
        }
    }

    // MARK: Preview

    /// The item for the settings now, or for the order of a drag in progress, with the live values: what the status item would draw.
    private func previewState(_ model: MenuBarReadingsModel) -> MenuBarItemState {
        var shown = model
        if let heldReadings { shown.order = heldReadings }
        return MenuBarItemState(style: model.style, values: live.values(shown.shownInItem), warning: live.diskAlmostFull())
    }

    // MARK: Readings

    private func readings(_ model: MenuBarReadingsModel) -> some View {
        let rows = model.available
        let values = Dictionary(live.values(rows).map { ($0.reading, $0) }, uniquingKeysWith: { first, _ in first })
        return SettingsGroup(title: "Readings", trailing: {
            Text(model.countText).font(.scaled(.body)).monospacedDigit()
                .foregroundStyle(model.onAvailable.count >= MenuBarReadingsModel.limit ? Theme.Look.ink : Theme.Look.ink3)
                .accessibilityLabel("\(model.onAvailable.count) of \(MenuBarReadingsModel.limit) readings on")
        }, content: {
            if model.rowsInert { SettingsNote(MenuBarReadingsModel.inertNote) }
            MenuBarReorderList(items: rows, inert: model.rowsInert, gap: SettingsStyle.rowGap,
                               onPreview: { heldReadings = $0; live.hold($0) },
                               commit: setReadingOrder) { reading in
                readingRow(reading, model: model, rows: rows, value: values[reading])
            }
        })
    }

    private func readingRow(_ reading: MenuBarReading, model: MenuBarReadingsModel, rows: [MenuBarReading],
                            value: MenuBarReadingValue?) -> some View {
        let isOn = model.on.contains(reading)
        let canSwitch = model.canSwitch(reading)
        return MenuBarListRow(
            icon: .reading(reading), title: reading.title, value: value?.rowFigure ?? MenuBarReadingValue.dash,
            valueTone: value?.severity.settingsTone ?? Theme.Look.ink3,
            spokenValue: value.map(MenuBarItemState.spoken),
            isOn: Binding(get: { isOn }, set: { on in
                settings.setMenuBarReading(reading, on: on, hasBattery: live.hasBattery)
                // The cap dims the other switches without a sound: say why (WCAG 4.1.3).
                if on, settings.menuBarReadingsOn.count >= MenuBarReadingsModel.limit {
                    AccessibilityNotification.Announcement("\(MenuBarReadingsModel.limit) of \(MenuBarReadingsModel.limit) readings on. Switch one off to choose another.").post()
                }
            }),
            canSwitch: canSwitch, dimmed: !isOn && !canSwitch,
            disabledHint: isOn ? "The last reading stays on while the menu bar shows numbers."
                : "\(MenuBarReadingsModel.limit) readings are on. Switch one off to choose this one.",
            moveUp: step(reading, -1, name: reading.title, in: rows) { setReadingOrder($0) },
            moveDown: step(reading, 1, name: reading.title, in: rows) { setReadingOrder($0) })
    }

    // MARK: Popover

    private var opensOn: some View {
        let available = PopoverPage.opensOnPages(hasBattery: live.hasBattery)
        let visible = settings.visiblePopoverPages(available: available)
        let current = settings.popoverOpensOn
        let shown = current.page(among: visible).map(PopoverOpensOn.page) ?? .lastPage
        return SettingsRow(title: "Opens on", speaksTitle: false) {
            LookMenuButton(items: PopoverOpensOn.choices(among: visible).map { choice in
                LookMenuItem(title: choice.title, checked: choice == shown) { settings.popoverOpensOn = choice }
            }, label: "Opens on, \(shown.title)", title: shown.title)
        }
    }

    // MARK: Popover pages

    private var pages: some View {
        let available = PopoverPage.available(hasBattery: live.hasBattery)
        let rows = settings.popoverPageOrder.filter(available.contains)
        let visible = settings.visiblePopoverPages(available: available)
        return SettingsGroup("Popover pages") {
            MenuBarReorderList(items: rows, gap: SettingsStyle.rowGap, onPreview: { _ in },
                               commit: setPageOrder) { page in
                let isOn = visible.contains(page)
                MenuBarListRow(
                    icon: .screen(page.screen), title: page.title,
                    isOn: Binding(get: { isOn }, set: { setVisible(page, $0) }),
                    canSwitch: !isOn || settings.canHidePopoverPage(page, available: available), dimmed: !isOn,
                    height: SettingsStyle.pageRowHeight,
                    moveUp: step(page, -1, name: page.title, in: rows) { setPageOrder($0) },
                    moveDown: step(page, 1, name: page.title, in: rows) { setPageOrder($0) })
            }
        }
    }

    /// The rows shown in a new order, folded into the full order the store keeps.
    private func setReadingOrder(_ shown: [MenuBarReading]) {
        settings.menuBarReadingOrder = MenuBarReorder.merging(shown, into: settings.menuBarReadingOrder)
    }

    private func setPageOrder(_ shown: [PopoverPage]) {
        settings.popoverPageOrder = MenuBarReorder.merging(shown, into: settings.popoverPageOrder)
    }

    private func setVisible(_ page: PopoverPage, _ on: Bool) {
        var hidden = settings.hiddenPopoverPages
        if on { hidden.remove(page) } else { hidden.insert(page) }
        settings.hiddenPopoverPages = hidden
    }

    /// A row's `⋯` move one place up or down among the rows shown, or `nil` at an end. The new place is said, since nothing else speaks of it.
    private func step<Item: Hashable>(_ item: Item, _ by: Int, name: String, in rows: [Item],
                                      apply: @escaping ([Item]) -> Void) -> (() -> Void)? {
        guard let index = rows.firstIndex(of: item), rows.indices.contains(index + by) else { return nil }
        return {
            apply(MenuBarReorder.moving(rows, from: index, to: index + by))
            AccessibilityNotification.Announcement("\(name), \(index + by + 1) of \(rows.count)").post()
        }
    }
}
