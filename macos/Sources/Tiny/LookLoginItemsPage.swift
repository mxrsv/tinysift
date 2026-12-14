import AppKit
import SwiftUI

// The Login Items page (spec 2026-12-04-login-items-page; mock `mock/src/mock.js`, D9 to D12): the toolbar (`Login Items`, when it was
// read, `Refresh` and ⌘R), the hero (how many are on, of how many, and the white `System Settings` button with that app's own icon),
// three state cards side by side, then one rounded table (`LookLoginItemsTable`). Past the hero, one line sticks to the page's top with
// the figure, the three counts and the button (Smart Clean tiers D7; no shared block for it on main yet, so it is drawn here). States
// with no list: the reading skeleton, the empty state and a failed first read. The toast floats over the foot.
//
// Public API
//   LookLoginItemsPage(state:)          the page
//   LoginItemsMetrics                   the page's sizes the mock fixes and no token holds

struct LookLoginItemsPage: View {
    let state: AppState
    @Environment(\.windowVisible) private var windowVisible
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The hero has scrolled away: the folded line shows.
    @State private var folded = false
    /// Nudges the toolbar's relative timestamp once a minute while visible without a frame loop.
    @State private var statusTick = 0

    private var items: LoginItemsState { state.loginItems }

    var body: some View {
        let page = items.page
        let _ = statusTick
        VStack(alignment: .leading, spacing: 0) {
            LookPageToolbar(title: AppState.Screen.loginItems.title, status: status) {
                LookButton(title: LoginItemsCopy.refresh, height: LookToolbarLayout.control) { items.refresh() }
                    .disabled(items.isReading).help(LoginItemsCopy.refreshHelp)
                    .background {
                        LookShortcutButton(title: LoginItemsCopy.refresh, key: KeyboardShortcut("r", modifiers: .command),
                                           enabled: !items.isReading) { items.refresh() }
                    }
            }
            .padding(.horizontal, LookFrame.side)
            content(page)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
        .lookFloatingNotice { toast }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: items.notice)
        .onChange(of: windowVisible, initial: true) { _, visible in
            if visible { items.readIfNeeded() }
        }
        .task(id: windowVisible) {
            guard windowVisible else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { break }
                if items.readAt != nil, !items.isReading { statusTick &+= 1 }
            }
        }
    }

    private var status: LookPageStatus? {
        if items.isReading { return LookPageStatus(.none, LoginItemsCopy.reading) }
        guard let readAt = items.readAt else { return nil }
        return LookPageStatus(.ok, LoginItemsCopy.readAgo(readAt, now: items.currentDate))
    }

    // MARK: States

    @ViewBuilder private func content(_ page: LoginItemsPage) -> some View {
        if case .failed(let why) = items.phase {
            LookLoginItemsCentered(symbol: LookPageStatus.Mark.warning.symbol ?? "", tint: Theme.Look.warning,
                                   title: LoginItemsCopy.readFailedTitle, line: why) { items.refresh() }
                .padding(.horizontal, LookFrame.side)
        } else if items.readAt == nil {
            LookLoginItemsReading()
                .padding(.horizontal, LookFrame.side)
        } else if page.rows.isEmpty {
            LookLoginItemsCentered(symbol: "checkmark.circle.fill", tint: Theme.Look.ok, title: LoginItemsCopy.emptyTitle,
                                   line: LoginItemsCopy.emptyLine) { items.refresh() }
                .padding(.horizontal, LookFrame.side)
        } else {
            results(page)
        }
    }

    private func results(_ page: LoginItemsPage) -> some View {
        ZStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                LookLoginItemsHero(page: page, open: items.openLoginItems)
                    .background {
                        // The hero's foot in the page's own space: once it is above the top, the folded line shows.
                        GeometryReader { geometry in
                            Color.clear.preference(key: LoginItemsHeroFoot.self, value: geometry.frame(in: .named(Self.space)).maxY)
                        }
                    }
                LookLoginItemsCards(page: page).padding(.top, Theme.Space.s4).padding(.bottom, Theme.Space.s4)
                LookLoginItemsTable(page: page, changing: items.changing) { items.toggle($0) }
            }
            .padding(.bottom, LookFloatingNotice.clearance)
            // The side margin is inside the scroll, so its scroller sits at the window's edge and not on the rows.
            .padding(.horizontal, LookFrame.side)
            .lookTableScroll(rows: page.rows.count)
            if folded {
                LookLoginItemsFolded(page: page, open: items.openLoginItems)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -Theme.Space.s2)))
            }
        }
        .coordinateSpace(.named(Self.space))
        .onPreferenceChange(LoginItemsHeroFoot.self) { foot in
            let fold = foot < 0
            guard fold != folded else { return }
            withAnimation(reduceMotion ? nil : Theme.Motion.quick) { folded = fold }
        }
    }

    private static let space = "login-items-page"

    // MARK: The toast (pending, done with Undo, a problem, a locked press)

    @ViewBuilder private var toast: some View {
        if let notice = items.notice {
            LookFloatingNotice(mark: Self.mark(notice), title: notice.text, actions: actions(notice), wraps: true,
                               dismiss: notice.running ? nil : { items.dismissNotice() })
                .task(id: notice.id) {
                    guard let tone = notice.tone, let stay = ActionToast.lingers(tone) else { return }
                    try? await Task.sleep(for: stay)
                    if !Task.isCancelled, items.notice?.id == notice.id { items.dismissNotice() }
                }
        }
    }

    private func actions(_ notice: LoginItemsNotice) -> [LookNoticeAction] {
        if notice.undoID != nil {
            return [LookNoticeAction(title: "Undo", enabled: !items.isChanging) { items.undo() }]
        }
        if notice.opensSettings { return [LookNoticeAction(title: LoginItemsCopy.openLoginItems) { items.openLoginItems() }] }
        return []
    }

    private static func mark(_ notice: LoginItemsNotice) -> LookFloatingNotice.Mark {
        switch notice.tone {
        case nil: .running
        case .success: .ok
        case .info: .info
        case .warning: .warning
        case .failure: .critical
        case .unknown: .unknown
        }
    }
}

