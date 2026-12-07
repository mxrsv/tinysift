import AppKit
import SwiftUI

// A profile's detail panel on the Browsers table page (mock `.pn`): over the right of the page, the table dimmed behind a scrim. Identity
// (avatar, name, `<Browser> · <account>`, ×), a banner (`Chrome is open` with its Quit while the browser runs, else `Chrome is closed`),
// the Space card with the profile's cache parts, the Privacy card in a neutral bar, Extensions, Open tabs, and a quiet `Clean profile…`
// that takes this profile's ticked parts alone. The cards are the two-column page's own blocks (`LookBrowserPart`, `LookBrowserExtensions`,
// `LookBrowserTabs`). A click on the scrim, Esc and × close it; nothing is cleaned by opening or closing it.
//
// Public API
//   LookBrowsersPanel(profile:browsers:quit:clean:openAccess:)   the panel over the page
//   View.lookBrowsersPanel(open:close:panel:)                    hosts a panel and its scrim over a page while `open`

struct LookBrowsersPanel: View {
    let profile: BrowserProfileModel
    let browsers: BrowsersState
    var quit: LookQuitLine.Quit?
    /// This profile's own Clean, in the foot.
    let clean: LookBrowsersForward
    let openAccess: () -> Void

    var body: some View {
        StatsDetailPanelFrame(title: profile.solo ? profile.browser.name : profile.name, kind: kind, refocusKey: profile.key,
                              width: LookBrowsersTableMetrics.panel, onClose: browsers.closeDetail) {
            mark
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.gap) {
                    banner
                    if profile.locked { LookBrowserAccessLine(open: openAccess) }
                    space
                    offline
                    privacy
                    LookBrowserExtensions(profile: profile)
                    LookBrowserTabs(browser: profile.browser, tabs: browsers.tabs)
                }
            }
            .scrollIndicators(.never)
            .frame(maxHeight: .infinity, alignment: .top)
        } actions: {
            LookButton(title: clean.title, action: clean.action).fixedSize().disabled(!clean.enabled).help(clean.help ?? "")
        }
    }

    private var kind: String {
        profile.solo ? "One profile" : "\(profile.browser.name) · \(profile.account ?? BrowsersCopy.notSignedIn)"
    }

    @ViewBuilder private var mark: some View {
        if profile.solo {
            Image(nsImage: BrowserPictures.icon(profile.browser.bundleID)).resizable().interpolation(.high).scaledToFit()
                .frame(width: Theme.LookSize.detailTile, height: Theme.LookSize.detailTile).accessibilityHidden(true)
        } else {
            LookProfileAvatar(name: profile.name, picture: BrowserPictures.picture(profile.picture),
                              tone: BrowserPictures.tone(profile.toneIndex), size: .header)
        }
    }

    // MARK: Banner

    /// Some part of the profile can be ticked now: otherwise the banner does not say it is ready.
    private var canClean: Bool { BrowserPart.allCases.contains { profile.canTick($0) } }

    @ViewBuilder private var banner: some View {
        let name = profile.browser.shortName
        if profile.browser.isRunning {
            LookQuitLine(browser: name, quit: quit)
        } else {
            let mark = LookFloatingNotice.Mark.ok
            HStack(spacing: Theme.Space.s3) {
                Image(systemName: mark.symbol ?? "checkmark.circle").font(.icon(.medium, .value)).foregroundStyle(mark.color)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(name) is closed").font(.scaled(.base)).foregroundStyle(Theme.Look.ink)
                    if canClean { Text("Ready to clean.").font(.scaled(.second)).foregroundStyle(Theme.Look.ink3) }
                }
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            }
            .padding(.horizontal, Theme.Space.card).padding(.vertical, Theme.Space.s2)
            .lookCard()
        }
    }

    // MARK: Space

    private var space: some View {
        LookBrowserPart(title: BrowsersCopy.spaceTitle, symbol: "internaldrive.fill", tone: Theme.Look.browserSpaceTile, tick: tick(.space),
                        trailing: spaceTotal) {
            switch profile.space {
            case .scanning: LookBrowserLine(symbol: "arrow.clockwise", text: "Scanning…")
            case .unread: LookBrowserFigure(number: BrowsersCopy.unread, unit: "", note: BrowsersCopy.rebuilds(profile.browser.shortName))
            case .found(let bytes) where bytes.bytes == 0:
                LookBrowserLine(symbol: "checkmark.circle", tint: Theme.Look.ok, text: BrowsersCopy.nothingToClean)
            case .found(let bytes):
                ForEach(BrowserSpaceKind.allCases.filter { (bytes.byKind[$0] ?? 0) > 0 }, id: \.self) { kind in
                    LookBrowserSpaceLine(name: kind.name, bytes: bytes.byKind[kind] ?? 0,
                                         share: Double(bytes.byKind[kind] ?? 0) / Double(max(1, bytes.bytes)))
                }
            }
        }
    }

    private var spaceTotal: String? {
        guard let bytes = profile.space.bytes, bytes.bytes > 0 else { return nil }
        return BrowsersCopy.bytes(bytes.bytes, floor: bytes.isFloor)
    }

    @ViewBuilder private var offline: some View {
        if let bytes = profile.offline.bytes, bytes.bytes > 0 {
            let figure = BrowsersCopy.figure(bytes.bytes, floor: bytes.isFloor)
            LookBrowserPart(title: BrowsersCopy.offlineTitle, symbol: "globe.fill", tone: Theme.Look.browserOfflineTile, tick: tick(.offline)) {
                LookBrowserFigure(number: figure.number, unit: figure.unit, note: BrowsersCopy.offlineNote)
            }
        }
    }

    // MARK: Privacy (a neutral bar: the disk-space blue is the only data hue on a Clean page)

    private var privacy: some View {
        LookBrowserPart(title: BrowsersCopy.privacyTitle, symbol: "hand.raised.fill", tone: Theme.Look.browserPrivacyTile, tick: tick(.privacy)) {
            switch profile.privacy {
            case .scanning: LookBrowserLine(symbol: "arrow.clockwise", text: "Scanning…")
            case .locked: LookBrowserLine(symbol: "lock", tint: Theme.Look.warning, text: BrowsersCopy.accessTitle)
            case .failed(let message): LookBrowserLine(symbol: "exclamationmark.circle", tint: Theme.Look.warning, text: message)
            case .notSupported:
                if profile.browser.kind == .safari {
                    LookBrowserLine(symbol: "info.circle", text: BrowsersCopy.safariCookies)
                    LookBrowserSafariHistory(bundleID: profile.browser.bundleID)
                } else {
                    LookBrowserLine(symbol: "info.circle", text: BrowsersCopy.notSupported)
                }
            case .counts(let counts) where counts.isEmpty:
                LookBrowserLine(symbol: "checkmark.circle", tint: Theme.Look.ok, text: BrowsersCopy.nothingToClean,
                                value: "\(BrowsersCopy.count(counts.kept)) kept")
            case .counts(let counts):
                LookBrowserFigure(number: BrowsersCopy.count(counts.cookies), unit: counts.cookies == 1 ? "cookie" : "cookies", note: "")
                Text(BrowsersCopy.staysSignedIn).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                LookBrowserBar(steps: LookSteps(parts: [LookSteps.Part(name: BrowsersCopy.trackers, value: Double(counts.trackers)),
                                                        LookSteps.Part(name: BrowsersCopy.notUsed, value: Double(counts.old))],
                                                tones: .steps([Theme.Look.ink2, Theme.Look.ink3]),
                                                rest: LookSteps.Part(name: BrowsersCopy.kept, value: Double(counts.kept)), keepsOrder: true),
                               format: { BrowsersCopy.count(UInt64($0)) }, always: [BrowsersCopy.trackers, BrowsersCopy.notUsed, BrowsersCopy.kept])
                if counts.historyIsEmpty { LookBrowserLine(symbol: "info.circle", text: BrowsersCopy.noHistory) }
                LookBrowserLine(symbol: "clock", text: BrowsersCopy.historyOld, value: BrowsersCopy.count(counts.history),
                                note: "· \(BrowsersCopy.onThisMac)")
            }
        }
    }

    /// The part's tick, nil where it cannot be ticked: nothing to take, macOS refusing the read, offline data of a running browser (D2).
    private func tick(_ part: BrowserPart) -> Binding<Bool>? {
        guard profile.canTick(part), !browsers.isScanning else { return nil }
        return Binding(get: { browsers.isTicked(part, of: profile) }, set: { _ in browsers.toggle(part, of: profile.key) })
    }
}

