import Foundation

// The board on Liquid Glass, picked on its own from macOS 26 on (spec 2026-12-13-widget-board, D336). Which surfaces are glass is
// `LookSurfaceRole.board` in LookSurface.swift; the values are `Theme.Look.Glass.board…` in Palette.swift.
//
// Public API
//   BoardGlassSwitch                          on in development and canary builds only
//   AppLook.automatic(systemHasGlass:)        the look nobody picked: glass where the system has it
//   LookMaterial.drawsBoardGlass              the board's surfaces draw glass here

/// Whether the board follows the Look setting and that setting starts on Liquid Glass: on in development and canary builds, where the
/// Develop menu turns it off and on; off in a release until the owner says it is on. Checks set `override`.
enum BoardGlassSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.boardGlass) }
}

extension AppLook {
    /// The look while nobody has picked one (D336): the system's own from macOS 26 on, solid below it.
    static func automatic(systemHasGlass: Bool) -> Self { systemHasGlass ? .liquidGlass : .standard }
}

extension LookMaterial {
    /// The board's window, strips, sheets and popovers draw their glass faces: on Liquid Glass, with the switch on. Reduce Transparency
    /// and a system without glass are `solid` already (`resolve`).
    var drawsBoardGlass: Bool { self == .glass && BoardGlassSwitch.isOn }
}
