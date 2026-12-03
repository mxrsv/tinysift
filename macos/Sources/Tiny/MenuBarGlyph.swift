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

    /// `appearance` is the status button's `effectiveAppearance`; it only matters with a warning, where the logo's colour is
    /// `NSColor.labelColor` resolved under it. `nil` resolves under the current appearance.
    static func image(warning: Bool, appearance: NSAppearance? = nil) -> NSImage {
        let gap: CGFloat = 3
        let width = height + (warning ? gap + triangleSize.width : 0)
        let ink = warning ? resolved(.labelColor, under: appearance) : .black
        let triangle = warning ? Self.triangle(appearance: appearance) : nil
        let image = NSImage(size: NSSize(width: width, height: height), flipped: true) { _ in
            ink.setFill()
            NSBezierPath(cgPath: LogoMark.tile(side: height).cgPath).fill()
            let hole = NSBezierPath(cgPath: LogoMark.mark(side: height).cgPath)
            hole.windingRule = .evenOdd
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            hole.fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            triangle?.draw(in: NSRect(x: height + gap, y: (height - triangleSize.height) / 2,
                                      width: triangleSize.width, height: triangleSize.height),
                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return true
        }
        image.isTemplate = !warning
        return image
    }

    /// The filled system Orange warning triangle, 13 × 12 pt. A filled symbol keeps its shape at menu bar size; a line triangle is too
    /// thin there (SP60). The symbol is tinted with its own alpha (`sourceIn`), so its exclamation mark stays a hole, as the template
    /// glyph cut it. `Numbers` draws the same triangle before its readings (`MenuBarItemImage`).
    static func triangle(appearance: NSAppearance?) -> NSImage? {
        let orange = resolved(.systemOrange, under: appearance)
        guard let symbol = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil) else { return nil }
        return NSImage(size: triangleSize, flipped: false) { rect in
            symbol.draw(in: rect)
            orange.set()
            rect.fill(using: .sourceIn)
            return true
        }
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
