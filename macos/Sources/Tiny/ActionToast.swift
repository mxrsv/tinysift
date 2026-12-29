import SwiftUI

/// The outcome of an action (a Quit, a Copy PID, a Keep rule) as a toast floating at the foot of the page, over it rather than in its
/// layout: a running action shows its spinner until its notice replaces it. A notice leaves by itself after `ActionToast.lingers`
/// (a problem stays longer than a success), or at once from its close button; an unknown outcome leaves only from its close button,
/// because dismissing it is what clears the record of the action it speaks for (`ActionState.dismissNotice`). So does what a scheduled
/// Clean did, since nobody was there. It is the shared
/// floating notice (`LookFloatingNotice`, LV-L4, LV-C3): neutral, a state icon in its colour, no blue
/// wash.
struct ActionToast: View {
    let banner: ActionState.Banner
    let dismiss: () -> Void
    /// Opens the list a notice offers (`ActionNotice.offersItems`).
    var showItems: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // A short line hugs its text; a long one wraps at `maxWidth`.
        ViewThatFits(in: .horizontal) {
            notice.fixedSize()
            notice.fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: Self.maxWidth)
        .task(id: banner.announcement) {
            AccessibilityNotification.Announcement(banner.announcement).post()
            guard case .notice(let notice) = banner, let stay = Self.lingers(notice) else { return }
            try? await Task.sleep(for: stay)
            if !Task.isCancelled { withAnimation(reduceMotion ? nil : Theme.Motion.base) { dismiss() } }
        }
    }

    @ViewBuilder private var notice: some View {
        switch banner {
        case .running(let running):
            // The summary names an app or a process the app does not choose, so the title may cut; its own "…" says it runs.
            LookFloatingNotice(mark: .running, title: "\(running.summary)…", announces: false).mayCutOff()
        case .notice(let notice):
            LookFloatingNotice(mark: Self.mark(notice.tone), title: notice.text, actions: notice.offersItems ? [LookNoticeAction(title: InterruptedRuns.show, action: showItems)] : [], wraps: true, announces: false, dismiss: dismiss)
        }
    }

    private static func mark(_ tone: ActionNotice.Tone) -> LookFloatingNotice.Mark {
        switch tone {
        case .success: .ok
        case .info: .info
        case .warning: .warning
        case .failure: .critical
        case .unknown: .unknown
        }
    }

    /// How long a notice stays before leaving by itself: a warning or a failure stays twice as long, to be read. Nil for an unknown
    /// outcome, which stays until the person closes it: `ActionState` keeps it "until it is itself dismissed", and dismissing the notice
    /// of an action the app stopped in the middle of forgets that action for good. Nil too for a notice that waits for the person.
    static func lingers(_ notice: ActionNotice) -> Duration? {
        guard !notice.staysUntilDismissed else { return nil }
        return switch notice.tone {
        case .success, .info: shortLinger
        case .warning, .failure: longLinger
        case .unknown: nil
        }
    }

    static let shortLinger: Duration = .seconds(4)
    static let longLinger: Duration = .seconds(8)
    static let maxWidth: CGFloat = 520
}

extension ActionState.Banner {
    fileprivate var announcement: String {
        switch self {
        case .running(let running): "\(running.summary)…"
        case .notice(let notice): notice.text
        }
    }
}
