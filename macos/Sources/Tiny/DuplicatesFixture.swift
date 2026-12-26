#if TINY_SNAPSHOTS
import Foundation
import TinyEngine

/// The Duplicates scenes' data (mock `mock/src/mock.js`): the mock's named groups and its seeded list, as core's records, under this
/// Mac's home so the page writes them `~/…`. Nothing is read from this Mac and nothing moves: `DisplayDuplicatesEngine` answers every
/// call. `typical` is the mock's 312 groups; `few` its four with the clone family; `worst` 5,000 groups with a 412,6 GB disk image, a
/// logo kept in 50 places and a path of more than 300 characters.
enum DuplicatesFixture {
    enum Data { case typical, few, worst }

    /// One group as the mock writes it: kind, extension, one copy's size in GB, its copies (path from the home, created y/m/d, clone
    /// mark), and core's K1 reason for the first copy, the keeper.
    struct Group {
        enum Clone { case none, ofKeeper, family }
        let id: String
        let kind: String
        let gigabytes: Double
        let copies: [(path: String, created: (Int, Int, Int), clone: Clone)]
        let reason: String
    }

    static let out = "not_in_downloads_or_backup", old = "oldest_copy", short = "shortest_path"

    private static func g(_ id: String, _ kind: String, _ gb: Double, _ copies: [(String, (Int, Int, Int), Group.Clone)], _ reason: String = out) -> Group {
        Group(id: id, kind: kind, gigabytes: gb, copies: copies.map { (path: $0.0, created: $0.1, clone: $0.2) }, reason: reason)
    }

    /// The mock's `NAMED`.
    static let named: [Group] = [
        g("g1", "video", 3.12, [("Movies/Exports/Vacation 2024 Edit.mov", (2025, 8, 14), .none), ("Downloads/Vacation 2024 Edit.mov", (2025, 8, 16), .none),
                                ("Desktop/To sort/Vacation 2024 Edit copy.mov", (2025, 9, 2), .none)]),
        g("g2", "archive", 1.84, [("Documents/Clients/Northwind/Figma-Assets-Q3.zip", (2025, 10, 3), .none), ("Downloads/Figma-Assets-Q3.zip", (2025, 10, 3), .none)]),
        g("g3", "photo", 0.95, [("Documents/Design/Design System.psd", (2025, 3, 11), .none),
                                ("Documents/Design/Archive/Design System.psd", (2025, 3, 11), .ofKeeper),
                                ("Desktop/Design System (1).psd", (2025, 6, 20), .none)], short),
        g("g4", "other", 0.62, [("Documents/Installers/Docker.dmg", (2025, 1, 9), .none), ("Downloads/Docker.dmg", (2025, 7, 30), .none),
                                ("Downloads/Docker (1).dmg", (2025, 11, 2), .none)]),
        g("g5", "video", 0.48, [("Movies/Screen Recordings/onboarding-walkthrough.mp4", (2025, 5, 2), .none), ("Desktop/onboarding-walkthrough.mp4", (2025, 5, 2), .none)]),
        g("g6", "document", 0.42, [("Documents/Talks/Pitch v7.key", (2025, 9, 18), .none), ("Documents/Talks/Old/Pitch v7.key", (2025, 9, 22), .none)]),
        g("g7", "other", 0.28, [("Music/Podcast/Ep 12 raw.mp3", (2025, 4, 1), .none), ("Downloads/Ep 12 raw.mp3", (2025, 4, 1), .none)]),
        g("g9", "video", 0.85, [("Movies/Edits/Interview cut.mov", (2025, 6, 2), .none), ("Downloads/Interview cut.mov", (2025, 6, 3), .family),
                                ("Desktop/Interview cut.mov", (2025, 6, 3), .family)]),
        g("g8", "document", 0.018, [("Documents/School/Thesis-final.pdf", (2024, 5, 30), .none), ("Downloads/Thesis-final (1).pdf", (2024, 6, 2), .none),
                                    ("Desktop/Thesis-final.pdf", (2024, 6, 2), .none), ("Documents/Backup/School/Thesis-final.pdf", (2024, 7, 1), .none)]),
    ]

