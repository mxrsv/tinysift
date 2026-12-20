import Foundation

/// The board's agent session popover's switch (widget board track C, item 5; D127, D133): on in development and canary builds only
/// (`TINY_SNAPSHOTS`, `TINY_UNRELEASED`) until the maintainer turns it on for release; there the Develop menu turns it off and on again
/// at once (`DevFlags`). Off, an AGENTS session tile opens the Agents sheet at its repo, as before, and a session line of the Agents
/// sheet opens nothing. Checks set `override`.
enum SessionPopoverSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.sessionPopover) }
}
