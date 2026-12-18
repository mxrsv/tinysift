import Foundation

/// The board's Agents tab's switch (widget board track C, item 4): on in development and canary builds only (`TINY_SNAPSHOTS`,
/// `TINY_UNRELEASED`) until the maintainer turns it on for release; there the Develop menu turns it off and on again at once
/// (`DevFlags`). Off, the top bar draws no `Board · Agents` control and every way into the tab lands on the board. Checks set `override`.
enum AgentsTabSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.agentsTab) }
}
