import SwiftUI

// A symbol that is an SF Symbol or Smart Clean's broom (LV-I3; task
// 06b). A place that took a symbol name takes a `Glyph` instead, so the broom needs no special-cased string. Every other symbol stays
// an SF Symbol.

/// What draws in a symbol's place.
enum Glyph: Equatable, Sendable {
    case symbol(String)
    /// Smart Clean's broom (`BroomGlyph`).
    case broom
}

/// A `Glyph` at an icon size or at the size of the text beside it.
struct GlyphImage: View {
    enum Size {
        /// `.font(.icon(token, weight:))`.
        case icon(TypeScale.Icon)
        /// The font of the text it sits in (a sidebar row): a symbol inherits it, the broom takes that step's size.
        case text(TypeScale.Step)
    }

    let glyph: Glyph
    let size: Size
    let weight: Font.Weight

    init(_ glyph: Glyph, icon: TypeScale.Icon, weight: Font.Weight = .regular) {
        (self.glyph, self.size, self.weight) = (glyph, .icon(icon), weight)
    }

    init(_ glyph: Glyph, text step: TypeScale.Step, weight: Font.Weight = .regular) {
        (self.glyph, self.size, self.weight) = (glyph, .text(step), weight)
    }

    var body: some View {
        switch (glyph, size) {
        case (.symbol(let name), .icon(let icon)): Image(systemName: name).font(.icon(icon, weight: weight))
        case (.symbol(let name), .text): Image(systemName: name)
        case (.broom, .icon(let icon)): BroomGlyph(icon: icon, weight: weight)
        case (.broom, .text(let step)): BroomGlyph(text: step, weight: weight)
        }
    }
}

extension AppState.Screen {
    /// What the sidebar, the search results and the welcome page's sidebar draw for this screen: the broom for Smart Clean and the
    /// old Clean screen, `icon` for every other.
    var glyph: Glyph { Self.cleanScreens.contains(self) ? .broom : .symbol(icon) }

    /// The screens that name Smart Clean or Clean, whose broom replaces the SF Symbol fallback of their `icon` (LV-I3, function list items 44).
    static let cleanScreens: [AppState.Screen] = [.clean, .smartClean]
}
