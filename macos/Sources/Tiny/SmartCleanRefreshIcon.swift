import SwiftUI

/// The TinySift app icon as vectors (SC-U10, SC-M03): the squircle
/// in its own blue gradient, the white mark turned −45°, and the mark's small rounded square as a shape of its own, so it can move while
/// the big mark stays still (ledger SR-15). Under it, the landing page's soft blue glow (SR-14), which breathes out and in while the
/// square moves (SR-16). Its colours are the icon's, not the theme's. Decorative: the hero's title says what it is.
struct SmartCleanRefreshIcon: View {
    /// How the square and the glow move: still, the pace of a running scan, or the slower pace of a page waiting for one.
    enum Pace {
        case still
        case running
        case waiting

        /// One wiggle of the square (the mock's `wiggle`: 0.9 s running, 1.5× slower on Idle) and one breath of the glow (3 s, 4.5 s).
        var wiggle: Double { self == .waiting ? 1.35 : 0.9 }
        var breath: Double { self == .waiting ? 4.5 : 3 }
    }

    /// The icon's side in points: 134 on Idle, 109 inside the scan's ring.
    let size: CGFloat
    /// The caller passes `.still` under Reduce Motion, in a hidden window, in a snapshot and once the scan has ended.
    var pace: Pace = .still

    /// The squircle's gradient, top to bottom (`#4FA3FF` to `#1A5CF5`), and the mark's white.
    static let top = Color(hex: 0x4FA3FF)
    static let bottom = Color(hex: 0x1A5CF5)
    static let mark = Color.white

