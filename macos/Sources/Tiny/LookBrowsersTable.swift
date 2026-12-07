import AppKit
import SwiftUI

// The Browsers page as one table in the Clean pages' frame (visual-axis fixes, 2026-12-05, mock `browsers(S)`): the hero row (what was found
// or what Clean takes, and the page's one forward button at its right end), the hero strip in the disk-space blue, then one card with a
// group line per browser over one row per profile. Header, group lines and rows share one column grid, so `Profile`, `Cookies` and `Size`
// sit over their columns. A click on a row (not its tick) opens the profile's detail panel (`LookBrowsersPanel`). A row's tick is the
// profile (owner 2026-12-07, D1): it covers Space and Privacy, can act when either has something to clean, also while the browser runs
// (D2: Clean quits it first), and reads on, mixed or off (`BrowserProfileModel.rowMark`). The forward button takes the ticked parts of
// every profile (`BrowsersPageModel.plan`).
//
// Public API
//   LookBrowsersTable(page:browsers:forward:)    the hero and the table card, for the page to scroll
//   LookBrowsersForward                          the forward button's title, whether it acts, its tooltip and its press
//   LookBrowsersTableMetrics                     the column grid and the panel's width

/// The page's one forward button: its title carries the figure Clean takes; off, it keeps its place and says why.
struct LookBrowsersForward {
    let title: String
    let enabled: Bool
    let help: String?
    let action: () -> Void
}

enum LookBrowsersTableMetrics {
    /// The column grid every line shares (mock `colsG`): tick, avatar, name (the rest), Cookies, size track, Size, chevron.
    static let tick: CGFloat = 22, avatar: CGFloat = 22, cookies: CGFloat = 96, track: CGFloat = 90, size: CGFloat = 100, chevron: CGFloat = 14
    /// A profile row starts under its group line's name (mock `padding-left:44px`); a group line is flush left.
    static let indent: CGFloat = 44
    static let gap = Theme.Space.s3
    static let trailing = Theme.Space.s3
    /// The detail panel's width.
    static let panel: CGFloat = 430
}

struct LookBrowsersTable: View {
    let page: BrowsersPageModel
    let browsers: BrowsersState
    let forward: LookBrowsersForward

    private var canClean: Bool { forward.enabled }

    var body: some View {
        let hero = BrowsersTableHero.of(page, canClean: canClean)
        VStack(alignment: .leading, spacing: Theme.Space.gap) {
            heroRow(hero)
            card
        }
    }

    // MARK: Hero (mock `.hero`)

    private func heroRow(_ hero: BrowsersTableHero) -> some View {
        let figure = CleanFigure(bytes: hero.bytes, mark: .floor(hero.isFloor))
        let ticked = hero.ready ? min(hero.bytes, hero.found) : 0
        let steps = LookSteps(parts: [LookSteps.Part(name: "Ticked", value: Double(ticked))], tones: .diskSpace,
                              rest: LookSteps.Part(name: "Not ticked", value: Double(hero.found - ticked)))
        return VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .center, spacing: Theme.Space.s3) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(hero.label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                        if let written = hero.written {
                            Text(written).font(.scaled(.hero, .title)).numerals().lineLimit(1).fixedSize()
                        } else {
                            LookSmartCleanFigure(figure: figure, step: .hero)
                        }
                        Text(hero.sentence).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
                            .help(hero.sentence)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(hero.label), \(hero.written ?? figure.spoken), \(hero.sentence)")
                Spacer(minLength: Theme.Space.s3)
                LookHeroForwardButton(title: forward.title, symbol: "trash", enabled: forward.enabled, help: forward.help,
                                      tile: Theme.Look.pageTile(.browsers), action: forward.action)
            }
            LookSteppedBar(steps: steps, format: { CleanCopy.bytes(UInt64(max(0, $0))) }, height: Theme.LookSize.storageBar,
                           spoken: "Ticked to clean")
        }
        .padding(.leading, Theme.Space.s2)
    }

    // MARK: Table (mock `.cl`)

    private var card: some View {
        let largest = page.profiles.compactMap { $0.space.bytes?.bytes }.max() ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            header
            ForEach(Array(page.groups.enumerated()), id: \.element.id) { index, group in
                LookBrowsersGroupLine(group: group).padding(.top, index == 0 ? 0 : Theme.Space.s2)
                ForEach(group.profiles) { profile in
                    LookBrowsersProfileRow(profile: profile, browsers: browsers, largest: largest)
                }
            }
        }
        .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityLabel(AppState.Screen.browsers.title)
    }

    private var header: some View {
        HStack(spacing: LookBrowsersTableMetrics.gap) {
            Color.clear.frame(width: LookBrowsersTableMetrics.tick, height: 0)
            Color.clear.frame(width: LookBrowsersTableMetrics.avatar, height: 0)
            Text("Profile").frame(maxWidth: .infinity, alignment: .leading)
            Text("Cookies").frame(width: LookBrowsersTableMetrics.cookies, alignment: .trailing)
            Color.clear.frame(width: LookBrowsersTableMetrics.track, height: 0)
            Text("Size").frame(width: LookBrowsersTableMetrics.size, alignment: .trailing)
            Color.clear.frame(width: LookBrowsersTableMetrics.chevron, height: 0)
        }
        .font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
        .padding(.leading, LookBrowsersTableMetrics.indent).padding(.trailing, LookBrowsersTableMetrics.trailing)
        .frame(height: Theme.LookSize.tableRow)
        .accessibilityHidden(true)
    }
}

/// A browser's group line (mock `.cl.h` with its logo): the real logo, its name, how many profiles, and `Running` at the end.
private struct LookBrowsersGroupLine: View {
    let group: BrowserGroupModel

