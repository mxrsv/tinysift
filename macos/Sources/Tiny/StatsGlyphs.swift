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
        // The ChatGPT mark (LobeHub `openai.svg`); third-party artwork, see open-source spec OS6.
        case .codex: #"<path d="M9.205 8.658v-2.26c0-.19.072-.333.238-.428l4.543-2.616c.619-.357 1.356-.523 2.117-.523 2.854 0 4.662 2.212 4.662 4.566 0 .167 0 .357-.024.547l-4.71-2.759a.797.797 0 00-.856 0l-5.97 3.473zm10.609 8.8V12.06c0-.333-.143-.57-.429-.737l-5.97-3.473 1.95-1.118a.433.433 0 01.476 0l4.543 2.617c1.309.76 2.189 2.378 2.189 3.948 0 1.808-1.07 3.473-2.76 4.163zM7.802 12.703l-1.95-1.142c-.167-.095-.239-.238-.239-.428V5.899c0-2.545 1.95-4.472 4.591-4.472 1 0 1.927.333 2.712.928L8.23 5.067c-.285.166-.428.404-.428.737v6.898zM12 15.128l-2.795-1.57v-3.33L12 8.658l2.795 1.57v3.33L12 15.128zm1.796 7.23c-1 0-1.927-.332-2.712-.927l4.686-2.712c.285-.166.428-.404.428-.737v-6.898l1.974 1.142c.167.095.238.238.238.428v5.233c0 2.545-1.974 4.472-4.614 4.472zm-5.637-5.303l-4.544-2.617c-1.308-.761-2.188-2.378-2.188-3.948A4.482 4.482 0 014.21 6.327v5.423c0 .333.143.571.428.738l5.947 3.449-1.95 1.118a.432.432 0 01-.476 0zm-.262 3.9c-2.688 0-4.662-2.021-4.662-4.519 0-.19.024-.38.047-.57l4.686 2.71c.286.167.571.167.856 0l5.97-3.448v2.26c0 .19-.07.333-.237.428l-4.543 2.616c-.619.357-1.356.523-2.117.523zm5.899 2.83a5.947 5.947 0 005.827-4.756C22.287 18.339 24 15.84 24 13.296c0-1.665-.713-3.282-1.998-4.448.119-.5.19-.999.19-1.498 0-3.401-2.759-5.947-5.946-5.947-.642 0-1.26.095-1.88.31A5.962 5.962 0 0010.205 0a5.947 5.947 0 00-5.827 4.757C1.713 5.447 0 7.945 0 10.49c0 1.666.713 3.283 1.998 4.448-.119.5-.19 1-.19 1.499 0 3.401 2.759 5.946 5.946 5.946.642 0 1.26-.095 1.88-.309a5.96 5.96 0 004.162 1.713z"/>"#
        case .antigravity: #"<path d="M5 18.5L12 5L19 18.5" fill="none" stroke="black" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/><circle cx="12" cy="16.5" r="2"/>"#
        // The OpenCode mark: its frame with the lower half filled; third-party artwork, see open-source
        // spec OS6. Never the typed `>_` it replaced (owner rulebook: no ASCII stand-ins for a logo).
        case .openCode: #"<path opacity="0.4" d="M16 10H8V18H16Z"/><path fill-rule="evenodd" d="M20 22H4V2H20V22ZM16 6H8V18H16V6Z"/>"#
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
        } else if let icon = InstalledAgentIcon.image(for: tool) {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size).accessibilityHidden(true)
        } else if tinted {
            StatsVectorMark(svg: tool.logoSVG, size: size, fallback: "circle.dashed").foregroundStyle(tool.logoInk)
        } else {
            StatsVectorMark(svg: tool.logoSVG, size: size, fallback: "circle.dashed")
        }
    }
}

/// The tool's real logo, read at run time from its desktop app when one is installed on this Mac, as Finder shows it. The
/// repository ships no third-party artwork (open-source spec OS6); without the app the original geometric mark stays.
@MainActor enum InstalledAgentIcon {
    private static var cache: [AgentTool: NSImage?] = [:]

    static func bundleIDs(for tool: AgentTool) -> [String] {
        switch tool {
        case .claudeCode: ["com.anthropic.claudefordesktop"]
        case .codex: ["com.openai.codex", "com.openai.chat"]
        case .antigravity: ["com.google.antigravity"]
        case .openCode: []
        }
    }

    static func image(for tool: AgentTool) -> NSImage? {
        if let known = cache[tool] { return known }
        let found = bundleIDs(for: tool).lazy
            .compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            .first
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
        cache[tool] = found
        return found
    }
}
