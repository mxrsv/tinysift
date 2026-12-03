import SwiftUI

/// One tool's account limits: its logo and name, then a row per window it reports, or the word `Unavailable` when its
/// limits could not be read. The filled part is what is left and the hatched part is what is used, so a thick bar never
/// reads as CPU.
struct LimitTile: View {
    let limit: AgentLimitTile
    /// Overview's tiles open `Limits`.
    var open: (() -> Void)?
    /// What the tile's buttons do. Without it the tile has none.
    var act: ((AgentLimitTile.Action) -> Void)?
    @State private var hovering = false

    var body: some View {
        let tile = VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                ToolLogo(tool: limit.tool, brand: true)
                Text(limit.tool.displayName).font(.scaled(.body, weight: .semibold)).foregroundStyle(Theme.text)
                // `Turn off` wherever the tap is in, figures or not: a tap still waiting for a reply, or whose reply this build
                // cannot read, must come out too.
                if let act, limit.removable {
                    Spacer(minLength: 0)
                    Button("Turn off") { act(.turnOff) }.buttonStyle(.handPlain).font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                }
            }
            .frame(height: 22).padding(.horizontal, 6).accessibilityHidden(open != nil)
            switch limit.content {
            case .windows(let windows):
                ForEach(windows) { LimitRow(window: $0, tool: limit.tool) }
            case .unavailable:
                Text("Unavailable").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2)
                    .padding(.horizontal, 6).padding(.vertical, Theme.Space.s1)
                    .accessibilityLabel(limit.spoken)
            case .waiting:
                Text("Waiting for \(limit.tool.displayName)'s next reply").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2)
                    .padding(.horizontal, 6).padding(.vertical, Theme.Space.s1)
            case .offer(let collapsed, let hidesHints):
                if let act { ClaudeLimitsOffer(collapsed: collapsed, hidesHints: hidesHints, act: act) }
            }
            if let note = limit.note {
                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6).padding(.vertical, Theme.Space.s1)
            }
        }
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .statsSurface()
        .overlay { if hovering, open != nil { RoundedRectangle(cornerRadius: Theme.Radius.group).fill(Theme.text.opacity(0.04)).allowsHitTesting(false) } }
        .onHover { hovering = $0 }
        if let open {
            tile.accessibilityElement(children: .ignore)
                .accessibilityLabel("Open \(limit.tool.displayName) limits. " + limit.spoken)
                .statsActivatable(cornerRadius: Theme.Radius.group, action: open)
        } else {
            tile
        }
    }
}

/// The one question TinySift asks before it touches Claude Code's settings. After `Not now` only the button stays. A user
/// with no status line is told that Claude Code hides its footer hints, `esc to interrupt` among them, once one is set.
struct ClaudeLimitsOffer: View {
    let collapsed: Bool
    let hidesHints: Bool
    let act: (AgentLimitTile.Action) -> Void

    /// The question, for the Agents page's look v2 tile too (`LookAgentsLimitTile`): one text, two skins.
    static func question(hidesHints: Bool) -> String {
        hidesHints
            ? "Show your 5-hour and weekly limits. TinySift adds a small status line to Claude Code and saves four numbers, never your chats. Claude Code then hides its footer hints, such as esc to interrupt, while a status line is set."
            : "Show your 5-hour and weekly limits. TinySift adds a small step to Claude Code's status line, keeps yours working, and saves four numbers, never your chats."
    }

    private var question: String { Self.question(hidesHints: hidesHints) }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            if !collapsed {
                Text(question).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Theme.Space.s2) {
                Button("Show Claude limits") { act(.turnOn) }.buttonStyle(PillButtonStyle(tone: .primary))
                if !collapsed { Button("Not now") { act(.notNow) }.buttonStyle(PillButtonStyle(tone: .secondary)) }
            }
        }
        .padding(.horizontal, 6).padding(.vertical, Theme.Space.s1)
    }
}

private struct LimitRow: View {
    let window: AgentLimitWindow
    let tool: AgentTool
    /// Room for "100% left" and "resets in 6d 23h".
    private static let labelWidth: CGFloat = 196
    /// Room for an age beside the reset time; every row of a tile shares its reading's age, so its bars still line up.
    private static let agedLabelWidth: CGFloat = 248
    private static let radius: CGFloat = 5

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(window.label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2)
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(window.percentText).font(.scaled(.title, weight: .semibold)).numerals().foregroundStyle(Theme.text)
                        Text("% left").font(.scaled(.body)).foregroundStyle(Theme.textMuted)
                    }
                    Text(window.resetLine).font(.scaled(.micro)).monospacedDigit().foregroundStyle(Theme.Look.ink2)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Theme.Selection.quiet, in: RoundedRectangle(cornerRadius: Self.radius))
                }
            }
            .lineLimit(1).frame(width: window.age == nil ? Self.labelWidth : Self.agedLabelWidth, alignment: .leading)
            LimitBar(leftShare: window.leftShare, tool: tool)
        }
        .padding(.horizontal, 6).padding(.vertical, Theme.Space.s1)
        .accessibilityElement(children: .ignore).accessibilityLabel(window.spoken(tool: tool))
    }
}

/// Tiles side by side at equal height, the same on Agents and Overview.
struct LimitTileRow: View {
    let limits: [AgentLimitTile]
    var open: (() -> Void)?
    var act: ((AgentLimitTile.Action) -> Void)?

    @Environment(\.statsCompact) private var compact

    var body: some View {
        let layout = compact ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.s2)) : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Space.s2))
        layout {
            ForEach(limits) { LimitTile(limit: $0, open: open, act: act) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
