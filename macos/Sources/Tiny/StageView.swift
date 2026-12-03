import SwiftUI

/// The waiting states' stage (W1–W3): one lit object centred in the
/// content area, then a title, one line of text, the actions and a muted caption. Spotlight lighting only: a beam from
/// above, a floor pool with a contact shadow under the object (`stageFloor`) and a rim light on its top edge
/// (`stageRim`). No glow or halo, and the light never animates. Children read the screen's tone from `\.stageTone`.
struct Stage<Content: View>: View {
    let tone: StageTone
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The beam reaches up past the header to the window's top edge, so it has no cut-off edge of its own. It is light, not a
            // surface: drawn over the header and the Storage tabs, it must let their clicks through.
            .background { StageBeam(tone: tone).padding(.top, -StageBeam.reach).allowsHitTesting(false).accessibilityHidden(true) }
            .environment(\.stageTone, tone)
            .accessibilityElement(children: .contain)
    }
}

/// Space on a stage: from the object to the title, and from the text to the actions.
enum StageSpacing {
    static let object: CGFloat = 34
    static let actions: CGFloat = 26
}

/// The title and its one line under the object.
struct StageCopy: View {
    let title: String
    var text: String?

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.scaled(.title, weight: .semibold)).tracking(-0.4)
                .fixedSize(horizontal: false, vertical: true)
            if let text {
                Text(text).font(.scaled(.body)).foregroundStyle(Theme.textSecondary).lineSpacing(3)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: 460)
    }
}

/// A kept reassurance line: one muted caption under the actions (spec, question 4).
struct StageCaption: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(Theme.caption).foregroundStyle(Theme.textMuted).frame(maxWidth: 460).padding(.top, 14)
    }
}

/// The beam: a wedge of faint tinted light from a point above the stage, fading out before the lower third.
private struct StageBeam: View {
    let tone: StageTone
    @Environment(\.colorScheme) private var scheme
    /// How far above the stage's top edge the beam is drawn: past the header and the window's top padding.
    static let reach: CGFloat = 120
    /// How far above its drawn top the beam starts.
    private static let source: CGFloat = 140

    var body: some View {
        let light = tone.tint.opacity(scheme == .dark ? 0.10 : 0.85)
        GeometryReader { proxy in
            Rectangle()
                .fill(AngularGradient(stops: [.init(color: .clear, location: 0), .init(color: light, location: 0.2),
                                              .init(color: light, location: 0.8), .init(color: .clear, location: 1)],
                                      center: UnitPoint(x: 0.5, y: -Self.source / max(proxy.size.height, 1)),
                                      startAngle: .degrees(90) - tone.beam, endAngle: .degrees(90) + tone.beam))
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.28),
                                             .init(color: .black.opacity(0.44), location: 0.5), .init(color: .clear, location: 0.72)],
                                     startPoint: .top, endPoint: .bottom))
        }
    }
}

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
