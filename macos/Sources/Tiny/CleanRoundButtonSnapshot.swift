#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The round button's states (RD1–RD8), drawn from fixed meter values at fixed instants
/// so a render is repeatable: ready (three screens, one screen, Review, Scan), cleaning at 30% and 60%, done, and a partial run.
/// A scene render, not the running app; add `-light` for the light appearance.
enum CleanRoundButtonScene: String, CaseIterable {
    case ready = "round-button-ready"
    case cleaning = "round-button-cleaning"
    case done = "round-button-done"
    case partial = "round-button-partial"
}

private enum RoundButtonFixture {
    static let start = Date(timeIntervalSince1970: 1_000)
    /// Long after the start, so the pace never holds the level back.
    static let later = start.addingTimeInterval(30)
    static let mb: UInt64 = 1_000_000

    /// Caches & Logs 600 MB in two items, Developer 300 MB, Files & Trash 100 MB.
    static func preview() -> FfiPreview {
        func item(_ id: String, _ category: String, _ size: UInt64) -> FfiPreviewItem {
            FfiPreviewItem(candidateId: id, categoryId: category, path: "/u/\(id)", sizeBytes: size * mb, risk: .safe, covers: [], permanent: true,
                           needsAdmin: false)
        }
        let items = [item("a", "user-caches", 300), item("b", "user-caches", 300), item("c", "cargo", 300), item("d", "trash", 100)]
        return FfiPreview(previewId: "p", items: items, excluded: [], bytesSelected: 1_000 * mb, expiresInSeconds: 900, bytesToFree: 1_000 * mb,
                          bytesToFreeIsUpperBound: false, bytesToTrash: 0, bytesRequested: 0, bytesNeedingAdmin: 0)
    }

    /// The meter after the engine named the first `named` items (the last of them is still in progress).
    static func meter(named: Int) -> CleanRunMeter {
        var meter = CleanRunMeter(preview: preview(), startedAt: start)
        for (index, id) in ["a", "b", "c", "d"].prefix(named).enumerated() {
            meter = meter.folding(FfiProgress(operation: "trash", completed: UInt64(index), total: 4, message: "/u/\(id)"))
        }
        return meter
    }

    static func finished(failing: Set<String> = []) -> CleanRunMeter {
        let report = FfiRemovalReport(
            results: ["a", "b", "c", "d"].map { id in
                FfiRemovalResult(candidateId: id, categoryId: "x", path: "/u/\(id)", sizeBytes: 0,
                                 outcome: failing.contains(id) ? .failed(reason: .deleteFailed, detail: "Directory not empty", sourceStillPresent: true) : .deleted)
            },
            bytesSelected: 1_000 * mb, bytesFreed: 0, bytesFreedIsUpperBound: false, bytesMovedToTrash: 0, deletedCount: 0, movedCount: 0, failedCount: 0,
            skippedCount: 0, notAttemptedCount: 0, stopped: nil, bytesRequested: 0, authenticationCancelled: false)
        return meter(named: 4).folding(FfiProgress(operation: "trash", completed: 4, total: 4, message: "Done")).settled(by: report)
    }

    static let threeScreens = CleanRoundRing.arcs(roundBytes: [.cachesLogs: 600 * mb, .developer: 300 * mb, .filesTrash: 100 * mb])
    static let oneScreen = CleanRoundRing.arcs(roundBytes: [.developer: 300 * mb])
}

struct CleanRoundButtonSceneView: View {
    let scene: CleanRoundButtonScene

    var body: some View {
        HStack(spacing: 56) {
            switch scene {
            case .ready:
                button(.label("Clean", detail: "1 GB"), arcs: RoundButtonFixture.threeScreens)
                button(.label("Clean", detail: "300 MB"), arcs: RoundButtonFixture.oneScreen)
                button(.label("Review"))
                button(.label("Scan"))
            case .cleaning:
                button(.label("Clean"), run: RoundButtonFixture.meter(named: 2))
                button(.label("Clean"), run: RoundButtonFixture.meter(named: 3))
            case .done:
                button(.label("Clean"), run: RoundButtonFixture.finished(), checked: true)
            case .partial:
                button(.label("Clean"), run: RoundButtonFixture.finished(failing: ["b"]), checked: true)
            }
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Look.page)
        .foregroundStyle(Theme.text)
    }

    private func button(_ face: CleanRoundButton.Face, arcs: [CleanRoundRing.Arc] = [], run: CleanRunMeter? = nil, checked: Bool = false) -> some View {
        CleanRoundButton(placement: .docked, face: face, arcs: arcs, run: run, checked: checked, at: RoundButtonFixture.later,
                         accessibilityLabel: "Clean") {}
    }
}

extension Main {
    @MainActor static func renderCleanRoundButton(_ scene: CleanRoundButtonScene, to url: URL) async throws {
        try await render(CleanRoundButtonSceneView(scene: scene), size: NSSize(width: 760, height: 220), to: url)
        print("Rendered \(scene.rawValue) to \(url.path)")
    }
}
#endif
