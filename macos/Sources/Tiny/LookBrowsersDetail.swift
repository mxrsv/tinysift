import AppKit
import SwiftUI

// The selected profile's detail on the Browsers page (B2, B12, B18, B23, B28, B32, B33, B34; R5,
// R6, R11). Mock `dirA` head, `runGate`, `notReady`, `spaceBlock`, `swBlock`,
// `privBlock`; `extra.css` `.dh`, `.part`, `.hr`, `.gate`: the profile's head (its avatar with the browser's badge, its name, the
// browser and the account), the quit line while the browser runs, the Full Disk Access line where macOS refused a read, then one card
// per part with its tick: Space (ticked ahead), Offline site data and Privacy (never ticked ahead), and the extensions. A running
// browser shows its figures but no tick (B12). Every figure is the page model's, what the Clean button would take. A running browser's
// head carries its whole memory and CPU, and its open tabs close the column (task 09, `LookBrowsersTabs.swift`).
//
// Public API
//   LookBrowsersDetail(profile:browsers:usage:clean:quit:openAccess:)   the detail column, scrolling inside the page; `clean` the head's
//                                                                       quiet Clean of this profile alone (B28)

struct LookBrowsersDetail: View {
    let profile: BrowserProfileModel
    let browsers: BrowsersState
    /// The browser's memory and CPU from the last sample; nil while it does not run (R9).
    var usage: BrowserUsage?
    /// The profile's own Clean in its head: its ticked parts alone, beside the toolbar's Clean All (B28, owner 2026-11-23).
    var clean: LookToolbarPrimary?
    /// The quit line's button while the browser runs (B12): the app's own Quit confirmation, then a scan once it quit.
    var quit: LookQuitLine.Quit?
    /// The app's Full Disk Access guide.
    let openAccess: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LookFrame.gap) {
                head
                if profile.browser.isRunning { LookQuitLine(browser: profile.browser.shortName, quit: quit) }
                if profile.locked { accessLine }
                space
                offline
                privacy
                LookBrowserExtensions(profile: profile)
                LookBrowserTabs(browser: profile.browser, tabs: browsers.tabs)
            }
            // Each notice floating over the foot (the Clean's, the closed tabs') leaves room for the last card to scroll out from under it.
            .padding(.bottom, LookFloatingNotice.clearance * CGFloat([browsers.notice != nil, browsers.tabs.notice != nil].filter { $0 }.count))
        }
        .scrollIndicators(.never)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Head (mock `.dh`)

    private var head: some View {
        HStack(spacing: Theme.Space.s3) {
            identity
            if let usage { LookBrowserUsage(usage: usage) }
            if let clean {
                LookButton(title: [clean.title, clean.written].compactMap { $0 }.joined(separator: " "), action: clean.action)
                    .fixedSize()
                    .disabled(!clean.enabled)
                    .help(clean.help ?? "")
            }
        }
        .padding(.horizontal, Theme.Space.s1)
    }

    private var identity: some View {
        LookDetailHeader(name: profile.solo ? profile.browser.name : profile.name) {
            if profile.solo {
                Image(nsImage: BrowserPictures.icon(profile.browser.bundleID)).resizable().interpolation(.high).scaledToFit()
                    .frame(width: Theme.LookSize.detailTile, height: Theme.LookSize.detailTile)
            } else {
                LookProfileAvatar(name: profile.name, picture: BrowserPictures.picture(profile.picture), tone: BrowserPictures.tone(profile.toneIndex),
                                  badge: BrowserPictures.icon(profile.browser.bundleID), size: .header)
            }
        } below: {
            Text(profile.solo ? "One profile" : "\(profile.browser.name) · \(profile.account ?? BrowsersCopy.notSignedIn)")
                .lineLimit(1).truncationMode(.tail)
        }
        .environment(\.lookDetailCompact, true)
    }

    /// macOS keeps the browser's data private (mock `notReady` locked): the app's Full Disk Access guide (B23).
    private var accessLine: some View { LookBrowserAccessLine(open: openAccess) }

    // MARK: Space (mock `spaceBlock`)

    private var space: some View {
        LookBrowserPart(title: BrowsersCopy.spaceTitle, symbol: "internaldrive.fill", tone: Theme.Look.browserSpaceTile, tick: tick(.space)) {
            switch profile.space {
            case .scanning: LookBrowserLine(symbol: "arrow.clockwise", text: "Scanning…")
            case .unread: LookBrowserFigure(number: BrowsersCopy.unread, unit: "", note: BrowsersCopy.rebuilds(profile.browser.shortName))
            case .found(let bytes) where bytes.bytes == 0: LookBrowserLine(symbol: "checkmark.circle", tint: Theme.Look.ok, text: BrowsersCopy.nothingToClean)
            case .found(let bytes):
                let figure = BrowsersCopy.figure(bytes.bytes, floor: bytes.isFloor)
                LookBrowserFigure(number: figure.number, unit: figure.unit, note: BrowsersCopy.rebuilds(profile.browser.shortName))
                let steps = LookSteps(parts: BrowserSpaceKind.allCases.map { LookSteps.Part(name: $0.name, value: Double(bytes.byKind[$0] ?? 0)) },
                                      tones: .ramp(.storage), keepsOrder: true)
                LookBrowserBar(steps: steps, format: { CleanCopy.bytes(UInt64($0)) })
            }
        }
    }

    // MARK: Offline site data (mock `swBlock`, B33): only when it holds something

    @ViewBuilder private var offline: some View {
        if let bytes = profile.offline.bytes, bytes.bytes > 0 {
            let figure = BrowsersCopy.figure(bytes.bytes, floor: bytes.isFloor)
            LookBrowserPart(title: BrowsersCopy.offlineTitle, symbol: "globe.fill", tone: Theme.Look.browserOfflineTile, tick: tick(.offline)) {
                LookBrowserFigure(number: figure.number, unit: figure.unit, note: BrowsersCopy.offlineNote)
            }
        }
    }

    // MARK: Privacy (mock `privBlock`)

    private var privacy: some View {
        LookBrowserPart(title: BrowsersCopy.privacyTitle, symbol: "hand.raised.fill", tone: Theme.Look.browserPrivacyTile, tick: tick(.privacy)) {
            switch profile.privacy {
            case .scanning: LookBrowserLine(symbol: "arrow.clockwise", text: "Scanning…")
            case .locked: LookBrowserLine(symbol: "lock", tint: Theme.Look.warning, text: BrowsersCopy.accessTitle)
            case .failed(let message): LookBrowserLine(symbol: "exclamationmark.circle", tint: Theme.Look.warning, text: message)
            case .notSupported:
                if profile.browser.kind == .safari {
                    LookBrowserLine(symbol: "info.circle", text: BrowsersCopy.safariCookies)
                    safariHistory
                } else {
                    LookBrowserLine(symbol: "info.circle", text: BrowsersCopy.notSupported)
                }
            case .counts(let counts) where counts.isEmpty:
                LookBrowserLine(symbol: "checkmark.circle", tint: Theme.Look.ok, text: BrowsersCopy.nothingToClean,
                                value: "\(BrowsersCopy.count(counts.kept)) kept")
            case .counts(let counts):
                LookBrowserFigure(number: BrowsersCopy.count(counts.cookies), unit: counts.cookies == 1 ? "cookie" : "cookies",
                                  note: BrowsersCopy.staysSignedIn)
                LookBrowserBar(steps: LookSteps(parts: [LookSteps.Part(name: BrowsersCopy.trackers, value: Double(counts.trackers)),
                                                        LookSteps.Part(name: BrowsersCopy.notUsed, value: Double(counts.old))],
                                                tones: .ramp(.network), rest: LookSteps.Part(name: BrowsersCopy.kept, value: Double(counts.kept)),
                                                keepsOrder: true),
                               format: { BrowsersCopy.count(UInt64($0)) }, always: [BrowsersCopy.trackers, BrowsersCopy.notUsed, BrowsersCopy.kept])
                if counts.historyIsEmpty { LookBrowserLine(symbol: "info.circle", text: BrowsersCopy.noHistory) }
                LookBrowserLine(symbol: "clock", text: BrowsersCopy.historyOld, value: BrowsersCopy.count(counts.history),
                                note: "· \(BrowsersCopy.onThisMac)")
            }
        }
    }

    private var safariHistory: some View { LookBrowserSafariHistory(bundleID: profile.browser.bundleID) }

    /// The part's tick, nil where it cannot be ticked: a running browser, nothing to take, macOS refusing the read (B12).
    private func tick(_ part: BrowserPart) -> Binding<Bool>? {
        // While a scan runs the figures are not final: nothing is ticked or unticked (the button waits too).
        guard profile.canTick(part), !browsers.isScanning else { return nil }
        return Binding(get: { browsers.isTicked(part, of: profile) }, set: { _ in browsers.toggle(part, of: profile.key) })
    }
}

