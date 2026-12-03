import SwiftUI
import TinyEngine

// Storage Explorer's first level in look v2 (D9, WF9 to WF13): the summary card over the breakdown of
// the startup disk, beside the picked row's card. Opening the page never measures; `Measure Disk` (the toolbar's filled button before any
// result) and `Measure Again` do. A folder item opens in Storage Explorer as a folder scan; the disk's crumb brings this level back.

extension LookStoragePage {
    /// The page shows the disk's groups until a folder is opened (D9).
    var showsDisk: Bool { state.breakdown.showsDisk }

    func diskLevel() -> some View {
        let open: ((String) -> Void)? = state.storage.scanBlocked ? nil : { openFolder($0) }
        return LookDiskLevel(state: state, permissions: permissions, picked: $diskPicked, openFolder: open) { diskMessage(used: $0) }
    }

    /// The ⋯ menu's way back to the disk from any folder state, a stopped or failed scan included (build review finding 1).
    var wholeDiskItem: LookMenuItem { LookMenuItem(title: "Show Whole Disk") { showDisk() } }

    /// Before any result, or a failure with none (WF13): the same words and controls as Storage Explorer's scan.
    @ViewBuilder func diskMessage(used: UInt64?) -> some View {
        let breakdown = state.breakdown
        let again = LookFolderAction(title: "Try Again", symbol: "arrow.clockwise", enabled: !breakdown.blocked, help: breakdown.heldReason) {
            breakdown.measure()
        }
        switch breakdown.phase {
        case .failed(let message) where message == DiskBreakdownState.busyMessage:
            LookMessageCard(symbol: "info.circle", tint: Theme.Look.ink2, title: "Another operation is running",
                            text: "Nothing was measured. Measure again when it finishes.", actions: [again]) { EmptyView() }
        case .failed(let message):
            LookMessageCard(symbol: "xmark.octagon.fill", tint: Theme.Look.critical, title: "The measurement couldn’t finish",
                            text: "“\(DiskBreakdownState.failureDetail(message))” Nothing from the unfinished walk is shown.", actions: [again]) { EmptyView() }
        case .idle, .measuring:
            LookMessageCard(symbol: "internaldrive", tint: Theme.Look.ink3,
                            title: used.map { "See what holds the \(ResourceFormat.fileBytes($0)) in use" } ?? "See what fills the disk",
                            text: LookDiskBreakdownCopy.reads, actions: []) { EmptyView() }
        }
    }

    /// A folder item of a group (WF11): Storage Explorer opens it as a folder scan, the disk's level kept for the crumb.
    func openFolder(_ path: String) {
        guard !state.storage.scanBlocked else { return }
        picked = nil
        // Opening the folder leaves the disk's level (`StorageState.onFolder`).
        state.storage.openFolder(path)
    }

    /// The disk's crumb in a folder: the breakdown again, its result kept (D9).
    func showDisk() {
        state.breakdown.showsDisk = true
        query = ""
        searching = false
    }

    /// Before any result the toolbar's one filled button measures the disk (WF9).
    func diskPrimary() -> LookToolbarPrimary? {
        let breakdown = state.breakdown
        guard breakdown.result == nil, !breakdown.isMeasuring else { return nil }
        return LookToolbarPrimary(title: "Measure Disk", symbol: "internaldrive", enabled: !breakdown.blocked, help: breakdown.heldReason) {
            breakdown.measure()
        }
    }

    /// The ⋯ menu at the disk's level: the folder scans that used to start the page (WF9).
    /// Before the first scan after a skipped permission step, `Scan Home Folder` opens the folder level unscanned, whose toolbar asks first
    /// (R7: a menu item cannot become two buttons).
    func diskMenu() -> [LookMenuItem] {
        let storage = state.storage
        let breakdown = state.breakdown
        let asks = permissions?.asksBeforeScan == true
        return [LookMenuItem(title: "Scan Home Folder", enabled: !storage.scanBlocked) {
                    if asks { breakdown.showsDisk = false } else { _ = storage.scan(NSHomeDirectory()) }
                },
                LookMenuItem(title: "Choose Folder…", enabled: !storage.scanBlocked) { StorageFolderPicker.choose(then: storage) }]
    }
}

