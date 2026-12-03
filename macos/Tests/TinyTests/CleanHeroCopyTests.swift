import Foundation
import TinyEngine

/// The Clean hero, button, banner and result line wording (CL7–CL9, CL11). Sizes are formatted through `CleanCopy.bytes`,
/// so the expectations hold in any locale.
@MainActor enum CleanHeroCopyTests {
    private typealias C = CleanHeroCopy
    private static let none = CleanSizeUncertainty()
    private static let atLeast = CleanSizeUncertainty(unreadable: true)
    private static let upTo = CleanSizeUncertainty(upperBound: true)
    private static let both = CleanSizeUncertainty(unreadable: true, upperBound: true)

    static func run() async throws {
        try marksFollowTheUncertainty()
        try heroSentenceAndCount()
        try buttonNamesTheAmount()
        try detailsCarryWhatTheLegendDid()
        try pruneStaysOutOfTheFigure()
        try adminShareStaysVisible()
        try bannerIsOneNeutralSentence()
        try resultLineOmitsZeroParts()
        try anUnclaimedCacheGoesToTheTrash()
        print("PASS: 7 CleanHeroCopy checks (marks, hero sentence and count, button label, ⓘ details, prune kept out of the figure, admin line, banner, result line, a cache no app claims counted as a Trash move)")
    }

    private static func bytes(_ value: UInt64) -> String { CleanCopy.bytes(value) }

    private static func marksFollowTheUncertainty() throws {
        try check(CleanSizeMark(none) == .exact && CleanSizeMark(atLeast) == .atLeast && CleanSizeMark(upTo) == .upTo && CleanSizeMark(both) == .both,
                  "one mark per kind")
        try check(C.amount(1_100_000_000, uncertainty: none) == bytes(1_100_000_000), "a measured size has no mark")
        try check(C.amount(1_100_000_000, uncertainty: upTo) == "up to " + bytes(1_100_000_000), "the words, a space, the size")
        try check(C.amount(1_100_000_000, uncertainty: atLeast) == bytes(1_100_000_000) + "+", "the size, then a + with no space")
        try check(C.amount(1_100_000_000, uncertainty: both) == "about " + bytes(1_100_000_000), "about, a space, the size")
    }

    private static func heroSentenceAndCount() throws {
        let total: UInt64 = 48_170_000_000
        try check(C.selectedOf(total, uncertainty: both) == "selected of about \(bytes(total)) you can clean", "incomplete estimate")
        try check(C.selectedOf(total, uncertainty: atLeast) == "selected of \(bytes(total))+ you can clean", "at least")
        try check(C.selectedOf(total, uncertainty: upTo) == "selected of up to \(bytes(total)) you can clean", "up to")
        try check(C.selectedOf(total, uncertainty: none) == "selected of \(bytes(total)) you can clean", "measured")
        try check(C.itemCount(0) == "Nothing selected" && C.itemCount(1) == "1 item" && C.itemCount(3) == "3 items", "item count")
    }

    private static func buttonNamesTheAmount() throws {
        func label(_ count: Int, _ total: UInt64, _ limits: CleanSizeUncertainty = none, forGood: Bool) -> String {
            C.buttonLabel(count: count, total: total, uncertainty: limits, removesForGood: forGood)
        }
        try check(label(1, 8_000, forGood: true) == "Clean \(bytes(8_000))…", "deleted")
        try check(label(2, 312_400_000, forGood: false) == "Move \(bytes(312_400_000)) to Trash…", "everything goes to the Trash")
        try check(label(2, 1_100_000_000, upTo, forGood: true) == "Clean up to \(bytes(1_100_000_000))…", "uncertain, deleted")
        try check(label(2, 5_000, atLeast, forGood: false) == "Move \(bytes(5_000))+ to Trash…", "uncertain, Trash")
        try check(label(0, 0, forGood: false) == "Clean…" && label(0, 0, forGood: true) == "Clean…", "nothing selected keeps the plain label")
    }

    private static func detailsCarryWhatTheLegendDid() throws {
        let hero = HeroFigures.Clean(
            selectedCount: 1, selectedBytes: 8_000, movableBytes: 100_000_000, isLowerBound: true,
            sections: [
                .init(group: .rebuilt, selectedBytes: 8_000, movableBytes: 15_770_000_000, selectedUncertainty: none, movableUncertainty: both),
                .init(group: .buildOutput, selectedBytes: 0, movableBytes: 31_550_000_000),
                .init(group: .yourFiles, selectedBytes: 0, movableBytes: 853_400_000, movableUncertainty: atLeast)],
            uncertainty: both)
        var split = HeroFigures.CleanSplit(selecting: [], categories: [], mode: .permanent)
        split.toFree = 8_000
        split.removesForGood = true
        let text = C.details(hero, split: split)
        try check(text.contains("Rebuilt automatically: \(bytes(8_000)) of about \(bytes(15_770_000_000))"), "a section with a bound and a mark")
        try check(text.contains("Project build output: none of \(bytes(31_550_000_000))"), "an untouched, measured section")
        try check(text.contains("Your files: none of \(bytes(853_400_000))+"), "an untouched section with a mark")
        try check(text.contains("Frees \(bytes(8_000))"), "what the selection frees")
        try check(C.markKey.count == 3 && ["+  At least", "up to  ", "about  "].allSatisfy { text.contains($0) }, "the three marks are explained in the new notation")
        try check(text.contains(CleanCopy.selectionRules), "the rules behind the amount stay")
        split.toFree = 0
        try check(!C.details(hero, split: split).contains("Frees"), "nothing selected, nothing to split")
        try check(C.sectionShare(selected: 5, of: 5, selectedUncertainty: none, movableUncertainty: none) == "all \(bytes(5))", "a measured section keeps its wording")
    }

