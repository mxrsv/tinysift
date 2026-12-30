import SwiftUI

struct ProcessesView: View {
    @Bindable var state: AppState
    var startsPolling = true
    /// Settings as the main window's second tab draws it; nil (scenes) leaves the tab empty.
    var settingsPage: (() -> AnyView)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        window
        .frame(minWidth: Self.minimumWidth, minHeight: Self.minimumHeight)
        .background { WindowShell(behindBoard: true).ignoresSafeArea() }
        .environment(\.lookActive, true)
        .environment(\.lookSearchShowing, state.searchIsShowing)
        .tint(Theme.accentFill)
        .foregroundStyle(Theme.text)
        // The search modal over the whole window while the search region is on (SR1); with its commands, Search opens on the board's field (D340).
        .overlay { if state.searchIsShowing, !state.searchHasCommands { SearchModal(state: state) } }
        .permissionSheet(
            state.permissions,
            relaunchActivity: {
                AppRelaunch.Activity(actionRunning: state.actions.isRunning, cleanBusy: state.clean.isBusy,
                                     writeElsewhere: state.clean.writeElsewhere(), scanElsewhere: state.clean.scanElsewhere())
            }
        )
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
        // The startup-disk tile reads capacity on its own slow interval, only while they are on screen.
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

    /// The widget board is the whole window (spec 2026-12-13-widget-board): a page it has no sheet for yet stays shut with a toast (D68).
    private var window: some View {
        BoardWindow(state: state, settingsPage: settingsPage)
            .overlay(alignment: .bottom) { actionToast }
            .animation(reduceMotion ? nil : Theme.Motion.base, value: state.actions.banner)
            .ignoresSafeArea(.container, edges: .top)
    }

    @ViewBuilder private var actionToast: some View {
        if state.drawsActionToast, let banner = state.actions.banner {
            ActionToast(banner: banner, dismiss: { state.actions.dismissNotice() }, showItems: { state.openInterrupted() })
                // Its × and its text are about the action just done: a press on it leaves an open detail panel open.
                .keepsEveryDetailPanelOpen()
                .padding(Theme.Space.s5)
                .transition(.footRise(reduceMotion: reduceMotion))
        }
    }

    /// Scopes `state.sampledAt` observation to the Battery screen so the root window view
    /// does not re-evaluate on every 2 s tick when Battery is not active.
    private struct BatteryWindowDriver: View {
        let state: AppState

        var body: some View {
            Color.clear
                .onChange(of: state.sampledAt) { state.refreshBatteryWindow() }
        }
    }

    private var watchesCapacity: Bool { startsPolling && state.windowReads }

    private var watchesLimits: Bool { startsPolling && state.limitsOnScreen }

    /// The board's minimum width: AGENTS wraps
    /// below SYSTEM with three limits, and the strips scroll (spec 2026-12-13-widget-board, D42, D52).
    static var minimumWidth: CGFloat { WindowLayout.minimumWidth }
    /// The board opens at its own size (spec 2026-12-13-widget-board, D49).
    static var defaultWidth: CGFloat { BoardLayout.defaultWindow(listed: NavigationSections.listed).width }
    /// The board's three rows never scroll in a wide window at its minimum height (D49, D52, D258).
    /// With the tabs a window dragged shorter than its three rows scrolls them.
    static var minimumHeight: CGFloat {
        BoardTabsSwitch.isOn ? WindowLayout.minimumHeight : max(WindowLayout.minimumHeight, BoardLayout.height(rows: BoardRowID.allCases.count))
    }
    static var defaultHeight: CGFloat { BoardLayout.defaultWindow(listed: NavigationSections.listed).height }
}

/// The window around the panel, the sidebar included. Dark: solid Charcoal, one step darker than the panel (2026-11-10).
/// Light: the system sidebar glass, blurring the desktop behind the window. Liquid Glass: the `shell` role on every page.
struct WindowShell: View {
    /// The board draws its own window material (`LookSurfaceRole.board(.window)`), so on Liquid Glass no second glass goes under it.
    var behindBoard = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.lookActive) private var lookActive
    @Environment(\.lookMaterial) private var material

    var body: some View {
        if behindBoard, material == .glass { Color.clear } else if lookActive || material == .glass { Color.clear.lookSurface(.shell, in: Rectangle()) } else if scheme == .dark { Color(nsColor: Theme.charcoalWindow) } else { WindowGlass() }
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
