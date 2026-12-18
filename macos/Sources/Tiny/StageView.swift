
import SwiftUI

/// The pool of light on the floor under the object, with its contact shadow at the centre.
private struct StageFloor: View {
    let contact: Bool
    @Environment(\.stageTone) private var tone
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        GeometryReader { proxy in
            ZStack {
                Rectangle().fill(EllipticalGradient(colors: [(tone?.tint ?? .white).opacity(dark ? 0.13 : 0.9), .clear],
                                                    endRadiusFraction: 0.5))
                if contact {
                    Rectangle().fill(EllipticalGradient(colors: [.black.opacity(dark ? 0.87 : StageTone.lightContactShadow), .clear], endRadiusFraction: 0.5))
                        .frame(width: proxy.size.width * 0.46, height: proxy.size.height * 0.44)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

private let stageRimColor = Theme.adaptive(dark: NSColor(white: 1, alpha: 0.44), light: NSColor(white: 1, alpha: 0.9))

extension View {
    /// Lays the floor pool under this object: centred on its bottom edge, `width` wide, drawn behind it. `contact: false`
    /// leaves out the contact shadow for an object that does not rest on the floor at its centre (the Apps arc).
    func stageFloor(width: CGFloat, height: CGFloat = 72, lift: CGFloat = 0, contact: Bool = true) -> some View {
        background(alignment: .bottom) {
            StageFloor(contact: contact).frame(width: width, height: height).offset(y: height / 2 - lift)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    /// The rim light: a bright edge on the top of `shape` that fades out by its middle.
    func stageRim<S: InsettableShape>(_ shape: S, lineWidth: CGFloat = 1.5) -> some View {
        overlay {
            shape.strokeBorder(LinearGradient(colors: [stageRimColor, .clear], startPoint: .top, endPoint: .center), lineWidth: lineWidth)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    /// Animates changes of `value` on a stage: `animation` normally, a `base` crossfade timing under reduced motion, and
    /// nothing while the window is hidden or a snapshot renders. A view that moves must also drop the movement itself
    /// under reduced motion; this only picks the timing.
    func stageAnimation<V: Equatable>(_ animation: Animation, value: V) -> some View {
        modifier(StageAnimation(animation: animation, value: value))
    }
}

private struct StageAnimation<V: Equatable>: ViewModifier {
    let animation: Animation
    let value: V
    @Environment(\.windowVisible) private var visible
    @Environment(\.playsEntryMotion) private var playsEntryMotion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(visible && playsEntryMotion ? (reduceMotion ? Theme.Motion.base : animation) : nil, value: value)
    }
}

private struct StageToneKey: EnvironmentKey { static let defaultValue: StageTone? = nil }

extension EnvironmentValues {
    /// The tone of the `Stage` a view sits on.
    var stageTone: StageTone? {
        get { self[StageToneKey.self] }
        set { self[StageToneKey.self] = newValue }
    }
}
