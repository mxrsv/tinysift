import AppKit
import SwiftUI

/// The board on Liquid Glass (spec 2026-12-13-widget-board, D336, D296): which look a Mac starts in, whose pick is kept, and that the
/// one blue and the neutral grays stay legible. Throwaway defaults suites only.
@MainActor enum BoardGlassTests {
    static func run() throws {
        try glassIsAutomaticFromMacOS26()
        try aPickIsKept()
        try reduceTransparencyIsSolid()
        try oneBlueAndNeutralGraysAreLegible()
        print("PASS: 4 board glass checks (automatic from macOS 26, a pick is kept, Reduce Transparency is solid, one blue)")
    }

    private static func suite() -> (UserDefaults, () -> Void) {
        let name = "tinysift-board-glass-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, { defaults.removePersistentDomain(forName: name) })
    }

    private static func glassIsAutomaticFromMacOS26() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        try check(AppLook.automatic(systemHasGlass: true) == .liquidGlass && AppLook.automatic(systemHasGlass: false) == .standard,
                  "glass where the system has it, solid below macOS 26")
        // What every version before D336 stored on macOS 26, with nobody asked.
        defaults.set(AppLook.standard.rawValue, forKey: AppSettings.Key.look)
        try check(AppSettings(defaults: defaults, automaticLook: .liquidGlass).look == .liquidGlass, "a Default nobody picked gives way")
        try check(AppSettings(defaults: defaults, automaticLook: .standard).look == .standard, "and stays solid below macOS 26")
    }

    private static func aPickIsKept() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults, automaticLook: .liquidGlass)
        settings.look = .standard
        try check(AppSettings(defaults: defaults, automaticLook: .liquidGlass).look == .standard, "Solid stays picked at the next launch")
        try check(defaults.object(forKey: AppSettings.Key.look) == nil, "the earlier versions' key is not written")
        settings.reset()
        try check(settings.look == .standard, "Reset leaves the look")
        try check(AppLook.standard.title == "Solid", "the other look is not called Default")
    }

    private static func reduceTransparencyIsSolid() throws {
        try check(LookMaterial.resolve(look: .liquidGlass, systemHasGlass: true, reduceTransparency: false) == .glass, "glass otherwise")
        try check(LookMaterial.resolve(look: .liquidGlass, systemHasGlass: true, reduceTransparency: true) == .solid,
                  "Reduce Transparency keeps the board solid")
    }

    private static func oneBlueAndNeutralGraysAreLegible() throws {
        let board = Theme.Look.Board.self, glass = Theme.Look.Glass.self
        let blue = NSColor(hex: Theme.Look.actionHex), caption = NSColor(hex: board.captionHex)
        try check(Theme.contrast(NSColor(board.action), blue) < 1.01, "the board's buttons take the app's one blue")
        try check(Theme.contrast(NSColor(board.onAction), NSColor(board.action)) >= 4.5, "the words on it reach 4.5:1")
        try check(Theme.contrast(NSColor(board.action), NSColor(board.tile)) >= 3, "its ring stands 3:1 off a tile")
        // The brightest thing the window puts behind a sheet is Smart Clean's blue tile.
        let sheet = mix(NSColor(hex: glass.boardFloatingHex), over: blue, glass.boardFloatingShare)
        for (name, surface) in [("tile", NSColor(board.tile)), ("sheet over the blue tile", sheet)] {
            let ratio = Theme.contrast(caption, surface)
            try check(ratio >= 4.5, "the caption reaches 4.5:1 on the \(name) (\(ratio))")
        }
    }

    /// `color` at `share` over `base`, in sRGB.
    private static func mix(_ color: NSColor, over base: NSColor, _ share: CGFloat) -> NSColor {
        let c = color.usingColorSpace(.sRGB) ?? color, b = base.usingColorSpace(.sRGB) ?? base
        func at(_ v: CGFloat, _ w: CGFloat) -> CGFloat { v * share + w * (1 - share) }
        return NSColor(srgbRed: at(c.redComponent, b.redComponent), green: at(c.greenComponent, b.greenComponent),
                       blue: at(c.blueComponent, b.blueComponent), alpha: 1)
    }
}
