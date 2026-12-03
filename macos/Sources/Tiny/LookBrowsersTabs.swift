import AppKit
import SwiftUI
import TinyEngine

// A browser's open tabs and its whole memory and CPU on the Browsers page (B3, B14, B22, B26; R9,
// R10; task 09). Mock `tabsBlock`, `usage`;
// `extra.css` `.xr.tb`, `.gate`, `.use`. The card lists the browser's tabs (all its profiles share them), title over host, five then
// `N more` in place, each with a Close that acts at once (Undo in the notice, B14). macOS is asked only from `Allow…` (B22); a refusal
// points to Settings. Firefox says it cannot be listed; Opera has no card yet (B26). No tab shows a figure (B3).
//
// Public API
//   LookBrowserTabs(browser:tabs:)       the Open tabs card; nothing for a browser with no tab list
//   LookBrowserUsage(usage:)             the head's memory with its bar of the Mac's RAM, then CPU (mock `.use`)

struct LookBrowserTabs: View {
    let browser: BrowserIdentity
    let tabs: BrowserTabsState

    private var target: BrowserTabsTarget { BrowserTabsTarget(kind: browser.kind, bundleID: browser.bundleID, name: browser.shortName) }

    var body: some View {
        switch browser.kind.tabSupport {
        case .none:
            EmptyView()
        case .firefox:
            card(count: nil) { LookBrowserLine(symbol: "info.circle", text: BrowsersCopy.firefoxTabs) }
        case .scriptable:
            card(count: count) { content }
                // Reading what macOS would answer asks nothing; the list follows only when it already allows it (B22).
                .task(id: Opening(kind: browser.kind, running: browser.isRunning)) {
                    if browser.isRunning { await tabs.open(target)?.value }
                }
                // Back from System Settings: look again, still without asking.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    guard browser.isRunning else { return }
                    switch tabs.phase(browser.kind) {
                    case .denied?, .needsAccess?, .notRunning?: tabs.open(target)
                    default: break
                    }
                }
        }
    }

    private struct Opening: Equatable {
        let kind: FfiBrowserKind
        let running: Bool
    }

    private var count: String? {
        guard browser.isRunning, case .loaded(let list)? = tabs.phase(browser.kind) else { return nil }
        return BrowsersCopy.tabsCount(list.count, in: browser.shortName)
    }

    @ViewBuilder private var content: some View {
        if !browser.isRunning {
            LookBrowserLine(symbol: "info.circle", text: BrowsersCopy.notOpen(browser.shortName))
        } else {
            switch tabs.phase(browser.kind) {
            case nil, .checking?, .loading?:
                LookBrowserLine(symbol: "arrow.clockwise", text: BrowsersCopy.readingTabs)
            case .needsAccess?, .asking?:
                LookBrowserTabsGate(title: BrowsersCopy.allowTitle(browser.shortName), detail: BrowsersCopy.allowDetail,
                                    action: BrowsersCopy.allowAction, pending: tabs.phase(browser.kind) == .asking) { tabs.allow(target) }
            case .denied?:
                LookBrowserTabsGate(title: BrowsersCopy.deniedTitle(browser.shortName), detail: BrowsersCopy.deniedDetail(browser.shortName),
                                    action: BrowsersCopy.accessAction, pending: false) {
                    NSWorkspace.shared.open(PermissionKind.finderAutomation.settingsURL)
                }
            case .notRunning?:
                LookBrowserLine(symbol: "info.circle", text: BrowsersCopy.notOpen(browser.shortName))
            case .failed(let message)?:
                problem(message, retry: true)
            case .loaded(let list)?:
                if list.isEmpty {
                    LookBrowserLine(symbol: "info.circle", text: BrowsersCopy.noTabs)
                } else {
                    rows(list)
                }
                if let line = tabs.problems[browser.kind] { problem(line.text, retry: line.refresh, label: BrowsersCopy.refresh) }
            }
        }
    }

    private func rows(_ list: [BrowserTab]) -> some View {
        let open = tabs.expanded.contains(browser.kind)
        let shown = open ? list : Array(list.prefix(BrowserTabsState.shown))
        return VStack(alignment: .leading, spacing: 0) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(shown) { tab in
                    LookBrowserTabRow(tab: tab, closing: tabs.closing.contains(tab.address), enabled: tabs.canClose(browser.kind)) {
                        tabs.close(tab, in: target)
                    }
                }
            }
            if list.count > BrowserTabsState.shown {
                LookButton(title: open ? BrowsersCopy.fewer : BrowsersCopy.moreTabs(list.count - BrowserTabsState.shown),
                           height: Theme.LookSize.smallControl, bare: true) { tabs.toggleExpanded(browser.kind) }
                    .fixedSize()
            }
        }
    }

    private func problem(_ message: String, retry: Bool, label: String = BrowsersCopy.tryAgain) -> some View {
        HStack(spacing: Theme.Space.s2) {
            LookBrowserLine(symbol: "exclamationmark.circle", tint: Theme.Look.warning, text: message)
            if retry {
                LookButton(title: label, height: Theme.LookSize.smallControl, bare: true) { tabs.open(target) }.fixedSize()
            }
        }
    }

    private func card(count: String?, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: "square.on.square").font(.icon(.small, .value)).foregroundStyle(Theme.Look.ink2).accessibilityHidden(true)
                Text(BrowsersCopy.tabsTitle).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).accessibilityAddTraits(.isHeader)
                if let count { Text(count).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).numerals().lineLimit(1) }
                Spacer(minLength: 0)
            }
            .frame(minHeight: Theme.LookSize.smallControl)
            content()
        }
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lookCard()
    }
}

