import AppKit
import SwiftUI
import TinyEngine

// The Storage toolbar, back gestures, return highlight and category tiles.

/// `‹` and the crumb (A11). Leading item of every Storage level's toolbar.
struct StorageLevelNav: View {
    let state: AppState

    var body: some View {
        let levels = state.storageLevels
        let crumbs = state.storageCrumbs
        HStack(spacing: Theme.Space.s2) {
            LookIconButton(symbol: "chevron.left", label: "Back", boxed: true, height: LookToolbarLayout.control) { state.storageBack() }
                .disabled(levels.atTop)
                .help(levels.atTop ? StorageNavCopy.atTop : StorageNavCopy.back(to: crumbs.dropLast().last?.name ?? StorageNavCopy.title))
                // Cmd-[ goes one level up from any level, as Finder's Back (A11). A disabled button takes no shortcut.
                .background {
                    Button("") { state.storageBack() }.keyboardShortcut("[", modifiers: .command).hidden().disabled(levels.atTop)
                        .accessibilityHidden(true)
                }
            if levels.atTop {
                Text(StorageNavCopy.title).font(.scaled(.heading, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1).fixedSize()
                    .accessibilityAddTraits(.isHeader)
            } else {
                // Compact: the middle steps fold into `…`, then only the level's own name; `‹` stays (A11).
                ViewThatFits(in: .horizontal) {
                    trail(crumbs.map(Optional.some))
                    trail(Self.shortened(crumbs))
                    trail(crumbs.last.map { [$0] } ?? [])
                }
                .accessibilityElement(children: .contain).accessibilityLabel("Storage path")
            }
        }
    }

    private func trail(_ steps: [StorageCrumb?]) -> some View {
        HStack(spacing: Theme.Space.s1) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                if index > 0 {
                    Image(systemName: "chevron.right").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
                }
                if let step { crumb(step) } else { Text("…").font(.scaled(.heading)).foregroundStyle(Theme.Look.ink3) }
            }
        }
        .fixedSize()
    }

    @ViewBuilder private func crumb(_ step: StorageCrumb) -> some View {
        let label = Text(step.name).font(.scaled(.heading, step.current ? .title : .text)).lineLimit(1)
            .foregroundStyle(step.current ? Theme.Look.ink : Theme.Look.ink3)
        if step.current {
            label.accessibilityAddTraits(.isHeader)
        } else {
            label.padding(.horizontal, Theme.Space.s1).frame(minHeight: LookToolbarLayout.control)
                .statsActivatable(cornerRadius: Theme.Radius.row) { state.openStorageCrumb(step) }
                .handCursor()
                .help("Back to \(step.name)")
                .accessibilityLabel("Back to \(step.name)")
        }
    }

    /// The disk, `…`, then the level above and the one shown, when the whole crumb does not fit.
    static func shortened(_ crumbs: [StorageCrumb]) -> [StorageCrumb?] {
        guard let first = crumbs.first, crumbs.count > 3 else { return crumbs.map(Optional.some) }
        return [first, nil] + crumbs.suffix(2).map(Optional.some)
    }
}

enum StorageNavCopy {
    static let title = "Storage"
    static let atTop = "You are at the top of Storage"
    static func back(to name: String) -> String { "Back to \(name)  ⌘[" }
}

/// A Storage level's toolbar: the nav, the status (the breakdown's `Getting full`), the level's controls, `⋯`, then the controls that
/// close the row (the Measure slot). The height and spacing are `LookPageToolbar`'s, so the page does not move between levels.
struct StorageLevelToolbar<Controls: View, Trailing: View>: View {
    let state: AppState
    var status: LookPageStatus?
    var menu: [LookMenuItem] = []
    @ViewBuilder var controls: Controls
    @ViewBuilder var trailing: Trailing
    @Environment(\.lookToolbarLeading) private var leading

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            StorageLevelNav(state: state).layoutPriority(1)
            LookStatusLine(status: status).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                .padding(.leading, Theme.Space.s1).frame(minWidth: 0, alignment: .leading).layoutPriority(-1)
            Spacer(minLength: Theme.Space.s3)
            HStack(spacing: Theme.Space.s2) {
                controls
                if !menu.isEmpty { LookMenuButton(items: menu, label: "More", boxed: true, height: LookToolbarLayout.control) }
                trailing
            }
            .fixedSize()
            .lookGlassGroup(spacing: Theme.Space.s2)
            .environment(\.lookGlassControls, true)
        }
        .frame(height: LookToolbarLayout.height)
        .padding(.leading, leading)
        .padding(.bottom, LookToolbarLayout.under)
        .accessibilityElement(children: .contain)
    }
}

