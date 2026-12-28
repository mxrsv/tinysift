import SwiftUI

// Smart Clean's broom, drawn as a vector `Shape` (LV-I3, A4; task 06b).
// A custom SF Symbol would need Xcode's `actool`, which the build does not have (task 06a, settled 2026-11-21), so the broom is paths
// stroked at the weight of the text beside it.
// The paths use a 24-unit box, stroked and never filled.
// `AppState.Screen.glyph` decides where it replaces the SF Symbol fallback.

/// `broom-a-sift.svg` in a 24-unit box scaled to its rect.
struct BroomShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: .init(x: 20.7, y: 3.3)); p.addLine(to: .init(x: 14.8, y: 9.2))
        p.move(to: .init(x: 11.4, y: 7.9))
        p.addQuadCurve(to: .init(x: 14, y: 8.4), control: .init(x: 12.8, y: 7.2))
        p.addLine(to: .init(x: 15.6, y: 10))
        p.addQuadCurve(to: .init(x: 16.1, y: 12.6), control: .init(x: 16.8, y: 11.2))
        p.addLine(to: .init(x: 13.1, y: 19.5))
        p.addQuadCurve(to: .init(x: 11.3, y: 19.8), control: .init(x: 12.4, y: 20.9))
        p.addLine(to: .init(x: 4.2, y: 12.7))
        p.addQuadCurve(to: .init(x: 4.5, y: 10.9), control: .init(x: 3.1, y: 11.6))
        p.closeSubpath()
        p.move(to: .init(x: 9.5, y: 8.7)); p.addLine(to: .init(x: 15.3, y: 14.5))
        p.move(to: .init(x: 18.6, y: 17.4))
        p.addQuadCurve(to: .init(x: 19.8, y: 17.4), control: .init(x: 19.2, y: 16.8))
        p.addLine(to: .init(x: 20.7, y: 18.3))
        p.addQuadCurve(to: .init(x: 20.7, y: 19.5), control: .init(x: 21.3, y: 18.9))
        p.addLine(to: .init(x: 19.8, y: 20.4))
        p.addQuadCurve(to: .init(x: 18.6, y: 20.4), control: .init(x: 19.2, y: 21))
        p.addLine(to: .init(x: 17.7, y: 19.5))
        p.addQuadCurve(to: .init(x: 17.7, y: 18.3), control: .init(x: 17.1, y: 18.9))
        p.closeSubpath()
        return p.applying(CGAffineTransform(scaleX: rect.width / Self.unit, y: rect.height / Self.unit).translatedBy(x: rect.minX, y: rect.minY))
    }

    /// The side of the SVG's box.
    static let unit: CGFloat = 24
}

/// The broom where `Image(systemName:)` with `.font(.icon(token, weight:))` would draw a symbol: the point size is the token's drawn
/// size, the box is `box` times that, and the stroke is the weight's share of the point size, round caps and joins. The colour is the
/// surrounding `foregroundStyle`, like a symbol's.
struct BroomGlyph: View {
    let point: CGFloat
    let weight: Font.Weight

    /// Sized like `.icon(token, weight:)`; `scale` as on an enlarged board tile.
    init(icon: TypeScale.Icon, weight: Font.Weight = .regular, by scale: CGFloat = 1) {
        self.init(point: icon.rawValue * TypeScale.factor * scale, weight: weight)
    }

    /// Sized like a symbol that inherits the font of the text step beside it (a sidebar row), at that text's weight.
    init(text step: TypeScale.Step, weight: Font.Weight = .regular) {
        self.init(point: step.rawValue * TypeScale.factor, weight: weight)
    }

    /// Sized to a frame, as `Font.fitted` sizes a symbol: the mark inside a hub's ring, `point` the ring's own share.
    init(fitted point: CGFloat, weight: Font.Weight) {
        self.init(point: point, weight: weight)
    }

    private init(point: CGFloat, weight: Font.Weight) {
        self.point = point
        self.weight = weight
    }

    /// The box's side in points of the symbol size: SF Symbols' own image box is 1.10 to 1.24 times it (`circle` 1.17), so the ink
    /// spans about the point size, as `circle` does.
    static let box: CGFloat = 1.2

    /// SF Symbols' stroke at a weight as a share of the point size, measured on `minus` at 400 pt (spike, 2026-11-21).
    static func strokeRatio(_ weight: Font.Weight) -> CGFloat {
        switch weight {
        case .ultraLight: 0.0225
        case .thin: 0.045
        case .light: 0.0675
        case .medium: 0.11
        case .semibold: 0.125
        case .bold: 0.1475
        case .heavy: 0.175
        case .black: 0.2075
        default: 0.0875 // regular
        }
    }

    /// The stroke width at this size and weight.
    var lineWidth: CGFloat { point * Self.strokeRatio(weight) }

    var body: some View {
        BroomShape()
            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .frame(width: point * Self.box, height: point * Self.box)
            // Decorative like the symbols beside it: the row or card carries the name.
            .accessibilityHidden(true)
    }
}
