import AppKit
import SwiftUI

/// The status item's image in a SwiftUI view: the one `MenuBarItemImage` (and `MenuBarGlyph`) draw for the real item, so a preview
/// and the item cannot differ. A template image takes the strip's ink, as the menu bar tints it; any other is drawn for the strip's
/// appearance, as the controller draws it for the button's.
struct MenuBarItemPicture: View {
    let state: MenuBarItemState
    let strip: Theme.MenuBarStrip
    var zoom: CGFloat = 1

    var body: some View {
        let image = MenuBarItemImage.image(state, appearance: NSAppearance(named: strip.appearance))
        Image(nsImage: image).resizable().renderingMode(image.isTemplate ? .template : .original)
            .foregroundStyle(strip.ink)
            .frame(width: image.size.width * zoom, height: image.size.height * zoom)
            .accessibilityHidden(true)
    }
}

/// The page's Preview (BR10, SE-44, SE-49): a hero card holding a strip drawn like the macOS menu bar in the menu bar's own appearance
/// (not the app's): Finder's menus fading out at the left, the TinySift item, a couple of system symbols and a clock. `state` is the
/// item for the settings now, live values included; it updates at once on any change, a drag too.
struct MenuBarPreviewStrip: View {
    let state: MenuBarItemState
    let light: Bool

    static let stripHeight: CGFloat = 30
    private static let clock = "Fri 20 Nov 16:42"
    /// Where Finder's menus begin to fade out (the mask only reads alpha).
    private static let fadeStart = 0.75
    private static let menus = ["File", "Edit", "View"]

    var body: some View {
        let strip = Theme.MenuBarStrip.of(light: light)
        VStack(alignment: .leading, spacing: 0) {
            menuBar(strip)
            Text("Preview").font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.Look.ink2)
                .padding(.horizontal, SettingsStyle.rowLeading).padding(.top, Theme.Space.s3).padding(.bottom, Theme.Space.s4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookSurface(.card, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Menu bar preview")
        .accessibilityValue(state.accessibilityLabel)
    }

    private func menuBar(_ strip: Theme.MenuBarStrip) -> some View {
        HStack(spacing: Theme.Space.s4) {
            HStack(spacing: Theme.Space.s4) {
                Text("Finder").font(.scaled(.caption, .title))
                ForEach(Self.menus, id: \.self) { Text($0).font(.scaled(.caption)) }
            }
            .lineLimit(1).fixedSize()
            .frame(maxWidth: .infinity, alignment: .leading)
            .mask(LinearGradient(stops: [.init(color: Theme.Look.page, location: Self.fadeStart), .init(color: Theme.Look.page.opacity(0), location: 1)],
                                 startPoint: .leading, endPoint: .trailing))
            HStack(spacing: Theme.Space.s3) {
                MenuBarItemPicture(state: state, strip: strip)
                Image(systemName: "wifi").font(.icon(.small, weight: .semibold))
                Image(systemName: "switch.2").font(.icon(.small, weight: .semibold))
                Text(Self.clock).font(.scaled(.caption)).monospacedDigit().lineLimit(1)
            }
            .fixedSize()
        }
        .foregroundStyle(strip.ink)
        .padding(.horizontal, SettingsStyle.rowLeading)
        .frame(height: Self.stripHeight + Theme.Space.s1 * 2)
        .background {
            ZStack {
                LinearGradient(colors: [strip.backdropTop, strip.backdropBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
                strip.tint
            }
        }
        .accessibilityHidden(true)
    }
}