extension StorageLevelToolbar where Trailing == EmptyView {
    init(state: AppState, status: LookPageStatus? = nil, menu: [LookMenuItem] = [], @ViewBuilder controls: () -> Controls) {
        self.state = state
        self.status = status
        self.menu = menu
        self.controls = controls()
        self.trailing = EmptyView()
    }
}

/// A two-finger swipe right (with "Swipe between pages" on) and the mouse's Back button go one level up (A11). Only events of this
/// view's window count, and only while `enabled`.
struct StorageBackGestures: NSViewRepresentable {
    let enabled: Bool
    let back: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.view = view
        context.coordinator.install()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.enabled = enabled
        context.coordinator.back = back
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) { coordinator.remove() }

    func makeCoordinator() -> Coordinator { Coordinator(enabled: enabled, back: back) }

    @MainActor final class Coordinator {
        var enabled: Bool
        var back: () -> Void
        weak var view: NSView?
        private var monitor: Any?

        init(enabled: Bool, back: @escaping () -> Void) {
            self.enabled = enabled
            self.back = back
        }

        func install() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .swipe, .scrollWheel]) { [weak self] event in
                let taken = MainActor.assumeIsolated { self?.handle(event) ?? false }
                return taken ? nil : event
            }
        }

        func remove() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// Whether the event was a way back, and taken.
        private func handle(_ event: NSEvent) -> Bool {
            guard enabled, let window = view?.window, event.window === window,
                  window.attachedSheet == nil, NSApp.modalWindow == nil else { return false }
            switch event.type {
            case .otherMouseDown where event.buttonNumber == Self.mouseBack:
                back()
                return true
            case .swipe where event.deltaX > 0:
                back()
                return true
            case .scrollWheel:
                guard event.phase == .began, NSEvent.isSwipeTrackingFromScrollEventsEnabled,
                      abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) * 2 else { return false }
                var done = false
                event.trackSwipeEvent(options: [.lockDirection, .clampGestureAmount], dampenAmountThresholdMin: 0, max: 1) { [weak self] amount, phase, complete, _ in
                    guard !done, phase == .ended || complete, amount >= 1 else { return }
                    done = true
                    MainActor.assumeIsolated {
                        if let self, self.enabled, self.view?.window?.attachedSheet == nil, NSApp.modalWindow == nil { self.back() }
                    }
                }
                return false
            default:
                return false
            }
        }

        /// The fourth mouse button, which browsers and Finder take as Back.
        static let mouseBack = 3
    }
}

/// The row just left, lit on the level shown again (A11): about a second, then it fades; under Reduce Motion it goes without a fade.
private struct StorageLitRow: ViewModifier {
    let levels: StorageLevels
    let id: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: Theme.Radius.listRow).fill(Theme.Look.litRow)
                    .overlay { RoundedRectangle(cornerRadius: Theme.Radius.listRow).strokeBorder(Theme.Look.litRowEdge) }
                    .opacity(levels.lit?.row == id ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .task(id: levels.lit) {
                guard let lit = levels.lit, lit.row == id else { return }
                try? await Task.sleep(for: .seconds(StorageLevels.litSeconds))
                guard !Task.isCancelled else { return }
                if reduceMotion {
                    levels.fade(lit)
                } else {
                    withAnimation(Theme.Motion.slow) { levels.fade(lit) }
                }
            }
    }
}

extension View {
    /// Lights this row when Storage comes back to it (A11).
    func storageLit(_ levels: StorageLevels, id: String) -> some View { modifier(StorageLitRow(levels: levels, id: id)) }
}

