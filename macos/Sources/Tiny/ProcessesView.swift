import SwiftUI

struct ProcessesView: View {
    @Bindable var state: AppState
    var startsPolling = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        window
        .frame(minWidth: Self.minimumWidth, minHeight: Self.minimumHeight)
        .background { WindowShell().ignoresSafeArea() }
        .environment(\.lookActive, lookPage)
        .environment(\.lookSearchShowing, state.searchIsShowing)
        .tint(Theme.accentFill)
        .foregroundStyle(Theme.text)
        // The search modal over the whole window, sidebar included, while the search region is on (SR1).
        .overlay { if state.searchIsShowing { SearchModal(state: state) } }
        .permissionSheet(state.permissions)
        // NL-U66: the new look is dark only. Outside the modal and the sheet, so they draw dark too; the window itself, its sheets and
        // the confirmation take the dark appearance from `WindowAppearance`, so AppKit's menus and scrollers match.
        .environment(\.colorScheme, .dark)
        // The Look setting's material, outside the modal and the sheet too, so the whole window follows it.
        .lookMaterialRoot(state.settings)
        .onChange(of: state.actions.pending?.id) { _, id in
            // The popover shows its own Quit's question above itself (UG-PO8).
            guard id != nil, let request = state.actions.pending, request.asker == .window else { return }
            guard let window = ConfirmDialog.hostWindow() else {
                state.actions.confirmationUnavailable()
                return
            }
            ConfirmDialog.present(request, on: window, actions: state.actions)
        }
        .task {
            guard startsPolling else { return }
            state.startSampling()
        }
        // This window's own occlusion, never the app's: the popover is a window too, and opening it must not count as the
        // main window showing.
        .background(WindowOnScreenReader { onScreen in if startsPolling { state.visible = onScreen } })
        // The startup-disk tile and the Storage hero read capacity on its own slow interval, only while they are on screen.
        .task(id: watchesCapacity) { if watchesCapacity { await state.storage.watchCapacity() } }
        .task(id: watchesLimits) { if watchesLimits { await state.watchLimits() } }
        // Process energy is read only while the Battery screen is open on a window that reads (R9): the baseline starts there, each
        // sample ranks against it, and leaving, hiding, sleeping or closing the window drops it. A scene render reads nothing.
        .onChange(of: state.batteryWindowWanted, initial: true) { if startsPolling { state.syncBatteryWindow() } }
        .onChange(of: state.batteryScreenStranded, initial: true) { if startsPolling { state.leaveBatteryIfUnlisted() } }
        .background { if startsPolling, state.batteryWindowWanted { BatteryWindowDriver(state: state) } }
        .onAppear { if startsPolling { state.syncBatteryWindow() } }
        .onDisappear { state.stopBatteryWindow() }
    }

    /// The widget board in place of the sidebar window while its switch is on (development builds only; spec 2026-12-13-widget-board).
    /// The board is the Overview screen: a tile opens another page in the sidebar window, and its Overview row comes back.
    @ViewBuilder private var window: some View {
        if WidgetBoardSwitch.isOn, state.screen == .overview {
            BoardWindow(state: state)
                .overlay(alignment: .bottom) { actionToast }
                .animation(reduceMotion ? nil : Theme.Motion.base, value: state.actions.banner)
                .ignoresSafeArea(.container, edges: .top)
        } else {
            // Look v2: the Hide Sidebar button beside the window buttons, and ⌘F on the window (LV-B2; spec section 5).
            frame.lookWindowChrome(state: state)
        }
    }

    /// The window's frame (mock diff S1, `LookWindowChrome.swift`): the page fills the window up to its top edge, under the window
    /// buttons' band, and the sidebar is a floating card over it.
    private var frame: some View {
        HStack(spacing: 0) {
            if state.drawsSidebar { LookSidebar(state: state).transition(.move(edge: .leading)) }
            // The page's own margin is the gap after the card (mock `.nct`, which starts at the card's trailing edge).
            page
                // A page without the page toolbar keeps clear of the window buttons, as under the titlebar before.
                .padding(.top, state.screen.drawsPageToolbar ? 0 : LookToolbarLayout.height)
        }
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                LookWindowFill()
                LookWindowDragArea().frame(height: LookToolbarLayout.height)
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    /// The page, its toast and its compact width, apart from the frame around it.
    private var page: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: ResourceLayout.gap) {
                    // Clean, Storage and Apps draw the same header themselves, so their actions sit beside it.
                    if let page = state.newLookPage(for: state.screen) {
                        // The new look: the page draws its own margins and surface.
                        NewLookPageView(state: state, page: page)
                    } else if state.screen == .projects {
                        LookProjectsPage(state: state)
                    } else if state.screen == .docker {
                        LookDockerPage(state: state)
                    } else if state.screen == .smartClean {
                        CleanFlowScreen(state: state, kind: .smartClean)
                    } else if state.newStatsPage == .agents {
                        // The Agents page by role, in every build (StatsPagesSwitch).
                        AgentsBoardPage(state: state)
                    } else {
                        // A screen no page draws (Network and Battery are listed nowhere): its title until the stranded-screen guard
                        // sends the window back to Overview.
                        ScreenHeader(title: state.screen.rawValue, subtitle: state.screenSubtitle) { EmptyView() }
                    }
                }
                // Each screen is its own view, so choosing one replaces the last at once and fades the new one in.
                .screenEntry().id(state.screen)
                .environment(\.windowVisible, state.windowReads)
                .padding(lookPage ? 0 : Theme.Space.gap)
            }
            // An action's outcome floats over the page as a toast, so it never pushes the page's layout up.
            .overlay(alignment: .bottom) { actionToast }
            .animation(reduceMotion ? nil : Theme.Motion.base, value: state.actions.banner)
            .environment(\.windowCompact, geometry.size.width - 2 * Theme.Space.gap < WindowLayout.compactWidth)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var actionToast: some View {
        if state.drawsActionToast, let banner = state.actions.banner {
            ActionToast(banner: banner) { state.actions.dismissNotice() }
                // Its × and its text are about the action just done: a press on it leaves an open detail panel open.
                .keepsEveryDetailPanelOpen()
                .padding(Theme.Space.s5)
                .transition(.footRise(reduceMotion: reduceMotion))
        }
    }

    /// A new-look page is on screen.
    private var lookPage: Bool { state.newLookPage(for: state.screen) != nil }

    /// Scopes `state.sampledAt` observation to the Battery screen so the root window view
    /// does not re-evaluate on every 2 s tick when Battery is not active.
    private struct BatteryWindowDriver: View {
        let state: AppState

        var body: some View {
            Color.clear
                .onChange(of: state.sampledAt) { state.refreshBatteryWindow() }
        }
    }

    private var watchesCapacity: Bool { startsPolling && state.windowReads && (WidgetBoardSwitch.isOn || state.screen == .overview || state.screen == .storage || state.screen == .largeFiles) }

    private var watchesLimits: Bool { startsPolling && state.limitsOnScreen }

    /// Resizing the labelled sidebar reflows content without growing the window. The board keeps this minimum too: at it APPS wraps
    /// below TOOLS and the strips scroll (spec 2026-12-13-widget-board, D42, D52).
    static var minimumWidth: CGFloat { WindowLayout.minimumWidth }
    /// The board opens at its own size (spec 2026-12-13-widget-board, D49); the sidebar window keeps the landscape default.
    static var defaultWidth: CGFloat { WidgetBoardSwitch.isOn ? BoardLayout.defaultWindow(listed: NavigationSections.listed).width : WindowLayout.defaultWidth }
    /// The board's four rows never scroll in a wide window at its minimum height (D49, D52).
    static var minimumHeight: CGFloat { WidgetBoardSwitch.isOn ? max(WindowLayout.minimumHeight, BoardLayout.height(rows: 4)) : WindowLayout.minimumHeight }
    static var defaultHeight: CGFloat { WidgetBoardSwitch.isOn ? BoardLayout.defaultWindow(listed: NavigationSections.listed).height : WindowLayout.defaultHeight }
}

/// The window around the panel, the sidebar included. Dark: solid Charcoal, one step darker than the panel (2026-11-10).
/// Light: the system sidebar glass, blurring the desktop behind the window. Liquid Glass: the `shell` role on every page.
struct WindowShell: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.lookActive) private var lookActive
    @Environment(\.lookMaterial) private var material

    var body: some View {
        if lookActive || material == .glass { Color.clear.lookSurface(.shell, in: Rectangle()) } else if scheme == .dark { Color(nsColor: Theme.charcoalWindow) } else { WindowGlass() }
    }
}

/// The window's glass: the system sidebar material behind the window, greyed while the window is inactive, as in Finder.
private struct WindowGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