/// One part as a card (mock `.g.part`): the tick (the table rows' pick circle), the part's System Settings tile and name, then what the
/// part holds.
struct LookBrowserPart<Content: View>: View {
    let title: String
    /// The `.fill` symbol drawn white on the part's tile (DESIGN.md "macOS category icons are System Settings tiles").
    let symbol: String
    /// The part's own tile tone (`Theme.Look.browser…Tile`).
    let tone: Color
    let tick: Binding<Bool>?
    /// A figure at the head's end (the Browsers panel's Space total).
    var trailing: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(spacing: Theme.Space.s2) {
                if let tick {
                    Toggle(isOn: tick) { Text(title) }.toggleStyle(LookTickToggleStyle(pickCircle: true))
                        .help(tick.wrappedValue ? "Leave out" : "Include")
                }
                LookCategoryTile(symbol: symbol, tone: tone)
                Text(title).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let trailing { Text(trailing).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink2).numerals().lineLimit(1).fixedSize() }
            }
            .frame(minHeight: Theme.LookSize.smallControl)
            content
        }
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookCard()
    }
}

/// The part's figure with a smaller unit, and its quiet line (mock `.part .v`).
struct LookBrowserFigure: View {
    let number: String
    let unit: String
    let note: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text(number).font(Theme.number(.total)).foregroundStyle(Theme.Look.ink)
                if !unit.isEmpty { Text(unit).font(.scaled(.lead)).foregroundStyle(Theme.Look.ink3) }
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
            Text(note).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail).help(note)
        }
        .padding(.top, Theme.Space.s1)
    }
}