    /// The mock's seeded `rng`, so every render draws the same list.
    private struct Seeded {
        var seed: Int32
        mutating func next() -> Double {
            seed = seed &+ 0x6D2B_79F5
            var t = UInt32(bitPattern: seed)
            t = (t ^ (t >> 15)) &* (1 | UInt32(bitPattern: seed))
            t ^= t &+ ((t ^ (t >> 7)) &* (61 | t))
            return Double(t ^ (t >> 14)) / 4_294_967_296
        }
    }

    private static let kinds: [(kind: String, lo: Double, hi: Double, name: (String, Int, String), places: (String, String))] = [
        ("photo", 0.0015, 0.006, ("IMG_", 4000, ".heic"), ("Pictures/iPhone Import 2024", "Desktop/iPhone export")),
        ("photo", 0.0012, 0.009, ("DSC0", 1000, ".jpg"), ("Pictures/Camera/2023", "Pictures/Camera/2023 copy")),
        ("document", 0.0011, 0.04, ("invoice-", 2400, ".pdf"), ("Documents/Finance/Invoices", "Downloads")),
        ("document", 0.0011, 0.012, ("brief-", 0, ".docx"), ("Documents/Clients", "Downloads")),
        ("archive", 0.05, 0.6, ("export-", 0, ".zip"), ("Documents/Exports", "Downloads")),
        ("video", 0.08, 0.9, ("clip-", 0, ".mp4"), ("Movies/Clips", "Downloads")),
        ("photo", 0.0011, 0.004, ("screenshot-", 0, ".png"), ("Pictures/Screenshots", "Desktop")),
    ]

    private static func generate(_ count: Int, seed: Int32) -> [Group] {
        var random = Seeded(seed: seed)
        return (0..<count).map { index in
            let pick = kinds[Int(random.next() * Double(kinds.count))]
            let file = "\(pick.name.0)\(pick.name.1 + index)\(pick.name.2)"
            let year = 2023 + Int(random.next() * 3), month = 1 + Int(random.next() * 12), day = 1 + Int(random.next() * 28)
            let size = pick.lo + (pick.hi - pick.lo) * random.next() * random.next()
            return g("x\(index)", pick.kind, size, [("\(pick.places.0)/\(file)", (year, month, day), .none),
                                                  ("\(pick.places.1)/\(file)", (year, month, min(day + 2, 28)), .none)],
                     pick.places.0.contains("Downloads") ? old : out)
        }
    }

    private static let longFolder = "Documents/Clients/Northwind Traders International/2025 Rebrand Programme/Deliverables/"
        + "Final Approved by Legal and Marketing/Round 7 (really final)/Exports for print and web"

    /// The mock's `WORST_NAMED`.
    static let worstNamed: [Group] = [
        g("w1", "other", 412.6, [("Documents/VMs/Windows 11 ARM developer image with every SDK installed.dmg", (2024, 2, 1), .none),
                                 ("Downloads/Windows 11 ARM developer image with every SDK installed.dmg", (2024, 2, 1), .none)]),
        g("w2", "photo", 0.0012, (0..<50).map { index in
            (index == 0 ? "Documents/Brand/logo-final.png" : "Documents/Projects/site-\(index)/public/logo-final.png", (2024, 1 + index % 12, 1 + index % 27), .none)
        }, old),
        g("w3", "video", 64.2, [("\(longFolder)/Northwind brand film master ProRes 4444 XQ with alpha and every subtitle track.mov", (2025, 2, 3), .none),
                                ("Downloads/Northwind brand film master ProRes 4444 XQ with alpha and every subtitle track.mov", (2025, 2, 4), .none)]),
    ]

    static func groups(_ data: Data) -> [Group] {
        switch data {
        case .typical: named + generate(303, seed: 7)
        case .few: [named[7], named[1], named[4], named[8]]
        case .worst: worstNamed + named + generate(4_988, seed: 11)
        }
    }

