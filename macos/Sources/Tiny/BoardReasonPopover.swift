import SwiftUI

// A failed or unavailable tile's reason popover (spec 2026-12-13-widget-board, D150, D151; render "TinySift — Board — Scan Failed"), under
// the tile with the board not dimmed (D27). `BoardReason` (logic) says what it shows.
//
// Public API
//   BoardReasonPopoverView(reason:actions:)   the tile's glyph and name with the round close, the sentence, a held retry's reason, then
//                                             Review Last Scan and the blue Scan Again or Try Again at the trailing edge

struct BoardReasonPopoverView: View {
    struct Actions {
        var close: () -> Void = {}
        var retry: (BoardReason.Retry) -> Void = { _ in }
        var reviewLastScan: () -> Void = {}
    }

    let reason: BoardReason
    var actions = Actions()

    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.Popover.gap) {
            header
            // The state's own words; a long message wraps and never cuts.
            Text(reason.sentence).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            // A held retry says why in words above its button, as a held control does on its sheet (D152); it wraps, never cuts.
            if let held = reason.held, reason.retry != nil {
                Text(held).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
            }
            if reason.retry != nil || reason.reviewsLastScan {
                // At their own widths at the trailing edge, as the first-scan popover sets its pair; neither is the default key.
                HStack(spacing: Theme.Space.s2) {
                    if reason.reviewsLastScan {
                        BoardPopoverButton(title: BoardReason.reviewLastScan, filled: false) {
                            actions.close()
                            actions.reviewLastScan()
                        }
                    }
                    if let retry = reason.retry {
                        BoardPopoverButton(title: retry.title, filled: true) {
                            actions.close()
                            actions.retry(retry)
                        }
                        .disabled(reason.held != nil)
                        .accessibilityHint(reason.held ?? "")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(BoardLayout.Popover.inset)
        .frame(width: BoardLayout.Popover.width, alignment: .leading)
        .background(Theme.Look.Board.popover)
        .environment(\.colorScheme, .dark)
    }

    /// The tile's glyph at the popover's `.icon(.medium)` and its name at `lead` (D157), then the round close; no quiet `Scan failed`
    /// word, since the tile above says it (build line (2)).
    private var header: some View {
        HStack(spacing: Theme.Space.s2) {
            glyph.accessibilityHidden(true)
            Text(reason.title).font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Theme.Space.s2)
            Image(systemName: "xmark").font(.icon(.small)).foregroundStyle(Theme.Look.Board.label)
                .frame(width: BoardLayout.Popover.close, height: BoardLayout.Popover.close)
                .background(Theme.Look.Board.closeFill, in: Circle())
                .contentShape(Circle())
                .statsActivatable(cornerRadius: BoardLayout.Popover.close / 2, action: actions.close)
                .handCursor()
                .help("Close")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Close")
                .accessibilityAddTraits(.isButton)
        }
    }

    @ViewBuilder private var glyph: some View {
        switch reason.glyph {
        case .symbol(let name):
            Image(systemName: name).font(.icon(.medium)).foregroundStyle(Theme.Look.Board.label)
        case .tool(let tool):
            ToolLogo(tool: tool, size: TypeScale.Icon.medium.rawValue * TypeScale.factor)
        case .ring(let tone, let level):
            BoardRingGlyph(tone: tone, level: level).frame(width: BoardLayout.glyph, height: BoardLayout.glyph)
        case .broom:
            BroomGlyph(icon: .medium).foregroundStyle(Theme.Look.Board.label)
        case .app(let bundleID, let fallback):
            if let image = BoardAppIcon.image(bundleID) {
                Image(nsImage: image).resizable().interpolation(.high).frame(width: BoardLayout.glyph, height: BoardLayout.glyph)
            } else {
                Image(systemName: fallback).font(.icon(.medium)).foregroundStyle(Theme.Look.Board.label)
            }
        }
    }
}
