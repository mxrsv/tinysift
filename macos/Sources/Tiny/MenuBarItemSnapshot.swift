#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// Scenes for the status item's picture (plan task 15): a contact sheet per style, on a strip that stands for the menu bar. A render of
/// the image the controller sets, drawn 2x on the strip, not the running menu bar; `-light` draws it for the light appearance.
extension Main {
    static let menuBarItemScenes: Set<SnapshotScene> = [.menuBarItemLogo, .menuBarItemNumbers]

    @MainActor static func renderMenuBarItem(_ scene: SnapshotScene, to url: URL) async throws {
        let style: MenuBarStyle = scene == .menuBarItemLogo ? .logo : .numbers
        try await render(MenuBarItemSheet(style: style), size: MenuBarItemSheet.size(style), to: url)
    }
}

private struct MenuBarItemSheet: View {
    let style: MenuBarStyle
    @Environment(\.colorScheme) private var scheme

    static let zoom: CGFloat = 2
    private static let pairs: [(title: String, readings: [MenuBarReading])] = [
        ("CPU + RAM", [.cpu, .ram]), ("Network + Free disk", [.network, .freeDisk]),
        ("Agent limit + Battery", [.agentLimit, .battery]), ("CPU + Thermal", [.cpu, .thermal])
    ]
    private static let columns = ["Normal", "Warning", "Unmeasured", "Widest"]

    static func size(_ style: MenuBarStyle) -> NSSize {
        style == .logo ? NSSize(width: 620, height: 200) : NSSize(width: 190 + CGFloat(columns.count) * 440, height: 70 + CGFloat(pairs.count + 3) * 70)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if style == .logo {
                row("Logo", [MenuBarItemState(style: .logo, values: [], warning: false)])
                row("Logo, disk almost full", [MenuBarItemState(style: .logo, values: [], warning: true)])
                row("Numbers with nothing to show", [MenuBarItemState(style: .numbers, values: [], warning: true)])
            } else {
                HStack(spacing: 20) {
                    Text("").frame(width: 130)
                    ForEach(Self.columns, id: \.self) { Text($0).frame(width: 420, alignment: .leading) }
                }
                ForEach(Self.pairs, id: \.title) { pair in
                    row(pair.title, (0..<4).map { data in
                        MenuBarItemState(style: style, values: pair.readings.map { MenuBarReadingFixture.value($0, data) }, warning: false)
                    })
                }
                row("Disk almost full", ([(.cpu, .ram), (.network, .freeDisk), (.agentLimit, .battery), (.freeDisk, .thermal)] as [(MenuBarReading, MenuBarReading)]).map { pair in
                    MenuBarItemState(style: style, values: [MenuBarReadingFixture.value(pair.0, 0), MenuBarReadingFixture.value(pair.1, 0)], warning: true)
                })
            }
        }
        .font(.scaled(.caption)).foregroundStyle(scheme == .dark ? Color.white.opacity(0.7) : Color.black.opacity(0.7))
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(scheme == .dark ? Color(white: 0.09) : Color(white: 0.93))
    }

    private func row(_ title: String, _ states: [MenuBarItemState]) -> some View {
        HStack(spacing: 20) {
            Text(title).frame(width: 130, alignment: .leading)
            ForEach(Array(states.enumerated()), id: \.offset) { _, state in strip(state) }
        }
    }

    /// The item on a strip the height of the menu bar.
    private func strip(_ state: MenuBarItemState) -> some View {
        let appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        let image = MenuBarItemImage.image(state, appearance: appearance)
        let ink = scheme == .dark ? Color.white : Color.black
        return ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 6).fill(scheme == .dark ? Color(red: 0.17, green: 0.2, blue: 0.23) : Color(red: 0.8, green: 0.84, blue: 0.9))
            if image.isTemplate {
                Image(nsImage: image).resizable().renderingMode(.template).foregroundStyle(ink)
                    .frame(width: image.size.width * Self.zoom, height: image.size.height * Self.zoom).padding(.leading, 12)
            } else {
                Image(nsImage: image).resizable().frame(width: image.size.width * Self.zoom, height: image.size.height * Self.zoom).padding(.leading, 12)
            }
        }
        .frame(width: 420, height: 26 * Self.zoom)
    }
}

/// Sample readings from the approved mock: 0 normal, 1 warning, 2 unmeasured, 3 widest. Settings › Menu Bar's scenes use them too.
enum MenuBarReadingFixture {
    static func value(_ reading: MenuBarReading, _ data: Int) -> MenuBarReadingValue {
        let none = data == 2
        func pick<T>(_ normal: T, _ warning: T, _ widest: T) -> T { data == 1 ? warning : data == 3 ? widest : normal }
        switch reading {
        case .cpu:
            return MenuBarReadingValue(reading: .cpu, label: "CPU", value: none ? nil : pick("23%", "97%", "100%"),
                                       severity: pick(.normal, .critical, .critical), level: none ? nil : pick(0.23, 0.97, 1))
        case .ram:
            return MenuBarReadingValue(reading: .ram, label: "RAM", value: none ? nil : pick("13.1 GB", "15.6 GB", widestMemory),
                                       severity: pick(.normal, .warning, .warning), level: none ? nil : pick(0.41, 0.97, 0.98))
        case .network:
            return MenuBarReadingValue(reading: .network, label: nil, value: none ? nil : pick("2.4 MB/s", "18.7 MB/s", "812.4 MB/s"),
                                       secondary: none ? nil : pick("120 KB/s", "2.1 MB/s", "96.3 MB/s"))
        case .freeDisk:
            return MenuBarReadingValue(reading: .freeDisk, label: "FREE", value: none ? nil : pick("61 GB", "4.2 GB", "1.84 TB"),
                                       severity: pick(.normal, .critical, .normal), level: none ? nil : pick(0.12, 0.01, 0.92))
        case .agentLimit:
            return MenuBarReadingValue(reading: .agentLimit, label: data == 3 ? "WEEKLY" : "5-HOUR", tool: .claudeCode,
                                       value: pick("42%", "6%", "100%"), severity: pick(.normal, .warning, .normal))
        case .battery:
            return MenuBarReadingValue(reading: .battery, label: "BAT", value: none ? nil : pick("86%", "8%", "100%"),
                                       charging: data != 1, level: none ? nil : pick(0.86, 0.08, 1))
        case .thermal:
            return MenuBarReadingValue(reading: .thermal, label: "THERMAL", value: pick("Normal", "Serious", "Critical"),
                                       severity: pick(.normal, .warning, .critical))
        }
    }

    /// The widest RAM figure is this Mac's own memory: the item's column is sized for it, so a larger sample would be cut.
    private static var widestMemory: String {
        "\(LookOverviewModel.gigabytes(Double(ProcessInfo.processInfo.physicalMemory))) GB"
    }
}
#endif