/// The part's stepped bar and its legend, one set (mock `.pbar`, `.lg`). `always` keeps a legend item that reads 0 (Privacy's three).
struct LookBrowserBar: View {
    let steps: LookSteps
    let format: (Double) -> String
    var always: [String] = []
    @State private var lit: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            LookSteppedBar(steps: steps, format: format, lit: $lit)
            LookLegend(items: items, packed: true, summary: true, lit: $lit)
        }
        .padding(.top, Theme.Space.s2)
    }

    private var items: [LookLegend.Item] {
        let shown = LookSteppedBar.legend(steps, format: format)
        guard !always.isEmpty else { return shown }
        let rest = steps.rest.map { [LookLegend.Item(name: $0.name, value: format($0.value), color: $0.tone)] } ?? []
        let drawn = shown + rest
        return always.map { name in
            drawn.first { $0.name == name } ?? LookLegend.Item(name: name, value: format(0), color: Theme.Look.track)
        }
    }
}

/// A line inside a part (mock `.hr`): a symbol, a sentence, then a figure and a quiet note at the end.
struct LookBrowserLine: View {
    let symbol: String
    var tint: Color = Theme.Look.ink2
    let text: String
    var value: String?
    var note: String?

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: symbol).font(.icon(.small, .value)).foregroundStyle(tint).frame(width: Theme.LookSize.logo)
                .accessibilityHidden(true)
            Text(text).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail).help(text)
            Spacer(minLength: Theme.Space.s2)
            if let value { Text(value).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).numerals().lineLimit(1).fixedSize() }
            if let note { Text(note).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1).fixedSize() }
        }
        .frame(minHeight: Theme.LookSize.cardButton)
        .accessibilityElement(children: .combine)
    }
}

/// The Full Disk Access line (mock `notReady` locked): the lock, what macOS withholds and the button that opens the app's guide.
struct LookBrowserAccessLine: View {
    let open: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: "lock").font(.icon(.medium, .value)).foregroundStyle(Theme.Look.warning).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(BrowsersCopy.accessTitle).font(.scaled(.base)).foregroundStyle(Theme.Look.ink)
                Text(BrowsersCopy.accessDetail).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            LookButton(title: BrowsersCopy.accessAction, height: Theme.LookSize.smallControl, action: open).fixedSize()
        }
        .padding(.horizontal, Theme.Space.card).padding(.vertical, Theme.Space.s2)
        .lookCard()
        .accessibilityElement(children: .contain)
    }
}

/// Safari's history is never edited (B18): the line points to Safari's own Clear History.
struct LookBrowserSafariHistory: View {
    let bundleID: String

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            LookBrowserLine(symbol: "clock", text: BrowsersCopy.safariHistory)
            LookButton(title: "Open Safari", height: Theme.LookSize.smallControl, bare: true) {
                if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                    NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
                }
            }
            .fixedSize()
        }
    }
}