    static func checked(_ data: Data) -> UInt64 {
        switch data {
        case .typical: 48_210
        case .few: 6_120
        case .worst: 1_284_311
        }
    }

    static func shared(_ data: Data) -> UInt64 {
        switch data {
        case .typical: 12
        case .few: 0
        case .worst: 340
        }
    }

    /// The legend's `Free now` (mock `FREE`).
    static func free(_ data: Data) -> Int64 {
        switch data {
        case .typical: 48_380_000_000
        case .few: 212_600_000_000
        case .worst: 3_100_000_000
        }
    }

    /// Three folders macOS would not let the scan read, and 14 files it could not read to the end (mock `perm=blocked`).
    static let unreadableFolders = ["Library/Mail", "Library/Messages", "Pictures/Photos Library.photoslibrary"].map(home)
    static let unreadFiles = (0..<14).map { home("Downloads/partial-\($0).bin") }

    static func home(_ relative: String) -> String { NSHomeDirectory() + "/" + relative }

    static func bytes(_ group: Group) -> UInt64 { UInt64((group.gigabytes * 1e9).rounded()) }

    static func memberID(_ group: Group, _ index: Int) -> String { "\(group.id)-m\(index)" }

    /// Each copy's figure and lock with `keeper`, and what moving `picked` frees: a clone of the keeper frees nothing; a family the
    /// keeper is outside frees one copy only when all of it goes (R4).
    static func figures(_ group: Group, keeper: Int, picked: Set<Int>) -> (members: [FfiDuplicateMemberFigure], frees: UInt64) {
        let size = bytes(group)
        let family = Set(group.copies.indices.filter { group.copies[$0].clone == .family })
        let clones = Set(group.copies.indices.filter { group.copies[$0].clone == .ofKeeper })
        var members: [FfiDuplicateMemberFigure] = []
        for index in group.copies.indices {
            let id = memberID(group, index)
            if index == keeper {
                members.append(FfiDuplicateMemberFigure(memberId: id, freesBytes: 0, lock: nil))
            } else if clones.contains(index), keeper == 0 {
                members.append(FfiDuplicateMemberFigure(memberId: id, freesBytes: 0, lock: .sharesBlocksWithKept))
            } else if family.contains(index) {
                members.append(FfiDuplicateMemberFigure(memberId: id, freesBytes: 0, lock: family.contains(keeper) ? .sharesBlocksWithKept : nil))
            } else {
                members.append(FfiDuplicateMemberFigure(memberId: id, freesBytes: size, lock: nil))
            }
        }
        var frees = UInt64(picked.filter { members[$0].freesBytes > 0 }.count) * size
        if !family.isEmpty, !family.contains(keeper), family.isSubset(of: picked) { frees += size }
        return (members, frees)
    }

    static func record(_ group: Group) -> FfiDuplicateGroup {
        let figure = figures(group, keeper: 0, picked: Set(group.copies.indices))
        return FfiDuplicateGroup(
            id: group.id, bytes: bytes(group), kind: group.kind,
            members: group.copies.indices.map { index in
                let copy = group.copies[index]
                let created = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(identifier: "UTC"),
                                             year: copy.created.0, month: copy.created.1, day: copy.created.2, hour: 12).date
                return FfiDuplicateMember(id: memberID(group, index), path: home(copy.path), otherLinks: [],
                                          created: created.map { Int64($0.timeIntervalSince1970) }, modified: nil,
                                          freesBytes: figure.members[index].freesBytes, lock: figure.members[index].lock)
            },
            keeperId: memberID(group, 0), keepReason: group.reason, freesBytes: figure.frees, freesIsExact: true)
    }

    static func scan(_ data: Data, empty: Bool = false, blocked: Bool = false) -> FfiDuplicatesScan {
        FfiDuplicatesScan(scanId: "scene", groups: empty ? [] : groups(data).map(record), sharedGroupCount: shared(data),
                          unreadableFolders: blocked ? unreadableFolders : [], unreadFiles: blocked ? unreadFiles : [],
                          filesChecked: checked(data), bytesRead: 21_800_000_000)
    }
}