    /// mxrsv/tinysift#32: before a preview, a cache no app claims counts as a Trash move in Permanent mode, beside a claimed one that is
    /// deleted for good, as core's `removal_for` routes them; a route with no Trash at all stays permanent whatever the item says.
    private static func anUnclaimedCacheGoesToTheTrash() throws {
        typealias T = CleanTests
        let claimed = T.candidate("c1", size: 300, evidence: [.owningApp(name: "Homebrew")])
        let unclaimed = T.candidate("u1", size: 200, evidence: [.owningAppUnknown])
        let caches = [T.category("user-caches", candidates: [claimed, unclaimed])]
        let both = HeroFigures.CleanSplit(selecting: [claimed, unclaimed], categories: caches, mode: .permanent)
        try check(both.toFree == 300 && both.toTrash == 200 && both.removesForGood, "the claimed cache is deleted, the unclaimed one moves: \(both)")
        let alone = HeroFigures.CleanSplit(selecting: [unclaimed], categories: caches, mode: .permanent)
        try check(alone.toFree == 0 && alone.toTrash == 200 && !alone.removesForGood, "an unclaimed cache alone deletes nothing for good")
        try check(C.buttonLabel(count: 1, split: alone) == "Move \(bytes(200)) to Trash…", "and the button says it moves to the Trash")
        let trash = HeroFigures.CleanSplit(selecting: [claimed, unclaimed], categories: caches, mode: .trash)
        try check(trash.toTrash == 500 && trash.toFree == 0, "with the Trash setting on both move")
        let tool = T.category("homebrew", desktop: .removeWithTool, candidates: [T.candidate("b1", evidence: [.owningAppUnknown])])
        try check(CleanState.isPermanent(tool.candidates[0], in: tool, mode: .trash), "a tool's own removal stays permanent")
        // mxrsv/tinysift#35: an agent release's backup and a macOS installer go to the Trash in every mode too.
        let release = T.candidate("r1", size: 360, path: "/h/.local/share/claude/versions/2.1.329")
        let backup = T.candidate("r2", risk: .review, size: 280, path: "/h/.local/share/claude/versions/2.0.75.backup.1766426061077")
        let installer = T.candidate("i1", risk: .review, size: 9_000, path: "/Applications/Install macOS Tahoe.app")
        let routed = [T.category("agent-releases", risk: .review, candidates: [release, backup], comesBack: .redownload),
                      T.category("macos-installers", risk: .review, candidates: [installer], comesBack: .redownload)]
        let wave = HeroFigures.CleanSplit(selecting: [release, backup, installer], categories: routed, mode: .permanent)
        try check(wave.toFree == 360 && wave.toTrash == 9_280, "a release is deleted, its backup and the installer move: \(wave)")
    }

