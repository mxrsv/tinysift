import Foundation

/// The widget board's switch (spec 2026-12-13-widget-board, D7): the main window draws the board in development and canary
/// builds only (`TINY_SNAPSHOTS`, `TINY_UNRELEASED`) until the maintainer turns it on for release; a distribution build keeps the sidebar window.
/// A development or canary build can keep the sidebar window from its Develop menu, from the next launch (`DevFlags`). Checks and scenes
/// set `override`.
enum WidgetBoardSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.widgetBoard) }
}
