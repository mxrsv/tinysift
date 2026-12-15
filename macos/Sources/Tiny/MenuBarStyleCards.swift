import SwiftUI

/// `Show` (BR7, SE-51): two picture cards, Logo and Numbers, each drawing a small sample of its style with the
/// renderer the status item uses; the chosen one wears the action colour's ring. A picture, a name and a click: no description.
struct MenuBarStyleCards: View {
    let picked: MenuBarStyle
    let light: Bool
    let choose: (MenuBarStyle) -> Void

    static let pictureHeight: CGFloat = 44
    /// The sample is drawn this much larger than the item is in the menu bar, so it reads in a card.
    static let zoom: CGFloat = 1.5

    var body: some View {
        HStack(spacing: SettingsStyle.cardGap) {
            ForEach(MenuBarStyle.allCases, id: \.self) { style in card(style) }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Show")
    }

    /// The sample: `CPU 23%`; the logo for Logo.
    static func sample(_ style: MenuBarStyle) -> MenuBarItemState {
        MenuBarItemState(style: style, values: style == .logo ? [] : [cpu], warning: false)
    }

    private static let cpu = MenuBarReadingValue(reading: .cpu, label: MenuBarReading.cpu.label, value: "23%", level: 0.23)

    private func card(_ style: MenuBarStyle) -> some View {
        let isPicked = picked == style
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.group)
        let strip = Theme.MenuBarStrip.of(light: light)
        return VStack(spacing: Theme.Space.s3) {
            MenuBarItemPicture(state: Self.sample(style), strip: strip, zoom: Self.zoom)
                .frame(maxWidth: .infinity).frame(height: Self.pictureHeight)
                .background {
                    ZStack {
                        LinearGradient(colors: [strip.backdropTop, strip.backdropBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                        strip.tint
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
                }
            Text(style.title).font(.scaled(.body, weight: isPicked ? .semibold : .medium))
                .foregroundStyle(isPicked ? Theme.Look.ink : Theme.Look.ink2)
        }
        .padding(Theme.Space.s2).padding(.bottom, Theme.Space.s1)
        .frame(maxWidth: .infinity)
        .lookSurface(.card, in: shape)
        .overlay { if isPicked { shape.strokeBorder(Theme.Look.action, lineWidth: SettingsStyle.pickedRing) } }
        .contentShape(shape)
        .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.group) { choose(style) })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style.title).accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
    }
}