    /// A tool prune is kept out of the figure and the button: it keeps what projects still use, so it frees less than its size.
    private static func pruneStaysOutOfTheFigure() throws {
        typealias T = CleanTests
        let cache = T.candidate("p1", size: 3_500), logs = T.candidate("l1", size: 100)
        let categories = [T.category("pnpm", candidates: [cache], prunes: true), T.category("logs", candidates: [logs])]
        let permanent = HeroFigures.CleanSplit(selecting: [cache, logs], categories: categories, mode: .permanent)
        try check(permanent.toFree == 100 && permanent.toPrune == 3_500 && permanent.total == 100 && permanent.removesForGood,
                  "in delete mode a pruned cache is counted apart, not in what is freed")
        try check(C.buttonLabel(count: 2, total: permanent.total, uncertainty: permanent.uncertainty, removesForGood: true,
                                prune: permanent.toPrune) == "Clean \(bytes(100))…", "the button names the sure amount only")
        let pruneOnly = HeroFigures.CleanSplit(selecting: [cache], categories: categories, mode: .permanent)
        try check(C.buttonLabel(count: 1, total: pruneOnly.total, uncertainty: pruneOnly.uncertainty, removesForGood: true,
                                prune: pruneOnly.toPrune) == "Prune caches…", "a prune alone is not called a size")
        // FG1 on the release hero: a mixed selection names only what is deleted for good; Trash moves and requests stay out of it.
        let downloads = T.candidate("d1", size: 2_000), runtime = T.candidate("r1", size: 9_000)
        let mixed = categories + [T.category("downloads-old", candidates: [downloads], comesBack: .trashOnly),
                                  T.category("simulator-runtimes", desktop: .requestRemoval, candidates: [runtime])]
        let split = HeroFigures.CleanSplit(selecting: [logs, downloads, runtime], categories: mixed, mode: .permanent)
        try check(C.buttonLabel(count: 3, split: split) == "Clean \(bytes(100))…", "FG1: the hero's Clean names the sure part only")
        let apart = HeroFigures.CleanSplit(selecting: [downloads, runtime], categories: mixed, mode: .permanent)
        try check(C.buttonLabel(count: 2, split: apart) == "Clean…", "nothing sure: no figure, never a Trash or requested size as Clean")
        let moves = HeroFigures.CleanSplit(selecting: [downloads], categories: mixed, mode: .permanent)
        try check(C.buttonLabel(count: 1, split: moves) == "Move \(bytes(2_000)) to Trash…", "a move alone names the Trash")
        // The bar and the "of" share the figure's base: the prune is in neither, so ticking everything reaches the whole.
        let delete = HeroFigures.CleanMovable(categories: categories, held: [], mode: .permanent).figures(selecting: [cache, logs])
        try check(delete.movableBytes == 100 && delete.selectedBytes == 100 && delete.selectedCount == 2
                  && delete.sections.map(\.movableBytes) == [100] && delete.sections.map(\.selectedBytes) == [100],
                  "in delete mode the whole, the selected amount and the bar leave the prune out; the count keeps it")
        try check(HeroFigures.CleanMovable(categories: categories, held: [], mode: .permanent).total == 3_600,
                  "what a scan found still counts the prunable cache")
        let kept = HeroFigures.CleanMovable(categories: categories, held: [], mode: .trash).figures(selecting: [cache, logs])
        try check(kept.movableBytes == 3_600 && kept.selectedBytes == 3_600, "in Trash mode the cache moves, so it counts")
        try check(CleanRowLine.secondary(for: categories[0], pruned: true) == CleanRowLine.prunedLine
                  && CleanRowLine.secondary(for: categories[0]) != CleanRowLine.prunedLine, "a pruned row says it is not in the total")
        let trash = HeroFigures.CleanSplit(selecting: [cache, logs], categories: categories, mode: .trash)
        try check(trash.toPrune == 0 && trash.toTrash == 3_600, "in Trash mode a prunable cache is only moved")
    }

    private static func adminShareStaysVisible() throws {
        var split = HeroFigures.CleanSplit(selecting: [], categories: [], mode: .permanent)
        try check(C.adminLine(split) == nil && C.adminSpokenLine(split) == nil, "no administrator share, no line")
        split.needingAdmin = 13_670_000_000
        split.adminUncertainty = upTo
        try check(C.adminLine(split) == CleanCopy.adminShare(13_670_000_000, uncertainty: upTo), "the lock line uses the OC8 wording")
        try check(C.adminSpokenLine(split)?.hasSuffix(CleanCopy.adminSpoken) == true, "spoken as rights, not as a lock")
    }

    private static func bannerIsOneNeutralSentence() throws {
        try check(C.unreadableBanner == "Some folders could not be read, so a few sizes are estimates.", "banner sentence")
        try check(C.unreadableBanner.filter { $0 == "." }.count == 1, "one sentence")
    }

    private static func resultLineOmitsZeroParts() throws {
        func line(_ deleted: UInt64, _ moved: UInt64, _ failed: Int) -> String? {
            C.resultLine(deletedBytes: deleted, movedBytes: moved, notCleaned: failed)
        }
        try check(line(167_300_000, 312_400_000, 1) == "Deleted \(bytes(167_300_000)) · Moved \(bytes(312_400_000)) to the Trash · 1 item not cleaned",
                  "every part")
        try check(line(0, 312_400_000, 0) == "Moved \(bytes(312_400_000)) to the Trash", "only moved")
        try check(line(167_300_000, 0, 0) == "Deleted \(bytes(167_300_000))", "only deleted")
        try check(line(0, 0, 3) == "3 items not cleaned", "only failures, plural")
        try check(line(0, 0, 1) == "1 item not cleaned", "only a failure, singular")
        try check(line(0, 0, 0) == nil, "a run that did nothing has no line")
        try check(C.resultLine(CleanRunSummary(deletedBytes: 10, movedBytes: 0, notCleaned: 0, requestedBytes: 5, deletedIsUpperBound: true))
                  == "Deleted up to \(bytes(10)) · \(bytes(5)) requested", "an upper-bound deletion says so and runtime requests stay apart")
        try check(C.resultLine(CleanRunSummary(deletedBytes: 10, movedBytes: 0, notCleaned: 2)) == "Deleted \(bytes(10)) · 2 items not cleaned",
                  "from a run summary")
    }
}
