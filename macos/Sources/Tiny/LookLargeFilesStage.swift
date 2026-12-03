import AppKit
import SwiftUI

/// The Large Files page in the new look when it shows no list (ledger DS86; mock `dir-large-files.js`, `stage`): before a scan, while
/// one runs, after it stopped or failed, and when it found nothing to move. One card, centred: the page's symbol in a data-blue tile over
/// a slow-breathing glow, a turning arc around it while scanning (core reports only a count, so the arc does not measure), a state icon
/// on a finished state, then the title, an optional sentence and the actions. The words, actions, shortcuts, tooltips and disabled rules
/// are `LargeFilesView`'s and `LargeFilesEmpty`'s; only the look is new.
struct LookLargeFilesStage: View {
    let state: LargeFilesState
    @Environment(\.permissions) private var permissions

    /// True when the page shows this stage instead of the list (every phase but .found with files or a notice).
    static func shows(_ state: LargeFilesState) -> Bool {
        !(state.phase == .found && (!state.files.isEmpty || state.notice != nil))
    }

    var body: some View {
        content
            .padding(.horizontal, Theme.Space.s6).padding(.top, Theme.Space.s6).padding(.bottom, Self.bottomRoom)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .lookCard()
            .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var content: some View {
        switch state.phase {
        case .idle:
            LookLargeFilesStageColumn(hero: LookLargeFilesHero(), title: "Find the large files worth removing") {
                LookButton(title: "Scan", kind: .filled, leading: "magnifyingglass", height: Self.goHeight, font: .lead) { state.scan() }
                    .disabled(state.scanBlocked).help(state.scanHeldReason ?? "")
            }
        case .scanning:
            LookLargeFilesStageColumn(hero: LookLargeFilesHero(scanning: true, checked: state.checked), title: LargeFilesCopy.scanning,
                                      checked: state.checked) {
                LookButton(title: "Stop", height: Self.stop.height, width: Self.stop.width, font: .label) { state.cancel() }
                    .background { Self.shortcut("Stop", .cancelAction) { state.cancel() } }
            }
        case .found:
            if let unreadable {
                // A folder that could not be read is not a clean result: the tile warns, and the way to grant access sits beside it.
                LookLargeFilesStageColumn(hero: LookLargeFilesHero(finish: .warning), title: LargeFilesCopy.unreadTitle,
                                          text: "\(unreadable) \(LargeFilesCopy.unreadRest)") {
                    if let permissions {
                        LookButton(title: PermissionCopy.scanWarningAction, height: Self.goHeight, font: .label) {
                            permissions.showGuide(.fullDiskAccess)
                        }
                    }
                    scanAgain
                }
            } else {
                LookLargeFilesStageColumn(hero: LookLargeFilesHero(finish: .ok), title: "No large files to move") { scanAgain }
            }
        case .cancelled:
            LookLargeFilesStageColumn(hero: LookLargeFilesHero(), title: "Scan stopped") { scanAgain }
        case .failed(let message):
            let busy = message == LargeFilesState.busyMessage
            LookLargeFilesStageColumn(hero: LookLargeFilesHero(finish: busy ? .info : .critical),
                                      title: busy ? "Another operation is running" : "The scan couldn’t finish",
                                      text: busy ? "Nothing was scanned. Scan again when it finishes." : message) { scanAgain }
        }
    }

    private var scanAgain: some View {
        LookButton(title: "Scan Again", kind: .filled, leading: "arrow.clockwise", height: Self.goHeight, font: .lead) { state.scan() }
            .disabled(state.scanBlocked).help(state.scanHeldReason ?? "")
            .background {
                Self.shortcut("Scan Again", KeyboardShortcut("r", modifiers: .command)) { state.scan() }.disabled(state.scanBlocked)
            }
    }

    /// Only when a folder could not be read: an empty list there does not mean nothing is there.
    private var unreadable: String? {
        state.unreadableFolders.isEmpty ? nil
            : "TinySift could not read \(state.unreadableFolders.map { ($0 as NSString).lastPathComponent }.joined(separator: " or "))."
    }

    /// `LookButton` is not a SwiftUI `Button`, so its shortcut is an unseen button behind it (as Smart Clean's `Scan again`).
    private static func shortcut(_ title: String, _ key: KeyboardShortcut, action: @escaping () -> Void) -> some View {
        LookShortcutButton(title: title, key: key, action: action)
    }

    /// The mock's `.lf-go` (36 high) and `.lf-stop` (144 × 32); the card's 48 pt bottom padding lifts the column above the centre.
    static let goHeight: CGFloat = 36
    static let stop = CGSize(width: 144, height: 32)
    static let bottomRoom = Theme.Space.s6 * 2
}

/// The column under the hero: title in `figure`, the optional sentence, while scanning the count over `Checked`, then the actions.
private struct LookLargeFilesStageColumn<Actions: View>: View {
    let hero: LookLargeFilesHero
    let title: String
    var text: String?
    /// While scanning: entries checked so far. Its room is kept from the start so `Stop` does not move when the first report lands.
    var checked: UInt64?
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 0) {
            hero
            Text(title).font(.scaled(.figure, .title)).tracking(Self.titleTracking)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Space.s5)
            if let text {
                Text(text).font(.scaled(.label)).foregroundStyle(Theme.Look.ink2).lineSpacing(Theme.Space.s1)
                    .multilineTextAlignment(.center).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: LookMessageCard<EmptyView>.textWidth)
                    .padding(.top, Theme.Space.s2)
            }
            if let checked {
                // Core's start markers (0 and 1) are not a count: the figure shows from the second report, as today.
                VStack(spacing: 0) {
                    Text(LargeFilesCopy.count(checked)).font(.scaled(.subfigure, .title)).numerals().lineLimit(1)
                    Text("Checked").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                }
                .opacity(checked > 1 ? 1 : 0)
                .accessibilityHidden(true)
                .padding(.top, Theme.Space.s3)
            }
            HStack(spacing: Theme.Space.s2) { actions }
                .padding(.top, Theme.Space.s5)
        }
    }

    /// The mock's `letter-spacing: -.018em` at `figure`.
    private static var titleTracking: CGFloat { -0.45 }
}

