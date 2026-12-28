import AppKit
import SwiftUI

/// Look v2's shared blocks, part A (task 07; spec LV-B1, LV-B4, LV-G1, LV-C3, the audit's focus line):
/// the toolbar's sizes are tokens with a 28 pt hit area, a page's status always names its state in words and colours a state icon,
/// look v2's card is one step above the page, its focus tint reaches 3:1 without dropping ink under 4.5:1, and the filled button's
/// steps keep white legible. The checks build the release path, so they read look v2's raw values, never the switched tokens.
@MainActor enum LookBlocksTests {
    static func run() throws {
        try toolbarSizesAreTokens()
        try statusNamesItsState()
        try cardSitsAbovePage()
        try focusTintReaches3To1()
        try filledStepsKeepWhiteLegible()
        try boardTileKeepsContrast()
        print("PASS: 6 look v2 block checks (toolbar sizes, status marks, card step, focus tint, filled steps, board tile contrast)")
    }

    private static func toolbarSizesAreTokens() throws {
        try check(LookToolbarLayout.control == Theme.LookSize.cardButton && LookToolbarLayout.control >= 28,
                  "toolbar controls are a token and at least the 28 pt hit area")
        try check(LookToolbarLayout.height == 54 && LookToolbarLayout.drawn == 58, "the bar is the mock's 54 pt, content starts at 58")
    }

    private static func statusNamesItsState() throws {
        try check(LookPageStatus.severity(.normal, "Normal").mark == .ok, "a fine page says so with the ok mark")
        try check(LookPageStatus.severity(.warning, "High load").mark == .warning
                  && LookPageStatus.severity(.critical, "Maxed out").mark == .critical, "warning and critical keep their marks")
        for mark: LookPageStatus.Mark in [.ok, .warning, .critical] {
            try check(mark.symbol != nil && mark.spoken != nil, "\(mark) has an icon and a spoken word, never colour alone")
        }
        try check(LookPageStatus.Mark.ok.color == Theme.Look.ok && LookPageStatus.Mark.warning.color == Theme.Look.warning
                  && LookPageStatus.Mark.critical.color == Theme.Look.critical, "a state icon takes its state colour (FE-C3)")
        try check(LookPageStatus.Mark.none.symbol == nil && LookPageStatus.Mark.symbol("arrow.down.circle").spoken == nil,
                  "a status that is not a state draws no state icon")
        // DESIGN.md, App colour: a warning is the line triangle, critical the filled octagon. The board's views and the floating notice
        // take these through `Severity.symbol`; `test-native.sh` fails a board file that names another warning symbol.
        try check(Severity.warning.symbol == "exclamationmark.triangle" && Severity.critical.symbol == "exclamationmark.octagon.fill",
                  "a warning draws the line triangle and a critical one the filled octagon")
    }

    private static func cardSitsAbovePage() throws {
        let page = NSColor(Theme.Look.page), card = NSColor(Theme.Look.cardBottom)
        try check(luminance(card) > luminance(page), "look v2's card is lighter than the page (LV-G1)")
    }

    private static func focusTintReaches3To1() throws {
        let alpha = CGFloat(Theme.Look.focusAlpha)
        let ink = NSColor(Theme.Look.ink)
        for (name, surface) in [("page", Theme.Look.page), ("card", Theme.Look.cardBottom), ("card top", Theme.Look.cardTop),
                                ("field", Theme.Look.field)] {
            let base = NSColor(surface), focused = whitened(base, alpha)
            try check(Theme.contrast(focused, base) >= 3, "focus on the \(name) differs by 3:1 (\(Theme.contrast(focused, base)))")
            try check(Theme.contrast(whitened(ink, alpha), focused) >= 4.5, "ink on focus on the \(name) keeps 4.5:1")
        }
        try check(alpha > 0.12 * 2, "focus is unlike hover, even hover raised by Increase Contrast")
    }

    private static func filledStepsKeepWhiteLegible() throws {
        try check(Theme.contrast(.white, NSColor(hex: Theme.Look.actionHex)) >= 4.5, "white on the action blue")
        try check(Theme.contrast(.white, NSColor(hex: Theme.Look.actionPressedHex)) >= 4.5, "white on the pressed step")
        try check(Theme.contrast(.white, NSColor(hex: Theme.Look.actionLitHex)) >= 4, "white on the hover step (the mock's 1.1 brightness)")
    }

    /// The board's tile (contrast review, 2026-12-21): its track, free dots and focus rim reach 3:1, a kept figure and the caption 4.5:1,
    /// so focus can lighten the rim alone and leave the text as it is.
    private static func boardTileKeepsContrast() throws {
        let board = Theme.Look.Board.self
        let tile = NSColor(board.tile), ink = NSColor(Theme.Look.ink)
        for (name, mark) in [("track", board.tileTrack), ("free dot", board.freeDot)] {
            let color = NSColor(mark)
            try check(color.alphaComponent == 1, "the tile's \(name) is solid")
            try check(Theme.contrast(color, tile) >= 3, "the tile's \(name) reaches 3:1 (\(Theme.contrast(color, tile)))")
            try check(Theme.contrast(NSColor(board.value), color) >= 3, "a white fill stands 3:1 off the \(name)")
        }
        let ready = NSColor(board.readyFill), readyTrack = whitened(ready, NSColor(board.readyTrack).alphaComponent)
        try check(Theme.contrast(NSColor(board.readyInk), readyTrack) >= 3, "the blue tile's ticked part stands 3:1 off the rest")
        let kept = blended(ink, over: tile, CGFloat(board.dimmedFigure))
        try check(Theme.contrast(kept, tile) >= 4.5, "a kept figure reaches 4.5:1 (\(Theme.contrast(kept, tile)))")
        try check(Theme.contrast(NSColor(board.caption), tile) >= 4.5, "the caption reaches 4.5:1 on the tile")
        let rim = NSColor(board.focusRim)
        let focusRim = whitened(tile, rim.alphaComponent)
        try check(Theme.contrast(focusRim, tile) >= 3, "the focus rim reaches 3:1 (\(Theme.contrast(focusRim, tile)))")
        try check(rim.alphaComponent > NSColor(board.tileRimHover).alphaComponent, "the focus rim is brighter than the hover rim")
    }

    /// `color` at `alpha` over `base`, in sRGB.
    private static func blended(_ color: NSColor, over base: NSColor, _ alpha: CGFloat) -> NSColor {
        let c = color.usingColorSpace(.sRGB) ?? color, b = base.usingColorSpace(.sRGB) ?? base
        func mix(_ v: CGFloat, _ w: CGFloat) -> CGFloat { v * alpha + w * (1 - alpha) }
        return NSColor(srgbRed: mix(c.redComponent, b.redComponent), green: mix(c.greenComponent, b.greenComponent),
                       blue: mix(c.blueComponent, b.blueComponent), alpha: 1)
    }

    /// `color` under white at `alpha`, as the focus overlay composites it, in sRGB.
    private static func whitened(_ color: NSColor, _ alpha: CGFloat) -> NSColor {
        let c = color.usingColorSpace(.sRGB) ?? color
        func over(_ v: CGFloat) -> CGFloat { v * (1 - alpha) + alpha }
        return NSColor(srgbRed: over(c.redComponent), green: over(c.greenComponent), blue: over(c.blueComponent), alpha: 1)
    }

    private static func luminance(_ color: NSColor) -> CGFloat {
        Theme.contrast(color, .black) - 1
    }
}
