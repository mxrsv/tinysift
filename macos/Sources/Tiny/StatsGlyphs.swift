import AppKit
import SwiftUI

extension AgentTool {
    /// Each tool's own logo, never a mark drawn here (owner, 2026-12-15): the monochrome vectors of the LobeHub icon set
    /// (`@lobehub/icons-static-svg` 1.107.0, MIT), on its 24×24 grid. Third-party artwork; the owner accepts the trademark risk
    /// (open-source spec OS8, extended to every tool on 2026-12-15).
    fileprivate var logoShapes: String {
        switch self {
        case .claudeCode: #"<path fill-rule="evenodd" clip-rule="evenodd" d="M20.998 10.949H24v3.102h-3v3.028h-1.487V20H18v-2.921h-1.487V20H15v-2.921H9V20H7.488v-2.921H6V20H4.487v-2.921H3V14.05H0V10.95h3V5h17.998v5.949zM6 10.949h1.488V8.102H6v2.847zm10.51 0H18V8.102h-1.49v2.847z"/>"#
        case .codex: #"<path fill-rule="evenodd" clip-rule="evenodd" d="M8.086.457a6.105 6.105 0 013.046-.415c1.333.153 2.521.72 3.564 1.7a.117.117 0 00.107.029c1.408-.346 2.762-.224 4.061.366l.063.03.154.076c1.357.703 2.33 1.77 2.918 3.198.278.679.418 1.388.421 2.126a5.655 5.655 0 01-.18 1.631.167.167 0 00.04.155 5.982 5.982 0 011.578 2.891c.385 1.901-.01 3.615-1.183 5.14l-.182.22a6.063 6.063 0 01-2.934 1.851.162.162 0 00-.108.102c-.255.736-.511 1.364-.987 1.992-1.199 1.582-2.962 2.462-4.948 2.451-1.583-.008-2.986-.587-4.21-1.736a.145.145 0 00-.14-.032c-.518.167-1.04.191-1.604.185a5.924 5.924 0 01-2.595-.622 6.058 6.058 0 01-2.146-1.781c-.203-.269-.404-.522-.551-.821a7.74 7.74 0 01-.495-1.283 6.11 6.11 0 01-.017-3.064.166.166 0 00.008-.074.115.115 0 00-.037-.064 5.958 5.958 0 01-1.38-2.202 5.196 5.196 0 01-.333-1.589 6.915 6.915 0 01.188-2.132c.45-1.484 1.309-2.648 2.577-3.493.282-.188.55-.334.802-.438.286-.12.573-.22.861-.304a.129.129 0 00.087-.087A6.016 6.016 0 015.635 2.31C6.315 1.464 7.132.846 8.086.457zm-.804 7.85a.848.848 0 00-1.473.842l1.694 2.965-1.688 2.848a.849.849 0 001.46.864l1.94-3.272a.849.849 0 00.007-.854l-1.94-3.393zm5.446 6.24a.849.849 0 000 1.695h4.848a.849.849 0 000-1.696h-4.848z"/>"#
        case .antigravity: #"<path d="M21.751 22.607c1.34 1.005 3.35.335 1.508-1.508C17.73 15.74 18.904 1 12.037 1 5.17 1 6.342 15.74.815 21.1c-2.01 2.009.167 2.511 1.507 1.506 5.192-3.517 4.857-9.714 9.715-9.714 4.857 0 4.522 6.197 9.714 9.715z"/>"#
        // OpenCode's frame with its lower half in a lighter fill, as the tool's own mark draws it.
        case .openCode: #"<path opacity="0.4" d="M16 10H8V18H16Z"/><path fill-rule="evenodd" d="M20 22H4V2H20V22ZM16 6H8V18H16V6Z"/>"#
        }
    }

    /// Where the logo comes from: the LobeHub icon's file name. A new tool names its own logo's source here, or it does not compile.
    var logoSource: String {
        switch self {
        case .claudeCode: "claudecode.svg"
        case .codex: "codex.svg"
        case .antigravity: "antigravity.svg"
        case .openCode: "opencode.svg"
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

/// A tool's mark in its accent colour (`AgentTool.logoInk`). `tinted: false` draws in the surrounding foreground instead,
/// for a mark sitting on the tool's own fill (a popover session bar), where its accent colour would vanish.
struct ToolLogo: View {
    let tool: AgentTool
    var size: CGFloat = 16
    var tinted = true

    var body: some View {
        if let icon = InstalledAgentIcon.image(for: tool) {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size).accessibilityHidden(true)
        } else if tinted {
            StatsVectorMark(svg: tool.logoSVG, size: size, fallback: "circle.dashed").foregroundStyle(tool.logoInk)
        } else {
            StatsVectorMark(svg: tool.logoSVG, size: size, fallback: "circle.dashed")
        }
    }
}

/// The tool's app icon, read at run time from its own desktop app when one is installed on this Mac, as Finder shows it; without
/// it the tool's logo (`logoSVG`) is drawn. Only the tool's own app counts: Claude's desktop app is not Claude Code, and ChatGPT's
/// is not Codex (owner, 2026-12-15: every agent shows its own logo).
@MainActor enum InstalledAgentIcon {
    private static var cache: [AgentTool: NSImage?] = [:]

    static func bundleIDs(for tool: AgentTool) -> [String] {
        switch tool {
        case .claudeCode: []
        case .codex: ["com.openai.codex"]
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