    var body: some View {
        let moving = pace != .still
        ZStack {
            SmartCleanIconGlow(size: size, breathes: moving, period: pace.breath)
            SmartCleanIconSquircle().fill(LinearGradient(colors: [Self.top, Self.bottom], startPoint: .top, endPoint: .bottom))
            SmartCleanIconMark(part: .body).fill(Self.mark)
            KeyframeAnimator(initialValue: Double.zero, repeating: moving) { phase in
                // The mock's `wiggle`: −5° at rest of the loop, +5° and 12 units up at its middle, ease-in-out both ways.
                let swing = moving ? phase : 0.5
                SmartCleanIconMark(part: .square).fill(Self.mark)
                    .rotationEffect(.degrees(moving ? Self.tilt * (2 * swing - 1) : 0), anchor: SmartCleanIconMark.squareCentre)
                    .offset(y: moving ? -Self.lift * swing * size / SmartCleanIconMark.units : 0)
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(1, duration: pace.wiggle / 2, timingCurve: .easeInOut)
                    LinearKeyframe(0, duration: pace.wiggle / 2, timingCurve: .easeInOut)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// The square's swing either side of upright, in degrees, and its lift at the top of the swing, in the mark's units (~1 pt).
    private static let tilt: Double = 5
    private static let lift: CGFloat = 12
}

/// The landing page's glow under the icon (`closing-band.module.css` `.icon`: `drop-shadow(0 22px 40px` the data blue at 40 %`)`): the
/// shadow of a squircle that sits exactly under the icon, so only the shadow shows. Breathing changes only this layer's opacity (30 % to
/// 48 % of the blue), never the shadow's radius, so the blur is not redrawn at a new size each frame.
private struct SmartCleanIconGlow: View {
    let size: CGFloat
    let breathes: Bool
    let period: Double

    var body: some View {
        KeyframeAnimator(initialValue: Double.zero, repeating: breathes) { phase in
            SmartCleanIconSquircle().fill(Theme.Look.data)
                .frame(width: size, height: size)
                .shadow(color: Theme.Look.data.opacity(Self.high), radius: Self.blur, y: Self.drop)
                .opacity((Self.low + (Self.high - Self.low) * (breathes ? phase : Self.rest)) / Self.high)
        } keyframes: { _ in
            KeyframeTrack {
                LinearKeyframe(1, duration: period / 2, timingCurve: .easeInOut)
                LinearKeyframe(0, duration: period / 2, timingCurve: .easeInOut)
            }
        }
        .allowsHitTesting(false)
    }

    /// CSS's 40 px blur is a SwiftUI shadow radius of 20; the glow sits 22 pt low. Still, it rests at the landing page's 40 %.
    private static let blur: CGFloat = 20
    private static let drop: CGFloat = 22
    private static let low = 0.3
    private static let high = 0.48
    private static let rest = (0.4 - low) / (high - low)
}

/// The icon's squircle: `icon.svg`'s path, whose view box runs from 100 to 924 on both axes.
struct SmartCleanIconSquircle: Shape {
    private static let origin: CGFloat = 100
    private static let span: CGFloat = 824

    func path(in rect: CGRect) -> Path {
        let scale = rect.width / Self.span
        let point = { (x: CGFloat, y: CGFloat) in
            CGPoint(x: rect.minX + (x - Self.origin) * scale, y: rect.minY + (y - Self.origin) * scale)
        }
        var path = Path()
        path.move(to: point(640.59, 100))
        path.addCurve(to: point(806.92, 113.89), control1: point(722.19, 100), control2: point(763, 104.10))
        path.addCurve(to: point(910.11, 217.08), control1: point(854.88, 131.34), control2: point(892.66, 169.12))
        path.addCurve(to: point(924, 383.41), control1: point(919.90, 261), control2: point(924, 301.81))
        path.addLine(to: point(924, 640.59))
        path.addCurve(to: point(910.11, 806.92), control1: point(924, 722.19), control2: point(919.90, 763))
        path.addCurve(to: point(806.92, 910.11), control1: point(892.66, 854.88), control2: point(854.88, 892.66))
        path.addCurve(to: point(640.59, 924), control1: point(763, 919.90), control2: point(722.19, 924))
        path.addLine(to: point(383.41, 924))
        path.addCurve(to: point(217.08, 910.11), control1: point(301.81, 924), control2: point(261, 919.90))
        path.addCurve(to: point(113.89, 806.92), control1: point(169.12, 892.66), control2: point(131.34, 854.88))
        path.addCurve(to: point(100, 640.59), control1: point(104.10, 763), control2: point(100, 722.19))
        path.addLine(to: point(100, 383.41))
        path.addCurve(to: point(113.89, 217.08), control1: point(100, 301.81), control2: point(104.10, 261))
        path.addCurve(to: point(217.08, 113.89), control1: point(131.34, 169.12), control2: point(169.12, 131.34))
        path.addCurve(to: point(383.41, 100), control1: point(261, 104.10), control2: point(301.81, 100))
        path.closeSubpath()
        return path
    }
}

/// The white mark: drawn in its own 1024-unit box, which `icon.svg` scales onto the whole icon, and turned −45° about its centre.
struct SmartCleanIconMark: Shape {
    enum Part {
        /// The stepped body.
        case body
        /// The small rounded square at its top right, the part that moves.
        case square
    }

    let part: Part

    /// The mark's box: 1024 units to the icon's side.
    static let units: CGFloat = 1024
    /// The small square's centre once turned, as a point of the icon's frame: (680, 346) turned −45° about (512, 512).
    static let squareCentre = UnitPoint(x: 513.4 / 1024, y: 275.8 / 1024)
    private static let turn = -CGFloat.pi / 4
    private static let square = CGRect(x: 606, y: 272, width: 148, height: 148)
    private static let squareRadius: CGFloat = 43

    func path(in rect: CGRect) -> Path {
        let centre = Self.units / 2
        let transform = CGAffineTransform(translationX: -centre, y: -centre)
            .concatenating(CGAffineTransform(rotationAngle: Self.turn))
            .concatenating(CGAffineTransform(translationX: centre, y: centre))
            .concatenating(CGAffineTransform(scaleX: rect.width / Self.units, y: rect.height / Self.units))
            .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY))
        return (part == .body ? Self.stepped : Path(roundedRect: Self.square, cornerRadius: Self.squareRadius, style: .circular))
            .applying(transform)
    }

    /// `M354 280H464Q530 280 530 346V424Q530 494 600 494H684Q750 494 750 560V674Q750 744 680 744H354Q280 744 280 670V354Q280 280 354 280Z`
    private static var stepped: Path {
        var path = Path()
        path.move(to: CGPoint(x: 354, y: 280))
        path.addLine(to: CGPoint(x: 464, y: 280))
        path.addQuadCurve(to: CGPoint(x: 530, y: 346), control: CGPoint(x: 530, y: 280))
        path.addLine(to: CGPoint(x: 530, y: 424))
        path.addQuadCurve(to: CGPoint(x: 600, y: 494), control: CGPoint(x: 530, y: 494))
        path.addLine(to: CGPoint(x: 684, y: 494))
        path.addQuadCurve(to: CGPoint(x: 750, y: 560), control: CGPoint(x: 750, y: 494))
        path.addLine(to: CGPoint(x: 750, y: 674))
        path.addQuadCurve(to: CGPoint(x: 680, y: 744), control: CGPoint(x: 750, y: 744))
        path.addLine(to: CGPoint(x: 354, y: 744))
        path.addQuadCurve(to: CGPoint(x: 280, y: 670), control: CGPoint(x: 280, y: 744))
        path.addLine(to: CGPoint(x: 280, y: 354))
        path.addQuadCurve(to: CGPoint(x: 354, y: 280), control: CGPoint(x: 280, y: 280))
        path.closeSubpath()
        return path
    }
}
