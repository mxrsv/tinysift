import AppKit
import SwiftUI

/// The agent row's mark and the warning mark, drawn from the same SVG as the approved mock: 16 pt grid, 1.35 stroke, round
/// caps. The popover rail's pages draw the sidebar's symbols instead (`AppState.Screen.icon`), so a page has one icon.
enum StatsGlyph: String, CaseIterable {
    case agents, warning

    fileprivate var shapes: String {
        switch self {
        case .agents: #"<path d="M3 4.500 6.800 8 3 11.500M8.500 12H13"/>"#
        case .warning: #"<path d="M8 2.500 14.200 13.300H1.800Z"/><path d="M8 6.700v3M8 11.600v.1"/>"#
        }
    }

    fileprivate var svg: String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 16 16" fill="none" stroke="black" \
        stroke-width="1.35" stroke-linecap="round" stroke-linejoin="round">\(shapes)</svg>
        """
    }
}

extension AgentTool {
    /// Original geometric marks for each agent tool on a 24×24 grid.
    fileprivate var logoShapes: String {
        switch self {
        case .claudeCode: #"<path d="M12 3.5V20.5M4.64 7.75L19.36 16.25M19.36 7.75L4.64 16.25" fill="none" stroke="black" stroke-width="2.2" stroke-linecap="round"/>"#
        case .codex: #"<path d="M12 3L19.5 7.3V16.7L12 21L4.5 16.7V7.3Z" fill="none" stroke="black" stroke-width="2" stroke-linejoin="round"/><circle cx="12" cy="12" r="2.2"/>"#
        case .antigravity: #"<path d="M5 18.5L12 5L19 18.5" fill="none" stroke="black" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/><circle cx="12" cy="16.5" r="2"/>"#
        case .openCode: #"<path d="M4.500 6.750 10.200 12 4.500 17.250M12.750 18H19.500" fill="none" stroke="black" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>"#
        }
    }

    /// The mark as one vector shape in black: a template the caller tints.
    var logoSVG: String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 24 24" fill="black">\(logoShapes)</svg>
        """
    }
}

/// One SVG as a template image, decoded once. `NSImage` keeps the vector, so a mark stays sharp at every size.
@MainActor private enum StatsVectorImage {
    private static var decoded: [String: NSImage] = [:]

    static func image(_ svg: String) -> NSImage? {
        if let known = decoded[svg] { return known }
        guard let image = NSImage(data: Data(svg.utf8)) else { return nil }
        image.isTemplate = true
        decoded[svg] = image
        return image
    }
}

private struct StatsVectorMark: View {
    let svg: String
    let size: CGFloat
    /// Drawn only if the SVG cannot be decoded. Never `terminal`: that is a command line's symbol, not an agent's (BL4).
    let fallback: String

    var body: some View {
        Group {
            if let image = StatsVectorImage.image(svg) {
                Image(nsImage: image).renderingMode(.template).resizable().interpolation(.high)
            } else {
                Image(systemName: fallback).resizable().scaledToFit()
            }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// A rail or row mark in the current foreground colour.
struct StatsGlyphView: View {
    let glyph: StatsGlyph
    var size: CGFloat = 16

    var body: some View { StatsVectorMark(svg: glyph.svg, size: size, fallback: glyph == .warning ? "exclamationmark.triangle" : "circle.dashed") }
}

/// A tool's mark in its accent colour (`AgentTool.logoInk`). `tinted: false` draws in the surrounding foreground instead,
/// for a mark sitting on the tool's own fill (a popover session bar), where its accent colour would vanish.
struct ToolLogo: View {
    let tool: AgentTool
    var size: CGFloat = 16
    var tinted = true
    /// Draws the tool's geometric mark. The default is `StatsPagesSwitch.replacesAgentGlyph`; `false` draws the `>_` glyph.
    var brand = StatsPagesSwitch.replacesAgentGlyph

    var body: some View {
        if !brand {
            if tinted {
                StatsGlyphView(glyph: .agents, size: size).foregroundStyle(tool.tone.mark)
            } else {
                StatsGlyphView(glyph: .agents, size: size)
            }
        } else if tinted {
            StatsVectorMark(svg: tool.logoSVG, size: size, fallback: "circle.dashed").foregroundStyle(tool.logoInk)
        } else {
            StatsVectorMark(svg: tool.logoSVG, size: size, fallback: "circle.dashed")
        }
    }
}