    var body: some View {
        let count = group.profiles.count
        HStack(spacing: LookBrowsersTableMetrics.gap) {
            Image(nsImage: BrowserPictures.icon(group.browser.bundleID)).resizable().interpolation(.high).scaledToFit()
                .frame(width: Theme.LookSize.browserLogo, height: Theme.LookSize.browserLogo).accessibilityHidden(true)
            Text(group.browser.name).font(.scaled(.base, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                .layoutPriority(1).accessibilityAddTraits(.isHeader)
            Text("\(count) \(count == 1 ? "profile" : "profiles")").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                .fixedSize()
            Spacer(minLength: Theme.Space.s2)
            if group.browser.isRunning { LookRunningChip() }
        }
        .padding(.leading, Theme.Space.s3).padding(.trailing, LookBrowsersTableMetrics.trailing)
        .frame(height: Theme.LookSize.resultRow)
        .accessibilityElement(children: .combine)
    }
}

/// One profile (mock `.cl`): tick, avatar, name over account, Cookies, the size track, Size and the chevron.
private struct LookBrowsersProfileRow: View {
    let profile: BrowserProfileModel
    let browsers: BrowsersState
    let largest: UInt64
    @State private var hovering = false

    private var open: Bool { browsers.detail == profile.key }
    private var tickable: Bool { profile.rowTickable && !browsers.isScanning && !browsers.isWorking }
    private var mark: SmartCleanCard.Mark { profile.rowTickable ? browsers.rowMark(of: profile) : .off }
    private var ticked: Bool { mark != .off }

    var body: some View {
        HStack(spacing: LookBrowsersTableMetrics.gap) {
            tick.frame(width: LookBrowsersTableMetrics.tick)
            LookProfileAvatar(name: profile.name, picture: BrowserPictures.picture(profile.picture),
                              tone: BrowserPictures.tone(profile.toneIndex), size: .table)
                .frame(width: LookBrowsersTableMetrics.avatar)
            VStack(alignment: .leading, spacing: 0) {
                Text(profile.name).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                Text(profile.account ?? BrowsersCopy.notSignedIn).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                    .lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(cookies).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).numerals().lineLimit(1)
                .frame(width: LookBrowsersTableMetrics.cookies, alignment: .trailing)
            LookBar(share: share, color: Theme.Look.neutralMark).frame(width: LookBrowsersTableMetrics.track)
            size.frame(width: LookBrowsersTableMetrics.size, alignment: .trailing)
            Image(systemName: "chevron.right").font(.icon(.micro)).foregroundStyle(Theme.Look.ink3)
                .frame(width: LookBrowsersTableMetrics.chevron).accessibilityHidden(true)
        }
        .padding(.leading, LookBrowsersTableMetrics.indent).padding(.trailing, LookBrowsersTableMetrics.trailing)
        .frame(height: Theme.LookSize.resultRow)
        .background {
            if open {
                LookPickFill()
            } else {
                RoundedRectangle(cornerRadius: Theme.Radius.listRow).fill(hovering ? Theme.Look.hover : .clear)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Radius.listRow) { browsers.openDetail(profile.key) }
        .help("\(profile.name), \(profile.browser.name)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { browsers.openDetail(profile.key) }
        .modifier(LookBrowsersTickAction(show: tickable, ticked: ticked) { browsers.toggleRow(profile.key) })
    }

    /// The pick circle: its own press ticks the profile's Space and Privacy (off) or unticks both (on, mixed), and never opens the panel.
    /// A profile with nothing to take, or macOS refusing the read, shows it dimmed and does nothing.
    @ViewBuilder private var tick: some View {
        let side = LookBrowsersTableMetrics.tick
        if tickable {
            Button { browsers.toggleRow(profile.key) } label: {
                LookTickBox(mark: mark, pickCircle: true).frame(width: side, height: side)
                    .padding(SmartCleanRefreshTableLayout.tickReach).contentShape(Rectangle())
            }
            .padding(-SmartCleanRefreshTableLayout.tickReach)
            .buttonStyle(.handPlain).focusEffectDisabled()
            .accessibilityLabel("\(ticked ? "Leave out" : "Include") \(profile.name)")
        } else {
            LookTickBox(mark: mark, pickCircle: true).frame(width: side, height: side)
                .opacity(LookSegmented<Int>.dimmed).accessibilityHidden(true)
        }
    }

    private var cookies: String { profile.privacy.counts.map { BrowsersCopy.count($0.cookies) } ?? BrowsersCopy.unread }

    private var share: Double? {
        guard let bytes = profile.space.bytes?.bytes, largest > 0 else { return nil }
        return Double(bytes) / Double(largest)
    }

    @ViewBuilder private var size: some View {
        if profile.locked {
            Image(systemName: "lock").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
        } else if profile.space == .scanning {
            Text("Scanning…").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
        } else {
            Text(sizeText).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).numerals().lineLimit(1)
        }
    }

    private var sizeText: String {
        guard let bytes = profile.space.bytes else { return BrowsersCopy.unread }
        return BrowsersCopy.bytes(bytes.bytes, floor: bytes.isFloor)
    }

    private var spoken: String {
        [profile.name, profile.browser.name, profile.account ?? BrowsersCopy.notSignedIn,
         profile.locked ? BrowsersCopy.accessTitle : sizeText, cookies, ticked ? "Included" : nil].compactMap { $0 }.joined(separator: ", ")
    }
}

/// The row speaks as one element, so its tick is an action of the row: `Include` or `Leave out`, where the tick can act.
private struct LookBrowsersTickAction: ViewModifier {
    let show: Bool
    let ticked: Bool
    let toggle: () -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if show { content.accessibilityAction(named: ticked ? "Leave out" : "Include", toggle) } else { content }
    }
}
