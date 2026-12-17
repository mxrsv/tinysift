import SwiftUI

// The floating notice (LV-L4; plan task 07, BM4; owner batch items 24 and 32). Look v2 mock
// Large Files `view=moved`: `.lgtoast`, a notice
// that floats over the page's foot, centred, and never moves the list under it. One block for every region: Large Files' moved and
// problem lines, Smart Clean's run, error and consent notices, and `ActionToast` in look v2.
//
// Public API
//   LookFloatingNotice(mark:title:detail:actions:wraps:announces:dismiss:)
//                                      the notice: a mark (a state icon, a spinner or none), one line and an optional quiet second
//                                      line, quiet buttons, and a close button
//   LookNoticeAction(title:enabled:help:action:)
//                                      one quiet button in it (`Undo`, `Empty Trash`, `Stop`, `Scan Again`), with an optional tooltip
//   LookFloatingNotice.clearance       the room a scrolling list leaves at its foot while a notice shows, so its last row can scroll out
//                                      from under it (mock `.lgtm`)
//   View.lookFloatingNotice(_:)        floats a notice over the view's foot; nothing in the view moves when it comes or goes
//
// Surface: `floating(.notice)`, `field` with a faint edge in Default, glass on Liquid Glass (LV-G2, menus and what floats), and the
// floating shadow (none on glass). Its buttons are the content's quiet face, never glass.

struct LookNoticeAction: Identifiable {
    let title: String
    var enabled = true
    /// What the button does beyond its title (Undo of a tab close: which profile the tab opens in).
    var help: String?
    let action: () -> Void

    var id: String { title }
}

struct LookFloatingNotice: View {
    /// What leads the line: nothing, a spinner for work still running, or a state icon in its colour. `info` is neutral: blue is the
    /// action only (LV-C3).
    enum Mark: Equatable { case none, running, ok, info, warning, critical, unknown }

    let mark: Mark
    let title: String
    var detail: String?
    var actions: [LookNoticeAction] = []
    /// A long line wraps instead of truncating (`ActionToast`'s outcomes, which must be read whole).
    var wraps = false
    /// Posts the line to VoiceOver when it appears; a caller that posts its own sets it off.
    var announces = true
    var dismiss: (() -> Void)?

    static let height = LookToolbarLayout.control + 2 * Theme.Space.s2
    static let clearance = height + 2 * Theme.Space.s5

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            lead
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.scaled(.label)).foregroundStyle(Theme.Look.ink).textSelection(.enabled)
                if let detail { Text(detail).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
            }
            .lineLimit(wraps ? nil : 1)
            .fixedSize(horizontal: false, vertical: wraps)
            // A line cut short is still reachable whole, on hover and to VoiceOver.
            .help([title, detail].compactMap { $0 }.joined(separator: "\n"))
            .accessibilityElement(children: .combine)
            ForEach(actions) { item in
                LookButton(title: item.title, height: LookToolbarLayout.control, action: item.action).disabled(!item.enabled).fixedSize()
                    .help(item.help ?? "")
            }
            if let dismiss {
                LookIconButton(symbol: "xmark", label: "Dismiss", height: LookToolbarLayout.control, action: dismiss).help("Dismiss")
            }
        }
        .padding(.vertical, Theme.Space.s2).padding(.leading, Theme.Space.s4).padding(.trailing, Theme.Space.s2)
        .frame(minHeight: Self.height)
        .lookSurface(.floating(.notice), in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
        .lookCastShadow(radius: LookFloating.shadowRadius, y: LookFloating.shadowOffset)
        .accessibilityElement(children: .contain)
        .task(id: title) {
            guard announces else { return }
            AccessibilityNotification.Announcement([title, detail].compactMap { $0 }.joined(separator: ". ")).post()
        }
    }

    @ViewBuilder private var lead: some View {
        switch mark {
        case .none: EmptyView()
        case .running: ProgressView().controlSize(.small).accessibilityHidden(true)
        default:
            Image(systemName: mark.symbol).font(.icon(.medium, .value)).foregroundStyle(mark.color).accessibilityLabel(mark.spoken)
        }
    }
}

extension LookFloatingNotice.Mark {
    /// The mock's icon table (`page=icons`): `okc`, `info`, `warn`, `crit`; a warning and a critical notice take the app's severity
    /// symbols (DESIGN.md, App colour: the line triangle and the filled octagon).
    var symbol: String {
        switch self {
        case .none, .running: ""
        case .ok: "checkmark.circle"
        case .info: "info.circle"
        case .warning: Severity.warning.symbol
        case .critical: Severity.critical.symbol
        case .unknown: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .none, .running, .info: Theme.Look.ink2
        case .ok: Theme.Look.ok
        case .warning, .unknown: Theme.Look.warning
        case .critical: Theme.Look.critical
        }
    }

    var spoken: String {
        switch self {
        case .none, .running: ""
        case .ok: "Done"
        case .info: "Information"
        case .warning: "Warning"
        case .critical: "Problem"
        case .unknown: "Unknown outcome"
        }
    }
}

extension View {
    /// Floats `notice` over the view's foot, centred, `s5` from its edges; it shifts nothing in the view (LV-L4). A scrolling list
    /// under it adds `LookFloatingNotice.clearance` at its foot while the notice shows.
    func lookFloatingNotice<Notice: View>(@ViewBuilder _ notice: () -> Notice) -> some View {
        overlay(alignment: .bottom) {
            notice()
                .padding(.horizontal, Theme.Space.s5).padding(.bottom, Theme.Space.s5)
                .modifier(LookFloatingNoticeTransition())
        }
    }
}

/// The notice's entrance: it fades in rising `Theme.Motion.distance` from the foot; under Reduce Motion it only fades.
private struct LookFloatingNoticeTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(.footRise(reduceMotion: reduceMotion))
    }
}
