import SwiftUI

/// What floats over a page in the new look: a popover preview, a search card, an actions panel, a detail panel (`lookFloating`), a
/// centred dialog (`lookDialog`), and the scrim behind a sheet or dialog (`LookScrim`). Dark only.
enum LookFloating {
    /// The cast shadow, from the older panel shadow (`Theme.panelShadow`): radius 24, 12 down.
    static let shadowRadius: CGFloat = 24, shadowOffset: CGFloat = 12
}

extension View {
    /// A surface that floats over a page: the card's fill and `border` edge at `group` radius, and one cast shadow.
    func lookFloating() -> some View { lookFloat(radius: Theme.Radius.group) }

    /// A centred dialog card: the same at `dialog` radius.
    func lookDialog() -> some View { lookFloat(radius: Theme.Radius.dialog) }

    private func lookFloat(radius: CGFloat) -> some View { modifier(LookFloat(radius: radius)) }
}

/// The floating surface and its cast shadow; on Liquid Glass the glass casts its own, so this one is dropped.
private struct LookFloat: ViewModifier {
    let radius: CGFloat
    @Environment(\.lookMaterial) private var material

    func body(content: Content) -> some View {
        content.lookSurface(.floating, in: RoundedRectangle(cornerRadius: radius))
            .shadow(color: Theme.Look.shadow(material), radius: LookFloating.shadowRadius, y: LookFloating.shadowOffset)
    }
}

/// The dim behind a sheet or dialog. A click on it is the caller's to take.
struct LookScrim: View {
    var body: some View { Theme.Look.scrim.ignoresSafeArea().accessibilityHidden(true) }
}