/// One cache part of the Space card (mock `.brow`): its name, a bar against the profile's Space, its size.
private struct LookBrowserSpaceLine: View {
    let name: String
    let bytes: UInt64
    let share: Double

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Text(name).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            LookBar(share: share, color: Theme.Look.neutralMark).frame(width: LookBrowsersTableMetrics.track)
            Text(BrowsersCopy.bytes(bytes)).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).numerals().lineLimit(1)
                .frame(width: LookBrowsersTableMetrics.size, alignment: .trailing)
        }
        .frame(minHeight: Theme.LookSize.cardButton)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Draws `panel` over this page on a scrim while `open`; a click on the scrim calls `close`.
    func lookBrowsersPanel<Panel: View>(open: Bool, close: @escaping () -> Void, @ViewBuilder panel: () -> Panel) -> some View {
        modifier(LookBrowsersPanelHost(open: open, close: close, panel: panel()))
    }
}

private struct LookBrowsersPanelHost<Panel: View>: ViewModifier {
    let open: Bool
    let close: () -> Void
    let panel: Panel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if open {
                    ZStack(alignment: .trailing) {
                        Theme.Look.scrim.contentShape(Rectangle()).onTapGesture(perform: close).accessibilityHidden(true)
                        panel.padding(Theme.Space.s2).transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                    }
                    .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : Theme.Motion.base, value: open)
            // A click anywhere in the window outside the panel closes it too (`DetailPanelOutsideClick`).
            .detailPanelClicks(isOpen: open)
    }
}
