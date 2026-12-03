import SwiftUI

/// Idle (SC-U10, SC-F10, SC-M03): the owner's hero in the main column's card. The TinySift
/// icon at 134 pt with its glow and no disc behind it (ledger SR-14), `Scan this Mac`, its line, Start Scan (208 × 45) and the places
/// line, each where the mock puts it. While someone can see the page, the icon's small square wiggles and its glow breathes, 1.5×
/// slower than during a scan (SR-15, SR-16).
struct SmartCleanRefreshIdleView: View {
    let status: SmartCleanStatus
    /// Why a scan cannot start now; Start Scan turns off and says why.
    var scanBlockedReason: String?
    let actions: SmartCleanActions

    static let line = "Check caches, logs, build files, and other removable items."
    static let start = "Start Scan"
    static var places: String { "\(SmartCleanPlaces.placeCount) places" }
    static let readOnly = "read-only scan"
    static var placesLine: String { "\(places) · \(readOnly)" }
    /// The icon on Idle (SC-U10).
    static let iconSize = SmartCleanHero.Idle.icon

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion
    @Environment(\.windowVisible) private var windowVisible

    /// The icon's loops: off under Reduce Motion, in snapshot renders and while the window is hidden (SC-M06).
    private var pace: SmartCleanRefreshIcon.Pace { playsEntryMotion && !reduceMotion && windowVisible ? .waiting : .still }