/// The hero's foot in the page's space, for the folded line.
private struct LoginItemsHeroFoot: PreferenceKey {
    static let defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = min(value, nextValue()) }
}

/// The sizes the mock fixes that no token holds (mock `stage.css`, 1 px = 1 pt).
enum LoginItemsMetrics {
    /// The table's columns: logo, then name (flexible), `Starts`, `Running`, the switch (mock `.row`: 34, 1fr, 108, 96, 44).
    static let logoColumn: CGFloat = 34, startsColumn: CGFloat = 108, runningColumn: CGFloat = 96, switchColumn: CGFloat = 44
    /// An item's row (mock `.row`, 52), a group's header (`.tier`, 44) and an owner's sub-header (`.owner`, 34).
    static let row: CGFloat = 52, groupRow: CGFloat = 44, ownerRow: CGFloat = 34
    /// An item's logo (24) and an owner's (20).
    static let logo: CGFloat = 24, ownerLogo: CGFloat = 20
    /// Between an item's name and its second line (mock `.nm`, `gap:2px`).
    static let lineGap: CGFloat = 2
    /// A state card's dot (mock `.dot`, 8) and the `Running` dot in a row (`.now i`, 7).
    static let stateDot: CGFloat = 8, runningDot: CGFloat = 7
    /// The table's well: the window panel's corner (mock `.table`, 14).
    static let tableRadius = WindowLayout.panelRadius
    /// The `System Settings` icon on the hero's button and on the folded line (D12: 24 and 20).
    static let settingsIcon: CGFloat = 24, settingsIconFolded: CGFloat = 20
    /// The folded line's height (mock `.mini`, 48).
    static let foldedLine: CGFloat = 48
}

