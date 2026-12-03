import SwiftUI

/// The reading hue a stats page sets for the blocks inside it (BL11). A plain key, not `@Entry`: the command-line toolchain has no
/// SwiftUI macro plugin.
private struct ReadingHueKey: EnvironmentKey { static let defaultValue: ReadingHue? = nil }

extension EnvironmentValues {
    var readingHue: ReadingHue? {
        get { self[ReadingHueKey.self] }
        set { self[ReadingHueKey.self] = newValue }
    }
}

extension View {
    /// Colours this page's data marks in `hue`; `nil` leaves `Theme.data`.
    func readingHue(_ hue: ReadingHue?) -> some View { environment(\.readingHue, hue) }
}

extension ReadingHue? {
    /// A data mark's colour: the page's hue, or `Theme.data` outside a stats page.
    var data: Color { self?.color ?? Theme.data }
}