/// One tab (mock `.xr.tb`): the shared page symbol (no favicon is read), the title over its host, and Close. A long title is cut and
/// shown whole on hover.
private struct LookBrowserTabRow: View {
    let tab: BrowserTab
    let closing: Bool
    /// Off while another action holds the app's guard, or this browser's list is read again after a close.
    let enabled: Bool
    let close: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            // A stand-in for the site's icon: TinySift reads no favicon (FE-K3: a library symbol, not a drawn one).
            Image(systemName: "globe").font(.icon(.medium)).foregroundStyle(Theme.Look.ink3).frame(width: Theme.LookSize.logo)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(tab.name).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                Text(tab.host).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help([tab.name, tab.url].joined(separator: "\n"))
            .accessibilityElement(children: .combine)
            ZStack {
                if closing {
                    ProgressView().controlSize(.small).accessibilityLabel("Closing")
                } else {
                    LookIconButton(symbol: "xmark", label: BrowsersCopy.closeLabel(tab.name), action: close).disabled(!enabled)
                        .help(enabled ? BrowsersCopy.closeTab : CleanCopy.waitForAction)
                }
            }
            .frame(width: Theme.LookSize.iconButton, height: Theme.LookSize.iconButton)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.LookSize.tableRow)
        .background(hovering ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .padding(.horizontal, -Theme.Space.s2)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
    }
}

/// The Automation line (mock `.gate`): a lock in the warning colour, what is missing and what to do, and its one button.
private struct LookBrowserTabsGate: View {
    let title: String
    let detail: String
    let action: String
    /// macOS's prompt is up: the button waits where the person pressed it (FE-L2).
    let pending: Bool
    let perform: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: "lock").font(.icon(.medium, .value)).foregroundStyle(Theme.Look.warning).frame(width: Theme.LookSize.logo)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.scaled(.base)).foregroundStyle(Theme.Look.ink)
                Text(detail).font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            ZStack {
                // The button keeps its place while macOS asks, so nothing beside it moves (FE-L1).
                LookButton(title: action, height: Theme.LookSize.smallControl, action: perform).fixedSize().opacity(pending ? 0 : 1)
                    .disabled(pending)
                if pending { ProgressView().controlSize(.small).accessibilityLabel("Waiting for macOS") }
            }
        }
        .padding(.vertical, Theme.Space.s1)
        .frame(minHeight: Theme.LookSize.tableRow)
    }
}

/// The head's figures (mock `.use`): memory, its share of the Mac's RAM as a small bar in Memory's tone, then CPU. The exact words are in
/// the tooltip and for VoiceOver.
struct LookBrowserUsage: View {
    let usage: BrowserUsage

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            if let memory = usage.memory {
                Image(systemName: "memorychip").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
                Text(memory).font(.scaled(.second)).foregroundStyle(Theme.Look.ink2).numerals()
                if let share = usage.memoryShare {
                    LookBar(share: share, color: Theme.Look.part(0, of: .memory)).frame(width: LookBrowsersMetrics.usageBar)
                }
            }
            if let cpu = usage.cpu {
                Image(systemName: "cpu").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
                Text(cpu).font(.scaled(.second)).foregroundStyle(Theme.Look.ink2).numerals()
            }
        }
        .lineLimit(1)
        .fixedSize()
        .help(spoken)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String { BrowsersCopy.usage(memory: usage.memory, cpu: usage.cpu) }
}