/// A macOS category's icon as System Settings › Storage draws it (A10, DESIGN.md "macOS category icons are System Settings tiles"): a white
/// `.fill` symbol on a grey rounded tile at the row-mark size. The tile is the one permanent box the rulebook allows here.
struct LookCategoryTile: View {
    let mark: Glyph
    var size = Theme.LookSize.rowMark
    /// A larger tile (Storage's first-run intro, A17) takes a larger glyph and corner.
    var glyph: TypeScale.Icon = .small
    var radius = Theme.Radius.row
    /// A page's identity tone in place of the grey: the sidebar's CLEAN rows, as
    /// System Settings' own sidebar tiles each item in its colour.
    var tone: Color?

    init(symbol: String, size: CGFloat = Theme.LookSize.rowMark, glyph: TypeScale.Icon = .small, radius: CGFloat = Theme.Radius.row,
         tone: Color? = nil) {
        self.init(glyph: .symbol(symbol), size: size, icon: glyph, radius: radius, tone: tone)
    }

    /// A glyph that is not an SF Symbol (Smart Clean's broom).
    init(glyph mark: Glyph, size: CGFloat = Theme.LookSize.rowMark, icon: TypeScale.Icon = .small, radius: CGFloat = Theme.Radius.row,
         tone: Color? = nil) {
        self.mark = mark
        self.size = size
        self.glyph = icon
        self.radius = radius
        self.tone = tone
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        GlyphImage(mark, icon: glyph, weight: .semibold).foregroundStyle(Theme.Look.onFill)
            .frame(width: size, height: size)
            .background {
                // One style for every tile (owner 2026-12-08): the tone at the top, 28% black at the foot, a 1 pt white highlight on the top edge.
                let base = tone ?? Theme.Look.tileNeutral
                shape.fill(base)
                    .overlay(LinearGradient(colors: [.clear, Theme.Look.tileFootShade], startPoint: .top, endPoint: .bottom), in: shape)
                    .overlay {
                        shape.strokeBorder(LinearGradient(colors: [Theme.Look.tileHighlight, .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.2)),
                                           lineWidth: 1)
                    }
            }
            .accessibilityHidden(true)
    }
}

/// A breakdown row's icon (A10): the group's tile; iCloud Drive's own icon read on this Mac; `Not measured`'s state icon, no tile.
struct LookStorageGroupIcon: View {
    let kind: LookDiskRow.Kind
    var warning = false
    var complete = false

    var body: some View {
        switch kind {
        case .group(.iCloudDrive):
            if let icon = LookStorageGroupIcons.iCloud {
                Image(nsImage: icon).resizable().interpolation(.high).frame(width: Theme.LookSize.rowMark, height: Theme.LookSize.rowMark)
                    .accessibilityHidden(true)
            } else {
                LookCategoryTile(symbol: "icloud.fill", tone: Theme.Look.storageTile(.iCloudDrive))
            }
        case .group(let group):
            LookCategoryTile(symbol: LookStorageGroupIcons.tileSymbol(group), tone: Theme.Look.storageTile(group))
        case .gap:
            Image(systemName: warning ? "exclamationmark.circle" : complete ? "checkmark.circle" : "lock")
                .font(.icon(.medium)).foregroundStyle(warning ? Theme.Look.warning : complete ? Theme.Look.ok : Theme.Look.ink2)
                .frame(width: Theme.LookSize.rowMark, height: Theme.LookSize.rowMark).accessibilityHidden(true)
        }
    }
}

@MainActor enum LookStorageGroupIcons {
    /// System Settings › Storage's symbols, filled (A10). The App Store's "A" is not used: Apple reserves it for the App Store.
    static func tileSymbol(_ group: FfiDiskGroup) -> String {
        switch group {
        case .applications: "square.grid.2x2.fill"
        case .documents: "doc.fill"
        case .developer: "hammer.fill"
        case .iCloudDrive: "icloud.fill"
        case .otherUsers: "person.2.fill"
        case .macOs: "laptopcomputer"
        case .systemData: "gearshape.fill"
        }
    }

    /// The iCloud app's own icon, read once from this Mac; nil where macOS has no iCloud app, and the tile draws instead. No Apple image
    /// ships in TinySift.
    static let iCloud: NSImage? = {
        let path = "/System/Library/CoreServices/iCloud.app"
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return NSWorkspace.shared.icon(forFile: path)
    }()
}