// MARK: - Hero

/// `Turned on`, the count of items on, `items`, `of N that start on their own`, and `System Settings` at the row's right (D9, D12).
struct LookLoginItemsHero: View {
    let page: LoginItemsPage
    let open: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.s4) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(LoginItemsCopy.heroLabel).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3)
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text("\(page.on)").font(Theme.number(.display)).foregroundStyle(Theme.Look.ink).fixedSize()
                    Text(LoginItemsCopy.items(page.on)).font(.scaled(.subfigure, .value)).foregroundStyle(Theme.Look.ink3).fixedSize()
                    Text(LoginItemsCopy.ofTotal(page.total)).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LookSystemSettingsButton(folded: false, action: open)
        }
        .padding(.top, Theme.Space.s1)
    }
}

/// The three state cards side by side (D10, D11): a coloured dot, a quiet label, the figure leading. Not clickable.
struct LookLoginItemsCards: View {
    let page: LoginItemsPage

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            card(LoginItemsCopy.running, page.running, Theme.Look.loginRunning)
            card(LoginItemsCopy.waiting, page.waiting, Theme.Look.loginWaiting)
            card(LoginItemsCopy.off, page.off, Theme.Look.loginOff)
        }
    }

    private func card(_ label: String, _ figure: Int, _ tone: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.LookSize.captionGap) {
                Circle().fill(tone).frame(width: LoginItemsMetrics.stateDot, height: LoginItemsMetrics.stateDot)
                Text(label).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
            Text("\(figure)").font(Theme.number(.title)).foregroundStyle(Theme.Look.ink)
        }
        .padding(.vertical, Theme.Space.s3).padding(.horizontal, Theme.Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookSurface(.card(.toned), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .accessibilityElement(children: .combine)
    }
}

/// The hero folded into one line that sticks to the page's top: the figure, the three counts inline, `System Settings` (D10, D12).
struct LookLoginItemsFolded: View {
    let page: LoginItemsPage
    let open: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s4) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text("\(page.on)").font(Theme.number(.title)).foregroundStyle(Theme.Look.ink)
                Text(LoginItemsCopy.itemsOn(page.on)).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.ink3)
            }
            .fixedSize()
            HStack(spacing: Theme.Space.s3) {
                count(page.running, LoginItemsCopy.running, Theme.Look.loginRunning)
                count(page.waiting, LoginItemsCopy.waiting, Theme.Look.loginWaiting)
                count(page.off, LoginItemsCopy.off, Theme.Look.loginOff)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LookSystemSettingsButton(folded: true, action: open)
        }
        .frame(height: LoginItemsMetrics.foldedLine)
        .padding(.horizontal, LookFrame.side)
        .lookSurface(.panel(.sticky), in: Rectangle())
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.Look.border).frame(height: 1) }
    }

    private func count(_ figure: Int, _ label: String, _ tone: Color) -> some View {
        HStack(spacing: Theme.LookSize.captionGap) {
            Circle().fill(tone).frame(width: LoginItemsMetrics.stateDot, height: LoginItemsMetrics.stateDot)
            Text("\(figure)").font(.scaled(.body, .title)).foregroundStyle(Theme.Look.ink2).numerals()
            Text(label.lowercased()).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// The white forward button that leaves TinySift for System Settings › Login Items, with System Settings' own icon (D12): 36 pt on the
/// hero, 30 on the folded line.
struct LookSystemSettingsButton: View {
    let folded: Bool
    let action: () -> Void
    @State private var focusLit = false

    var body: some View {
        let side = folded ? LoginItemsMetrics.settingsIconFolded : LoginItemsMetrics.settingsIcon
        LookButtonFace(fill: Theme.Look.forwardFace, pressedFill: Theme.Look.forwardFacePressed, ink: Theme.Look.forwardFaceInk, lively: true,
                       lit: focusLit, height: folded ? LookToolbarLayout.control : LookButtonFace<EmptyView>.forwardHeight, font: .label) {
            HStack(spacing: Theme.Space.s2) {
                SystemSettingsIcon(side: side)
                Text(LoginItemsCopy.systemSettings).lineLimit(1)
            }
        }
        .fixedSize()
        .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.controlFace, filledFace: true, focusLit: $focusLit, action: action))
        .help(LoginItemsCopy.systemSettingsHelp)
        .accessibilityElement(children: .ignore).accessibilityLabel(LoginItemsCopy.systemSettings).accessibilityAddTraits(.isButton)
    }
}

