import Foundation
import Observation

/// Keeps a clean run on the round button from its first step until the button has checked (RD3, RD5). The screen shows
/// `clean.runMeter` while `active`; this decides how long that lasts: a run the engine finished in 0.1 s still fills for about 1.2 s,
/// then the check draws, then `finished` runs (Smart Clean swaps to its freed screen, a card screen just lets the button rest).
/// A run that threw, or one that removed nothing, leaves nothing to celebrate and ends at once; when it left a cause to name (RM2),
/// `finished` still runs at once, so the done view can say why.
@MainActor @Observable
final class CleanRunDock {
    /// The check draws, then the button holds it before `finished`.
    static let checkDuration: Duration = .milliseconds(450)
    static let hold: Duration = .milliseconds(350)

    /// The round button shows the run: it began and has not yet checked and rested.
    private(set) var active = false
    /// The level has filled where the run ended and the check is drawing.
    private(set) var checked = false
    private var task: Task<Void, Never>?

    /// `clean.phase` changed from `old` to `new`.
    func phaseChanged(clean: CleanState, from old: CleanState.Phase, to new: CleanState.Phase,
                      finished: @escaping @MainActor () -> Void = {}) {
        if new == .executing {
            task?.cancel()
            active = true
            checked = false
            return
        }
        guard old == .executing else { return }
        guard let meter = clean.runMeter, meter.settlement != nil, meter.fraction > 0 else {
            reset()
            if clean.runMeter?.settlement != nil, clean.report?.results.contains(where: { $0.cause != nil }) == true { finished() }
            return
        }
        task = Task {
            try? await Task.sleep(for: .seconds(meter.settleDelay(at: .now)))
            guard !Task.isCancelled else { return }
            checked = true
            try? await Task.sleep(for: Self.checkDuration + Self.hold)
            guard !Task.isCancelled else { return }
            finished()
            reset()
        }
    }

    /// The screen appeared while a run is going (the person came back to it): the button shows that run from where it is.
    func resume(clean: CleanState) {
        if clean.phase == .executing, clean.runMeter != nil { active = true }
    }

    func reset() {
        task?.cancel()
        active = false
        checked = false
    }
}
