import SwiftUI

// Battery's "Keeping this Mac awake" (spec 2026-12-13-widget-board, D375).
//
// Public API
//   BoardAwakeView          the list, with each app's Quit under the pointer
//   View.followsPowerHolds  keeps the holds current while the popover is open

struct BoardAwakeView: View {
    let awake: KeptAwake
    var pointedRow: String?
    let quit: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            Text(KeptAwake.title).font(.scaled(.caption, .value)).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { ForEach(awake.rows) { row($0) } }
                .padding(.horizontal, -Theme.Space.s2)
            // Apps' names, as many as hold.
            if let more = awake.more { Text(more).font(.scaled(.caption)).lineLimit(1).mayCutOff().help(more) }
        }
    }

    private func row(_ row: KeptAwake.Row) -> some View {
        MonitorRow(spoken: row.spoken, quit: row.quits ? (AppQuitLabel.bare, AppQuitLabel.spoken(for: row.name), { quit(row.id) }) : nil,
                   pointed: pointedRow == row.id) {
            StatsRowIconView(icon: row.icon, size: BoardLayout.Popover.rowIcon)
            // An app's name and its own words are not TinySift's to choose (`CutText.swift`).
            (Text(row.name).foregroundColor(Theme.Look.Board.value) + Text(row.reason.map { "  \($0)" } ?? "").foregroundColor(Theme.Look.Board.caption))
                .font(.scaled(.label)).lineLimit(1).mayCutOff()
        } trail: {
            if let held = row.held {
                Text(held).font(.scaled(.label)).numerals().foregroundStyle(Theme.Look.Board.value).lineLimit(1).fixedSize()
            }
        }
    }
}

extension View {
    /// Asks macOS as the popover opens and again with each of the window's samples, which stop while it is hidden or the Mac sleeps.
    func followsPowerHolds(_ holds: Binding<[PowerHold]>, sampledAt: Date?) -> some View {
        task(id: sampledAt) {
            guard KeptAwakeSwitch.isOn else { return }
            let read = await Task.detached { PowerHoldReader.read() }.value
            if !Task.isCancelled { holds.wrappedValue = read }
        }
    }
}