    var body: some View {
        GeometryReader { proxy in
            let x = proxy.size.width / 2
            let y = SmartCleanHero.idleShift(height: proxy.size.height)
            let text = max(0, proxy.size.width - 2 * Theme.Space.s5)
            ZStack {
                SmartCleanRefreshIcon(size: Self.iconSize, pace: pace)
                    .position(x: x, y: SmartCleanHero.Idle.centre + y)
                SmartCleanHeroTitle(text: status.isWaiting ? SmartCleanPlaces.waitingTitle : SmartCleanPlaces.idleTitle)
                    .frame(width: text).position(x: x, y: SmartCleanHero.Idle.title + y)
                Text(Self.line).font(.scaled(.heading)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
                    .frame(width: text).position(x: x, y: SmartCleanHero.Idle.line + y)
                SmartCleanRefreshButton(title: Self.start, size: .start, action: actions.scan)
                    .disabled(status.isWaiting || scanBlockedReason != nil).help(scanBlockedReason ?? "")
                    .position(x: x, y: SmartCleanHero.Idle.buttonCentre + y)
                // The mock sets the dot apart: `43 places · read-only scan`.
                HStack(spacing: Theme.Space.s2) { Text(Self.places); Text("·"); Text(Self.readOnly) }
                    .font(.scaled(.label)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
                    .accessibilityElement(children: .ignore).accessibilityLabel(Self.placesLine)
                    .frame(width: text).position(x: x, y: SmartCleanHero.Idle.places + y)
            }
            .multilineTextAlignment(.center)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
        .lookCard()
    }
}

// MARK: Hero parts shared with Scanning

/// The hero's geometry (SC-U10, SC-U20, SC-U81): the mock's stage at 1180 × 760, whose hero card is the main column's at that size.
/// Each value is a centre on the card's vertical axis, in points from its top: the mock's `top` plus half the element's line box.
/// The new look has no hero, so these numbers and `Ink` are the hero's own (spec section 3.1, SC-U01).
enum SmartCleanHero {
    /// The card's height in a 760 pt window (the page's header and bottom margin taken off): the mock's positions hold at it.
    static let referenceHeight: CGFloat = 648

    enum Idle {
        /// The icon's centre.
        static let centre: CGFloat = 183
        static let icon: CGFloat = 134
        /// `Scan this Mac` (top 294, 48 high), its line (355, 20), Start Scan (404, 45; `SmartCleanRefreshButton.Size.start`) and the places
        /// line (462, 16).
        static let title: CGFloat = 318
        static let line: CGFloat = 365
        static let buttonCentre: CGFloat = 426.5
        static let places: CGFloat = 470
    }

    enum Scan {
        /// The ring's centre: 20 pt above the image's, so a full ring clears the title (`[I 6]`).
        static let centre: CGFloat = 140
        /// The ring's outer edge and its arc's width.
        static let ring: CGFloat = 115
        static let ringWidth: CGFloat = 5.5
        static let icon: CGFloat = 109
        /// The cluster under the ring, kept small so the whole hero fits a short card (ledger SR-18): the title (`total`, 36 high),
        /// the figures (42), Stop (32) and the placeholder (64). No line under the title and no bar (SR-13, SR-17).
        static let title: CGFloat = 290
        static let figures: CGFloat = 340
        static let stop: CGFloat = 395
        static let placeholder: CGFloat = 463
        static let placeholderHeight: CGFloat = 64
        /// The ring's top (the hero's highest point), the lowest point without the placeholder (Stop's foot) and the margin under the
        /// hero's foot.
        static let ringTop: CGFloat = 25
        static let stopFoot: CGFloat = 411
        static let footMargin: CGFloat = 24
    }

    /// Idle keeps the mock's positions down to 640 pt windows (its content ends at 478, the card is 528 there) and centres any room
    /// above the reference (SC-U81: positions follow the height, never a scale).
    static func idleShift(height: CGFloat) -> CGFloat { max(0, (height - referenceHeight) / 2) }

    /// The placeholder shows while it fits above the card's foot; at 640 pt windows it does not, and goes (SC-U81).
    static func showsPlaceholder(height: CGFloat) -> Bool {
        height >= Scan.placeholder + Scan.placeholderHeight / 2 + Scan.footMargin / 2
    }

    /// Scanning centres the hero in its room, down to the ring to Stop when the placeholder does not fit; never above the card's top,
    /// so the ring is never cut (SR-18).
    static func scanShift(height: CGFloat) -> CGFloat {
        let foot = showsPlaceholder(height: height) ? Scan.placeholder + Scan.placeholderHeight / 2 : Scan.stopFoot
        return max(0, (height - foot - Scan.footMargin - Scan.ringTop) / 2)
    }

    /// The hero's own colours, from the owner's images through the mock (the icon keeps its own in `SmartCleanRefreshIcon`).
    enum Ink {
        /// The arc, solid from its start so the ring reads as progress (ledger SR-13): the data blue, `#2891ff` at 70 %, `#d6ebff` at
        /// its head.
        static let arc: [Gradient.Stop] = [.init(color: Theme.Look.data, location: 0), .init(color: Theme.Look.dataLight, location: 0.7),
                                           .init(color: Color(hex: 0xD6EBFF), location: 1)]
        /// The arc's glow (`drop-shadow(0 0 6px #46a5ffe6) drop-shadow(0 0 2px #8cc8ff)`) and the head dot's (`#5aafff`).
        static let arcGlow = Color(hex: 0x46A5FF).opacity(0.9)
        static let arcCore = Color(hex: 0x8CC8FF)
        static let head = Color(hex: 0x5AAFFF)
        /// The placeholder's faint fill (`#ffffff06`).
        static let placeholder = Color.white.opacity(0.024)
        /// The title's halo (`text-shadow: 0 0 24px #ffffff1f`).
        static let titleHalo = Color.white.opacity(0.12)
    }
}

/// The hero's title: `hero` type with the mock's tight tracking and faint halo.
struct SmartCleanHeroTitle: View {
    let text: String
    /// `hero` on Idle; the smaller `total` while scanning, so the cluster under the ring stays small (SR-18).
    var step: TypeScale.Step = .hero

    var body: some View {
        Text(text).font(.scaled(step, .title)).tracking(-0.02 * TypeScale.size(step)).lineLimit(1)
            .shadow(color: SmartCleanHero.Ink.titleHalo, radius: 12)
            .accessibilityAddTraits(.isHeader)
    }
}
