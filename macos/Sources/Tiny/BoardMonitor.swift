import Foundation
import TinyEngine

// The Monitor tab's tiles beside CPU, Memory and the limits (spec 2026-12-13-widget-board, D312): Battery and Heat in SYSTEM; Sessions,
// Network and Ports in ACTIVITY. Logic only, derived from readings the window already holds: none of them reads anything of its own.
//
// Public API
//   BoardMonitor.battery(_:)            the charge and what is left of it; nil on a Mac with no battery
//   BoardMonitor.heat(_:)               macOS's thermal state in a word
//   BoardMonitor.network(_:unit:line:sampling:)   the rate down, the rate up under it and the last hour's line
//   BoardMonitor.ports(_:)              how many ports are open
//   BoardMonitor.sessions(_:)           how many agent sessions are open

enum BoardMonitor {
    static let batteryID = "battery"
    static let heatID = "heat"
    static let networkID = "network"
    static let portsID = "ports"
    static let heatSymbol = "thermometer.medium"
    static let portsSymbol = "point.3.connected.trianglepath.dotted"
    /// The word after the rate down.
    static let down = " down"
    static let up = " up"

    /// `78%` over `3h 12m left`, orange when macOS calls it low; nil where there is no battery, and before the first read.
    static func battery(_ availability: BatteryAvailability?) -> BoardTileContent? {
        guard let reading = OverviewBattery(availability: availability, health: nil) else { return nil }
        var tile = BoardTileContent(id: batteryID, label: AppState.Screen.battery.title, glyph: .symbol(AppState.Screen.battery.icon), width: .one,
                                    state: .unavailable)
        guard let percent = reading.percent else { return tile }
        tile.state = .value("\(percent)%")
        tile.low = reading.isLow
        // macOS needs a minute or two on battery before it says how long is left.
        tile.caption = if case .reading(let power)? = availability, power.minutes == nil { reading.stateWord } else { reading.timeLine }
        tile.shortCaption = reading.state == .pluggedNotCharging ? "Plugged in" : nil
        return tile
    }

    static func plugged(_ availability: BatteryAvailability) -> Bool {
        guard case .reading(let reading) = availability else { return false }
        return reading.state == .charging || reading.state == .pluggedNotCharging
    }

    /// Its click opens CPU's popover, which lists what works the Mac hardest.
    static func heat(_ level: ThermalLevel) -> BoardTileContent {
        var tile = BoardTileContent(id: heatID, label: "Heat", glyph: .symbol(heatSymbol), width: .one, state: .value(level.word),
                                    target: .popover(.cpu))
        tile.low = level >= .serious
        return tile
    }

    /// `2.4 MB/s down` over `120 KB/s up`. `sampling` until the first sample arrives or fails.
    static func network(_ usage: FfiSystemUsage?, unit: NetworkSpeedUnit, line: LookLine, sampling: Bool) -> BoardTileContent {
        var tile = BoardTileContent(id: networkID, label: AppState.Screen.network.title, glyph: .symbol(AppState.Screen.network.icon), width: .two,
                                    state: sampling || usage?.networkWarmingUp == true ? .warming : .unavailable)
        if !line.isEmpty { tile.graphic = .line(line) }
        guard let usage, !usage.networkWarmingUp, let rates = usage.network else { return tile }
        tile.state = .value("\(ResourceFormat.rate(Double(rates.receivedBytesPerSecond), unit: unit))\(down)")
        tile.caption = "\(ResourceFormat.rate(Double(rates.sentBytesPerSecond), unit: unit))\(up)"
        return tile
    }

    /// A port two processes hold is one open port.
    static func ports(_ ports: PortsDisplay) -> BoardTileContent {
        let state: BoardTileContent.State = switch ports {
        case .loading: .warming
        case .failed: .unavailable
        case .empty: .value("0 \(BoardFigure.open)")
        case .rows(let rows, _): .value("\(Set(rows.map(\.port)).count) \(BoardFigure.open)")
        }
        return BoardTileContent(id: portsID, label: "Ports", glyph: .symbol(portsSymbol), width: .one, state: state)
    }

    /// `5 open` over `2 working` or `all idle` (D261); with none open it says only that. `sessions` is nil until they were first read,
    /// awaited while `sampling`: an unread list is never `0 open` (D17). `opening`: the tools of the sessions a launch's first list holds, a
    /// count alone, since who works is not measured yet.
    static func sessions(_ sessions: [BoardAgents.Session]?, opening: [AgentTool]? = nil, sampling: Bool = false) -> BoardTileContent {
        if sessions == nil, sampling, let opening {
            var tile = BoardAgents.sessionsTile(opening.enumerated().map { .init(id: "\($0.offset)", tool: $0.element, label: "", cpu: nil, working: false) })
            tile.state = .value("\(opening.count) \(BoardFigure.open)")
            tile.caption = nil
            return tile
        }
        var tile = BoardAgents.sessionsTile(sessions ?? [])
        guard let sessions else {
            tile.state = sampling ? .warming : .unavailable
            tile.caption = nil
            return tile
        }
        tile.state = .value("\(sessions.count) \(BoardFigure.open)")
        if sessions.isEmpty { tile.caption = nil }
        return tile
    }
}