/// The disk's level (D9): the summary over the list of groups, beside the picked row's card, and the failure toast.
struct LookDiskLevel<Message: View>: View {
    let state: AppState
    let permissions: PermissionsState?
    @Binding var picked: String?
    /// nil while Storage's scan slot is held elsewhere: a folder item cannot open now.
    let openFolder: ((String) -> Void)?
    @ViewBuilder let message: (UInt64?) -> Message

    var body: some View {
        GeometryReader { geometry in
            HStack(alignment: .top, spacing: LookFrame.columns) {
                left.frame(maxHeight: .infinity, alignment: .top)
                right
                    .frame(width: LookStorageLayout.detailWidth(in: geometry.size.width), alignment: .top)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .lookFloatingNotice { toast }
        // One read of the permission when the level shows and when a result lands, so Grant and Measure Again follow what macOS says
        // now (build review finding 5); the probe opens one folder and never prompts.
        .task(id: breakdown.result?.at) { _ = await permissions?.refresh([.fullDiskAccess]).value }
    }

    private var breakdown: DiskBreakdownState { state.breakdown }
    private var report: FfiDiskBreakdown? { breakdown.result?.report }
    private var measuring: Bool { breakdown.isMeasuring }
    private var used: UInt64? { state.storage.diskCapacity.flatMap(StorageState.usedBytes) }
    private var diskName: String { state.storage.diskCapacity.map(StorageState.diskTitle) ?? "Startup disk" }
    private var rows: [LookDiskRow] {
        LookDiskRows.rows(report, measuring: measuring, measuredWithAccess: breakdown.result?.measuredWithAccess ?? false)
    }
    private var pick: LookDiskRow? { LookDiskRows.picked(picked, in: rows) }
    private var gap: LookDiskGap? {
        breakdown.result.map { LookDiskGap(report: $0.report, accessObserved: accessObserved, measuredWithAccess: $0.measuredWithAccess) }
    }

    private var accessObserved: Bool {
        guard let permissions else { return false }
        if case .observed = permissions.observation(.fullDiskAccess) { return true }
        return false
    }

    private var left: some View {
        let capacity = LookCapacity(capacity: state.storage.capacity, report: nil, cells: [], sameVolume: false)
        let bar = LookDiskBar.bar(report, measuring: measuring, capacity: capacity)
        return VStack(spacing: LookFrame.gap) {
            LookStorageSummaryCard(capacity: capacity, diskName: diskName, bar: bar)
            list
        }
    }

    @ViewBuilder private var list: some View {
        if report == nil, !measuring {
            message(used)
        } else {
            LookDiskList(state: breakdown, diskName: diskName, used: used, rows: rows, picked: pick?.id, measureInDetail: measureInDetail) {
                picked = $0
            }
        }
    }

    private var measureInDetail: Bool { pick?.kind == .gap && gap?.action == .measureAgain && !measuring }

    private var right: some View {
        let breakdown = breakdown
        let permissions = permissions
        return LookDiskDetailCard(content: content, openFolder: measuring ? nil : openFolder, measureHeld: breakdown.heldReason,
                                  grantAccess: { permissions?.showGuide(.fullDiskAccess) }, measureAgain: { breakdown.measure() })
    }

    private var content: LookDiskDetailCard.Content {
        guard let pick, let report, !measuring else { return .waiting(measuring ? "Measuring…" : "Nothing measured yet") }
        switch pick.kind {
        case .gap:
            guard let gap else { return .waiting("Nothing measured yet") }
            return .gap(gap)
        case .group(let group):
            guard let found = report.groups.first(where: { $0.group == group }) else { return .waiting("Nothing measured yet") }
            return .group(found)
        }
    }

    /// A failed Measure Again over an earlier result: the result stays, the failure floats over the page's foot (WF13).
    @ViewBuilder private var toast: some View {
        let breakdown = breakdown
        if let toast = breakdown.toast {
            LookFloatingNotice(mark: .critical, title: "The measurement couldn’t finish", detail: DiskBreakdownState.failureDetail(toast),
                               dismiss: { breakdown.dismissToast() })
        }
    }
}

enum LookDiskBreakdownCopy {
    static let reads = "TinySift measures every group of the disk and names what it could not read. Opening this screen never starts it, and nothing is moved or deleted."
}