/// The 160 pt hero: the data-blue tile with the page's symbol, its glow, the turning arc while scanning, a finished state's icon at
/// the tile's lower right. Decorative while finished (the title says it); while scanning it is the scan's progress for VoiceOver.
private struct LookLargeFilesHero: View {
    enum Finish {
        case ok, warning, critical, info

        var symbol: String {
            switch self {
            case .ok: "checkmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .critical: "exclamationmark.octagon.fill"
            case .info: "info.circle.fill"
            }
        }

        var tint: Color {
            switch self {
            case .ok: Theme.Look.ok
            case .warning: Theme.Look.warning
            case .critical: Theme.Look.critical
            case .info: Theme.Look.data
            }
        }
    }

    var scanning = false
    var checked: UInt64 = 0
    var finish: Finish?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.windowVisible) private var windowVisible
    @Environment(\.playsEntryMotion) private var playsMotion
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        let moving = LookLiveDot.breathes(reduceMotion: reduceMotion, visible: windowVisible, plays: playsMotion, active: activeState != .inactive)
        ZStack {
            if scanning {
                Circle().stroke(Theme.Look.hairline, lineWidth: Self.ringWidth).frame(width: Self.ringDiameter, height: Self.ringDiameter)
            }
            tile
                .background {
                    LookLargeFilesHeroLayers(scanning: scanning, moving: moving)
                        .frame(width: Self.room, height: Self.room)
                        .allowsHitTesting(false)
                }
            if let finish {
                Image(systemName: finish.symbol).font(.icon(.large)).foregroundStyle(finish.tint)
                    .frame(width: Self.badge, height: Self.badge)
                    .background(Theme.Look.cardBottom, in: Circle())
                    .offset(x: Self.badgeOffset, y: Self.badgeOffset)
            }
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(scanning ? "Scan progress" : "")
        .accessibilityValue(scanning && checked > 1 ? LargeFilesCopy.checked(checked) : "")
        .accessibilityHidden(!scanning)
    }

    private var tile: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.tile)
            .fill(LinearGradient(colors: [Theme.Look.dataLight, Theme.Look.dataDeep], startPoint: .top, endPoint: .bottom))
            .frame(width: Self.tileSide, height: Self.tileSide)
            .overlay {
                Image(systemName: AppState.Screen.largeFiles.icon).resizable().scaledToFit().fontWeight(.text)
                    .foregroundStyle(Theme.Look.onFill)
                    .frame(width: Self.glyph, height: Self.glyph)
            }
    }

    /// The mock's `.lf-hero` (160), `.lf-tile` (96, its 46 pt glyph), the ring (r 74, 3 wide) and `.lf-badge` (26, 26 in from the
    /// hero's lower right corner). The glow's layers get room to spread past the hero.
    static let side: CGFloat = 160
    static let tileSide: CGFloat = 96
    static let glyph: CGFloat = 46
    static let ringDiameter: CGFloat = 148
    static let ringWidth: CGFloat = 3
    static let badge: CGFloat = 26
    static var badgeOffset: CGFloat { side / 2 - badge - badge / 2 }
    static var room: CGFloat { side * 2 }
}

