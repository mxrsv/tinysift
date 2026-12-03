import SwiftUI

/// Smart Clean's broom (LV-I3, A4; task 06b): no screen's glyph names
/// `sparkles` for Smart Clean or Clean, and the broom's stroke follows the weight like a symbol's.
@MainActor enum BroomGlyphTests {
    static func run() throws {
        try lookV2NamesNoSparklesForSmartClean()
        try theStrokeFollowsTheWeight()
        try theBroomFitsItsBox()
        print("PASS: 3 broom glyph checks (the broom for Smart Clean and Clean, stroke follows weight, paths stay in the box)")
    }

    private static func lookV2NamesNoSparklesForSmartClean() throws {
        for screen in AppState.Screen.allCases {
            let glyph = screen.glyph
            try check(glyph != .symbol("sparkles"), "\(screen.rawValue) names no sparkles")
            if AppState.Screen.cleanScreens.contains(screen) {
                try check(glyph == .broom, "\(screen.rawValue) is the broom")
            } else {
                try check(glyph == .symbol(screen.icon), "\(screen.rawValue) stays its SF Symbol")
            }
        }
        try check(AppState.Screen.cleanScreens == [.clean, .smartClean], "the old Clean screen and Smart Clean take the broom")
        try check(AppState.Screen.smartClean.glyph == .broom, "Smart Clean draws the broom")
    }

    private static func theStrokeFollowsTheWeight() throws {
        let weights: [Font.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]
        let ratios = weights.map(BroomGlyph.strokeRatio)
        try check(ratios == ratios.sorted() && Set(ratios).count == ratios.count, "a heavier weight strokes strictly thicker")
        try check(BroomGlyph.strokeRatio(.regular) == 0.0875 && BroomGlyph.strokeRatio(.semibold) == 0.125,
                  "regular and semibold take the ratios measured from SF Symbols")
        let medium = BroomGlyph(icon: .medium, weight: .regular)
        try check(abs(medium.point - TypeScale.Icon.medium.rawValue * TypeScale.factor) < 0.0001, "the point size is the icon token's drawn size")
        try check(abs(medium.lineWidth - medium.point * 0.0875) < 0.0001, "the stroke is the point size times the weight's ratio")
        try check(BroomGlyph(text: .body).point == TypeScale.Step.body.rawValue * TypeScale.factor, "a row's broom takes the text step's size")
    }

    private static func theBroomFitsItsBox() throws {
        let rect = CGRect(x: 0, y: 0, width: 24, height: 24)
        let bounds = BroomShape().path(in: rect).boundingRect
        try check(rect.contains(bounds), "the broom's paths stay inside the 24-unit box")
        let scaled = BroomShape().path(in: CGRect(x: 0, y: 0, width: 48, height: 48)).boundingRect
        try check(abs(scaled.width - bounds.width * 2) < 0.0001, "the paths scale with the rect")
    }
}
