import SwiftUI

/// A checkbox's state: ticked, partly ticked, not ticked, or drawn dim and inert.
enum CleanCheck: Equatable, Sendable {
    case off, on, mixed
    case disabled
}

/// A checkbox that is its own control with its own target: the row around it opens, this ticks. The Review sheet's items use it
/// (RV2). `.disabled` draws the box dim and inert (nothing to tick yet).
struct CleanCheckbox: View {
    let state: CleanCheck
    /// The thing it ticks: "Select JavaScript project folders".
    let label: String
    let action: () -> Void

    private static let slot: CGFloat = 22

    private var value: String {
        switch state {
        case .on: "ticked"
        case .mixed: "partly ticked"
        case .off, .disabled: "not ticked"
        }
    }

    var body: some View {
        let enabled = state != .disabled
        glyph(enabled: enabled)
    }

    @ViewBuilder private func glyph(enabled: Bool) -> some View {
        let face = tickFace(enabled: enabled)
        let slotted = face.frame(width: Self.slot)
        if enabled {
            // Focus, Return and Space, the hand and VoiceOver all come from `statsActivatable` (no ring, a tint on keyboard focus).
            slotted.accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityValue(value)
                .statsActivatable(cornerRadius: 5, action: action)
        } else {
            slotted.accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityValue("unavailable")
        }
    }

    /// The glyph: the new look's tick box, dimmed as a locked tick.
    @ViewBuilder private func tickFace(enabled: Bool) -> some View {
        LookTickBox(mark: state == .on ? .on : state == .mixed ? .mixed : .off)
            .opacity(enabled ? 1 : SmartCleanRefreshTableLayout.lockedOpacity)
            .frame(width: ListMetrics.check, height: ListMetrics.check)
    }

    /// The column a checkbox holds, so rows without one line up with rows that have one.
    static var width: CGFloat { slot }
}

/// Text that acts: Select all, Select none. A hover tints it, and so does keyboard focus; never a ring.
struct CleanTextButton: View {
    let title: String
    var accessibilityName: String?
    let action: () -> Void

    @ViewBuilder var body: some View {
        // The quiet button of the new look, drawn with its tokens (`LookButton`'s face): `quiet` fill, `border` edge, `ink` text.
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        Text(title).font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink).lineLimit(1)
            .padding(.horizontal, Theme.Space.s3).frame(height: Theme.LookSize.control)
            .background(Theme.Look.quiet, in: shape)
            .overlay(shape.strokeBorder(Theme.Look.border))
            .accessibilityElement(children: .ignore).accessibilityLabel(accessibilityName ?? title)
            .statsActivatable(cornerRadius: Theme.Radius.control, action: action)
    }
}