/// The glow and the scan's arc as Core Animation layers the window server plays on its own, as `LookLiveDot`'s breath: nothing in the
/// app redraws per frame. Still under Reduce Motion, in a hidden window, while the app is inactive and in a scene render.
private struct LookLargeFilesHeroLayers: NSViewRepresentable {
    let scanning: Bool
    let moving: Bool

    func makeNSView(context: Context) -> LookLargeFilesHeroView { LookLargeFilesHeroView() }

    func updateNSView(_ view: LookLargeFilesHeroView, context: Context) { view.update(scanning: scanning, moving: moving) }
}

final class LookLargeFilesHeroView: NSView {
    private let glow = CALayer()
    private let arc = CAShapeLayer()
    private var breath: Double?
    private static let breathKey = "breath", turnKey = "turn"

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        glow.shadowColor = NSColor(Theme.Look.data).cgColor
        glow.shadowOpacity = 1
        glow.shadowRadius = Self.blur
        glow.shadowOffset = .zero
        glow.opacity = Self.glowRest
        arc.fillColor = nil
        arc.strokeColor = NSColor(Theme.Look.data).cgColor
        arc.lineWidth = Self.arcWidth
        arc.lineCap = .round
        arc.strokeEnd = Self.arcShare
        arc.isHidden = true
        layer?.addSublayer(arc)
        layer?.addSublayer(glow)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let tile = Self.tile, ring = Self.ring
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.bounds = CGRect(x: 0, y: 0, width: tile, height: tile)
        // The view is not flipped: the glow sits `drop` below the tile's centre, as the mock's.
        glow.position = CGPoint(x: bounds.midX, y: bounds.midY - Self.drop)
        glow.shadowPath = CGPath(roundedRect: glow.bounds, cornerWidth: Theme.Radius.tile, cornerHeight: Theme.Radius.tile, transform: nil)
        arc.bounds = CGRect(x: 0, y: 0, width: ring, height: ring)
        arc.position = CGPoint(x: bounds.midX, y: bounds.midY)
        arc.path = CGPath(ellipseIn: arc.bounds, transform: nil)
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        arc.contentsScale = window?.backingScaleFactor ?? arc.contentsScale
    }

    func update(scanning: Bool, moving: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // DS86: the arc turns without measuring; held still (Reduce Motion, app inactive) it would read as progress, so it goes.
        arc.isHidden = !(scanning && moving)
        CATransaction.commit()

        let period = scanning ? Self.runningBreath : Self.waitingBreath
        if moving, breath != period {
            glow.removeAnimation(forKey: Self.breathKey)
            glow.add(Self.breathing(period), forKey: Self.breathKey)
            breath = period
        } else if !moving {
            glow.removeAnimation(forKey: Self.breathKey)
            breath = nil
        }
        if moving && scanning {
            if arc.animation(forKey: Self.turnKey) == nil { arc.add(Self.turning(), forKey: Self.turnKey) }
        } else {
            arc.removeAnimation(forKey: Self.turnKey)
        }
    }

    /// The mock's `lf-breathe`: to `glowLow` and `glowScale` at half the period and back.
    private static func breathing(_ period: Double) -> CAAnimation {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = glowRest
        fade.toValue = glowLow
        let shrink = CABasicAnimation(keyPath: "transform.scale")
        shrink.fromValue = 1
        shrink.toValue = glowScale
        let group = CAAnimationGroup()
        group.animations = [fade, shrink]
        group.duration = period / 2
        group.autoreverses = true
        group.repeatCount = .infinity
        group.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        group.isRemovedOnCompletion = false
        return group
    }

    /// The mock's `lf-turn`: one clockwise turn every `turn` seconds, at an even pace (negative: the view is not flipped).
    private static func turning() -> CAAnimation {
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = -2 * Double.pi
        spin.duration = turn
        spin.repeatCount = .infinity
        spin.timingFunction = CAMediaTimingFunction(name: .linear)
        spin.isRemovedOnCompletion = false
        return spin
    }

    /// The mock's `.lf-glow`: the tile's shape in data blue at 40%, blurred 40 px, 22 pt below the tile's centre; it breathes to 22% at
    /// 88% scale, every 4.5 s, 3 s while scanning. The arc (`.lf-spin .arc`): 90 of the ring's 465 pt, 3 wide, one turn in 1.6 s.
    private static let tile: CGFloat = 96, ring: CGFloat = 148, drop: CGFloat = 22, blur: CGFloat = 40
    private static let glowRest: Float = 0.4, glowLow: Float = 0.22, glowScale: CGFloat = 0.88
    private static let waitingBreath = 4.5, runningBreath = 3.0, turn = 1.6
    private static let arcWidth: CGFloat = 3, arcShare: CGFloat = 90 / 465
}