/// System Settings' own icon, read from the installed app by its bundle id; a gear symbol where the app cannot be found (Inferred).
struct SystemSettingsIcon: View {
    let side: CGFloat

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image).resizable().interpolation(.high).frame(width: side, height: side).accessibilityHidden(true)
        } else {
            Image(systemName: "gearshape.fill").font(.icon(.medium)).frame(width: side, height: side).accessibilityHidden(true)
        }
    }

    static let bundleID = "com.apple.systempreferences"

    /// Read once: the icon does not change while the app runs.
    @MainActor static let image: NSImage? = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        .map { NSWorkspace.shared.icon(forFile: $0.path) }
}

// MARK: - States with no list

/// The first read: the hero says `Reading…` and grey rows hold the table's place (spec "Reading").
struct LookLoginItemsReading: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(LoginItemsCopy.heroLabel).font(.scaled(.body)).foregroundStyle(Theme.Look.ink3)
                Text(LoginItemsCopy.reading).font(.scaled(.title, .title)).foregroundStyle(Theme.Look.ink3)
            }
            .padding(.top, Theme.Space.s1)
            VStack(spacing: Theme.Space.s1) {
                ForEach(0..<6, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.Look.hover).frame(height: LoginItemsMetrics.row)
                }
            }
            .padding(Theme.Space.s2)
            .lookSurface(.card(.well), in: RoundedRectangle(cornerRadius: LoginItemsMetrics.tableRadius))
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(LoginItemsCopy.reading)
    }
}

/// A centered state in the page's content (rulebook "An empty screen has one next step"): its symbol, a title, one line and
/// `Refresh`, which also stays in the toolbar.
struct LookLoginItemsCentered: View {
    let symbol: String
    let tint: Color
    let title: String
    let line: String
    let refresh: () -> Void

    var body: some View {
        VStack(spacing: Theme.Space.s3) {
            Image(systemName: symbol).font(.icon(.large, .value)).foregroundStyle(tint).accessibilityHidden(true)
            Text(title).font(.scaled(.subfigure, .title)).foregroundStyle(Theme.Look.ink)
            Text(line).font(.scaled(.label)).foregroundStyle(Theme.Look.ink3).multilineTextAlignment(.center)
                .frame(maxWidth: LoginItemsMetrics.emptyLine)
            LookButtonFace(fill: Theme.Look.forwardFace, pressedFill: Theme.Look.forwardFacePressed, ink: Theme.Look.forwardFaceInk,
                           lively: true, height: LookButtonFace<EmptyView>.forwardHeight, font: .label) {
                HStack(spacing: Theme.Space.s2) {
                    Image(systemName: "arrow.clockwise").font(.icon(.small, .value))
                    Text(LoginItemsCopy.refresh)
                }
            }
            .fixedSize()
            .modifier(LookActivation<Int>(enabled: true, cornerRadius: Theme.Radius.controlFace, filledFace: true, action: refresh))
            .accessibilityElement(children: .ignore).accessibilityLabel(LoginItemsCopy.refresh).accessibilityAddTraits(.isButton)
            .padding(.top, Theme.Space.s2)
        }
        .padding(.bottom, Theme.Space.s6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension LoginItemsMetrics {
    /// The empty state's line wraps at the mock's 360.
    static let emptyLine: CGFloat = 360
}
