import AppKit
import SwiftUI

/// The status item's picture: the sidebar's logo tile with its mark cut out. Without a warning it is a template image, so the menu bar
/// tints it for light, dark and a busy wallpaper. While the startup disk is almost full (MB1) a filled system Orange triangle sits
/// beside it, and the image is no longer a template: the logo is drawn in the menu bar's text colour for the appearance it was made
/// for, so the controller redraws it when the button's appearance changes.
enum MenuBarGlyph {
    static let height: CGFloat = 16
    /// The warning triangle's size (MB1).
    static let triangleSize = NSSize(width: 13, height: 12)
    private static let warningGap: CGFloat = 3
    /// Retina backing scale for pre-rasterized menu-bar bitmaps.
    static let rasterScale: CGFloat = 2
    @MainActor private static var triangleCache: [NSAppearance.Name: NSImage] = [:]

    static func width(warning: Bool) -> CGFloat {
        height + (warning ? warningGap + triangleSize.width : 0)
    }

    /// Rasterizes `draw` into a 2x Retina bitmap so repeated menu-bar draws and
    /// multi-display replicants blit pixels instead of re-running CoreText and vector paths.
    static func rasterized(size: NSSize, flipped: Bool, template: Bool = false, draw: (CGContext) -> Void) -> NSImage {
        let scale = rasterScale
        let pixelsWide = max(1, Int(ceil(size.width * scale)))
        let pixelsHigh = max(1, Int(ceil(size.height * scale)))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelsWide,
            pixelsHigh: pixelsHigh,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let baseContext = NSGraphicsContext(bitmapImageRep: rep) else {
            let fallback = NSImage(size: size)
            fallback.isTemplate = template
            return fallback
        }
        let targetContext = flipped ? NSGraphicsContext(cgContext: baseContext.cgContext, flipped: true) : baseContext
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = targetContext
        let cgContext = targetContext.cgContext
        cgContext.saveGState()
        if flipped {
            cgContext.translateBy(x: 0, y: size.height * scale)
            cgContext.scaleBy(x: scale, y: -scale)
        } else {
            cgContext.scaleBy(x: scale, y: scale)
        }
        draw(cgContext)
        cgContext.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
        rep.size = size
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        image.isTemplate = template
        return image
    }

    /// `appearance` is the status button's `effectiveAppearance`; it only matters with a warning, where the logo's colour is
    /// `NSColor.labelColor` resolved under it. `nil` resolves under the current appearance.
    @MainActor static func image(warning: Bool, appearance: NSAppearance? = nil) -> NSImage {
        let size = NSSize(width: width(warning: warning), height: height)
        let ink = warning ? resolved(.labelColor, under: appearance) : .black
        let triangle = warning ? Self.triangle(appearance: appearance) : nil
        return rasterized(size: size, flipped: true, template: !warning) { _ in
            ink.setFill()
            NSBezierPath(cgPath: LogoMark.tile(side: height).cgPath).fill()
            let hole = NSBezierPath(cgPath: LogoMark.mark(side: height).cgPath)
            hole.windingRule = .evenOdd
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            hole.fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            triangle?.draw(in: NSRect(x: height + warningGap, y: (height - triangleSize.height) / 2,
                                      width: triangleSize.width, height: triangleSize.height),
                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    /// The filled system Orange warning triangle, 13 × 12 pt. A filled symbol keeps its shape at menu bar size; a line triangle is too
    /// thin there (SP60). The symbol is tinted with its own alpha (`sourceIn`), so its exclamation mark stays a hole, as the template
    /// glyph cut it. `Numbers` draws the same triangle before its readings (`MenuBarItemImage`).
    @MainActor static func triangle(appearance: NSAppearance?) -> NSImage? {
        let appearanceName = (appearance ?? NSAppearance.currentDrawing()).name
        if let cached = triangleCache[appearanceName] { return cached }
        let orange = resolved(.systemOrange, under: appearance)
        guard let symbol = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil) else { return nil }
        let rect = NSRect(origin: .zero, size: triangleSize)
        let built = rasterized(size: triangleSize, flipped: false) { _ in
            symbol.draw(in: rect)
            orange.set()
            rect.fill(using: .sourceIn)
        }
        triangleCache[appearanceName] = built
        return built
    }

    /// A dynamic system colour as the plain sRGB value it has under `appearance`.
    static func resolved(_ color: NSColor, under appearance: NSAppearance?) -> NSColor {
        var out = color
        (appearance ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance { out = color.usingColorSpace(.sRGB) ?? color }
        return out
    }

    /// What VoiceOver says for the item.
    static func label(warning: Bool) -> String {
        warning ? "TinySift, startup disk almost full" : "TinySift"
    }
}