/// Answers the Duplicates page from the fixture: a scan returns at once (or waits, for the scanning scene), a preview lists the
/// ticked copies, a move finishes with the keeper of `keeperChanges` changed (every copy of that group stays) or waits part way.
actor DisplayDuplicatesEngine: DuplicatesEngine {
    private let scan: FfiDuplicatesScan
    private let groups: [DuplicatesFixture.Group]
    private let stallsScan: Bool
    private let stallsMove: Bool
    private let stallsShare: Bool
    private let keeperChanges: String?
    private var previews: [String: FfiDuplicatesPreview] = [:]
    private var sharePreviews: [String: FfiDuplicatesSharePreview] = [:]

    init(scan: FfiDuplicatesScan, groups: [DuplicatesFixture.Group], stallsScan: Bool = false, stallsMove: Bool = false, stallsShare: Bool = false,
         keeperChanges: String? = nil) {
        self.scan = scan
        self.groups = groups
        self.stallsScan = stallsScan
        self.stallsMove = stallsMove
        self.stallsShare = stallsShare
        self.keeperChanges = keeperChanges
    }

    private func report(_ progress: any ProgressListener, _ operation: String, _ completed: UInt64, _ total: UInt64?) {
        progress.onProgress(progress: FfiProgress(operation: operation, completed: completed, total: total, message: "", foundBytes: nil,
                                                  category: nil, currentCategory: nil))
    }

    func duplicatesScan(root: String?, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesScan {
        if stallsScan {
            // Mock `scanning`: 48.210 checked, 1.205 candidates, 12,4 of 21,8 GB read.
            report(progress, "list", 48_210, nil)
            report(progress, "compare", 0, 1_205)
            report(progress, "read", 12_400_000_000, 21_800_000_000)
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(50)) }
            throw FfiError.Cancelled
        }
        return scan
    }

    private func group(_ id: String) -> DuplicatesFixture.Group? { groups.first { $0.id == id } }

    private func index(_ group: DuplicatesFixture.Group, _ member: String) -> Int? {
        group.copies.indices.first { DuplicatesFixture.memberID(group, $0) == member }
    }

    func duplicatesEvaluate(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesEvaluation {
        let answers = selections.compactMap { selection -> FfiDuplicateGroupEvaluation? in
            guard let group = group(selection.groupId), let keeper = index(group, selection.keeperId) else { return nil }
            let figure = DuplicatesFixture.figures(group, keeper: keeper, picked: Set(selection.memberIds.compactMap { index(group, $0) }))
            return FfiDuplicateGroupEvaluation(groupId: group.id, freesBytes: figure.frees, freesIsExact: true, members: figure.members)
        }
        return FfiDuplicatesEvaluation(freesBytes: answers.reduce(0) { $0 + $1.freesBytes }, freesIsExact: true, groups: answers)
    }

    func duplicatesPreview(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesPreview {
        var items: [FfiDuplicatePreviewItem] = [], keepers: [FfiDuplicateKeeper] = []
        var frees: UInt64 = 0
        for selection in selections {
            guard let group = group(selection.groupId), let keeper = index(group, selection.keeperId) else { continue }
            for member in selection.memberIds {
                guard let at = index(group, member) else { continue }
                items.append(FfiDuplicatePreviewItem(groupId: group.id, memberId: member, path: DuplicatesFixture.home(group.copies[at].path), otherLinks: []))
            }
            keepers.append(FfiDuplicateKeeper(groupId: group.id, memberId: selection.keeperId, path: DuplicatesFixture.home(group.copies[keeper].path),
                                              suggested: keeper == 0))
            frees += DuplicatesFixture.figures(group, keeper: keeper, picked: Set(selection.memberIds.compactMap { index(group, $0) })).frees
        }
        let preview = FfiDuplicatesPreview(previewId: "scene-\(previews.count + 1)", items: items, keepers: keepers, heldIds: [],
                                           freesBytes: frees, freesIsExact: true, expiresInSeconds: 900)
        previews[preview.previewId] = preview
        return preview
    }

    func duplicatesMove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesMoveReport {
        guard let preview = previews.removeValue(forKey: previewId) else { throw FfiError.PreviewInvalid(detail: "spent") }
        if stallsMove {
            // Mock `cleaning`: the 8th copy of 41 is moving.
            report(progress, "trash", UInt64(min(7, preview.items.count)), UInt64(preview.items.count))
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(50)) }
        }
        var results: [FfiDuplicateMoveResult] = []
        var bytes: UInt64 = 0
        for item in preview.items {
            let size = group(item.groupId).map(DuplicatesFixture.bytes) ?? 0
            if item.groupId == keeperChanges {
                results.append(FfiDuplicateMoveResult(groupId: item.groupId, memberId: item.memberId, path: item.path,
                                                      outcome: .skipped(reason: .keeperChanged, detail: nil), cause: .changedSinceScan,
                                                      rawError: nil, bytesMoved: 0, bytesMovedIsUpperBound: false, trashedPath: nil))
            } else {
                bytes += size
                results.append(FfiDuplicateMoveResult(groupId: item.groupId, memberId: item.memberId, path: item.path, outcome: .movedToTrash,
                                                      cause: nil, rawError: nil, bytesMoved: size, bytesMovedIsUpperBound: false,
                                                      trashedPath: nil))
            }
        }
        let moved = results.filter { $0.outcome == .movedToTrash }.count
        return FfiDuplicatesMoveReport(moveId: moved > 0 ? "scene-move" : nil, results: results, bytesMovedToTrash: bytes,
                                       bytesMovedIsUpperBound: false, movedCount: UInt64(moved), failedCount: 0,
                                       skippedCount: UInt64(results.count - moved), notAttemptedCount: 0, stopped: nil)
    }

    func duplicatesUndo(_ moveId: String) async throws -> FfiDuplicatesUndoReport {
        FfiDuplicatesUndoReport(results: [], restoredCount: 0)
    }

    func duplicatesSharePreview(_ selections: [FfiDuplicatesSelection]) async throws -> FfiDuplicatesSharePreview {
        let move = try await duplicatesPreview(selections)
        let preview = FfiDuplicatesSharePreview(previewId: move.previewId, items: move.items, keepers: move.keepers, heldIds: [], hardLinkedIds: [],
                                                sharesBytes: move.freesBytes, sharesIsExact: true, expiresInSeconds: 900)
        sharePreviews[preview.previewId] = preview
        return preview
    }

    /// Every copy shares its space but those of `keeperChanges`; half the space comes back at once, as with a snapshot on the Mac.
    func duplicatesShare(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDuplicatesShareReport {
        guard let preview = sharePreviews.removeValue(forKey: previewId) else { throw FfiError.PreviewInvalid(detail: "spent") }
        if stallsShare {
            report(progress, "share", 1, UInt64(preview.items.count))
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(50)) }
        }
        let results = preview.items.map { item in
            let stays = item.groupId == keeperChanges
            return FfiDuplicateShareResult(groupId: item.groupId, memberId: item.memberId, path: item.path,
                                           outcome: stays ? .skipped(reason: .check(reason: .changed, detail: nil), keeper: false) : .shared, replaced: !stays,
                                           bytesShared: stays ? 0 : group(item.groupId).map(DuplicatesFixture.bytes) ?? 0)
        }
        let shared = UInt64(results.filter(\.replaced).count), bytes = results.reduce(UInt64(0)) { $0 + $1.bytesShared }
        return FfiDuplicatesShareReport(results: results, bytesShared: bytes, bytesFreedNow: bytes / 2, sharedCount: shared, failedCount: 0,
                                        skippedCount: UInt64(results.count) - shared, notAttemptedCount: 0, stopped: nil)
    }

    func duplicatesInterruptedShares() async throws -> [FfiInterruptedShare] { [] }

    func duplicatesDiscardFolder() async {}
}
#endif
