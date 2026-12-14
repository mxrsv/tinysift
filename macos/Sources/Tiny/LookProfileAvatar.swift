import AppKit
import SwiftUI

// A browser profile's avatar (B34, R15; task 08; look v2
// BM4). Mock `avatar`, `extra.css` `.av`, `.avc`, `.avb`: a circle holding the
// account picture when the browser keeps one, else the profile's first letter on the profile's colour. In the detail header a small
// icon of the browser sits at its lower right, ringed by the page, so the head says which browser the profile belongs to; the list
// row has none, its browser's band is right above it.
//
// Public API
//   LookProfileAvatar(name:picture:tone:badge:size:ring:)   the avatar; VoiceOver reads the profile's name
//   LookProfileAvatar.Size                                  `.row` (a list's logo, `Theme.LookSize.logo`), `.header` (a detail panel's
//                                                           tile, `Theme.LookSize.detailTile`)
//   LookProfileAvatar.letter(of:)                           the letter drawn without a picture, nil for a name with none

struct LookProfileAvatar: View {
    enum Size {
        /// A list row: the logo every look v2 list draws (DS42), so the avatar lines up with the browser's logo in the band above it.
        case row
        /// A detail panel's head: its tile (mock `.ins .hd2 .til`); only this size draws the browser's badge.
        case header
        /// A profile row of the Browsers table: smaller than the browser's logo in the group line above it.
        case table

        var side: CGFloat {
            switch self {
            case .row: Theme.LookSize.logo
            case .header: Theme.LookSize.detailTile
            case .table: Theme.LookSize.tableAvatar
            }
        }
    }

    let name: String
    /// The account picture the browser keeps for the profile.
    var picture: NSImage?
    /// The profile's own colour; nil draws the neutral `idle` (mock `var(--idle)`).
    var tone: Color?
    /// The browser's icon, drawn at `.header` only.
    var badge: NSImage?
    var size: Size = .row
    /// The surface the avatar sits on, which rings the badge: the page by default, as the mock's detail head sits on it.
    var ring: LookSurfaceRole = .panel

    var body: some View {
        face
            .frame(width: size.side, height: size.side)
            .clipShape(Circle())
            .overlay(alignment: .bottomTrailing) { if size == .header, let badge { badgeView(badge) } }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isImage)
    }

    @ViewBuilder private var face: some View {
        if let picture {
            Image(nsImage: picture).resizable().interpolation(.high).scaledToFill()
        } else {
            ZStack {
                tone ?? Theme.Look.idle
                if let letter = Self.letter(of: name) {
                    Text(verbatim: letter).font(.fitted(size.side * Self.letterShare, .title))
                } else {
                    Image(systemName: Self.noNameSymbol).font(.fitted(size.side * Self.letterShare, .title))
                }
            }
            .foregroundStyle(Theme.Look.onFill)
        }
    }

    private func badgeView(_ image: NSImage) -> some View {
        Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            .frame(width: Self.badge, height: Self.badge)
            // The page's own colour around the badge parts it from the picture under it (mock `.avb`'s `background: var(--page)`).
            .background { Color.clear.lookSurface(ring, in: Circle()).padding(-Self.badgeRing) }
            .offset(x: Self.badgeHang - Self.badgeRing, y: Self.badgeHang - Self.badgeRing)
    }

    /// The profile name's first letter, upper-cased (one letter even where upper-casing makes two, `ß` to `S`); nil when the name has
    /// no letter or digit to show, which draws a person instead.
    static func letter(of name: String) -> String? {
        guard let first = name.trimmingCharacters(in: .whitespacesAndNewlines).first,
              first.isLetter || first.isNumber,
              let upper = String(first).uppercased().first else { return nil }
        return String(upper)
    }

    /// The letter's design size as a share of the side, drawn at the type scale's 90%: between the mock's 10 on 20 and 14 on 32.
    static let letterShare: CGFloat = 0.5
    static let noNameSymbol = "person.fill"
    /// The badge: a small app icon at the avatar's lower right, with its ring (once Large Files' owner mark, whose 15 and 1.5 it keeps).
    static let badge: CGFloat = 15
    static let badgeRing: CGFloat = 1.5
    /// How far the ringed badge hangs past the avatar's edge (mock `.avb`: `right:-3px; bottom:-3px`).
    static let badgeHang: CGFloat = 3
}
