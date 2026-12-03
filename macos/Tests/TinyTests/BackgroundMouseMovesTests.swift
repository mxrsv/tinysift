import Foundation

/// Pointer moves with the app in the background (`BackgroundMouseMoves`): the app's own moves and the one that carries the pointer
/// out of its window keep their path; every other window-less move is dropped before AppKit routes it.
enum BackgroundMouseMovesTests {
    static func run() throws {
        try movesWhileActiveAllPass()
        try windowLessMovesAwayFromTheAppAreDropped()
        try theMoveThatLeavesAWindowPassesOnce()
        try theWindowUnderThePointerIsReadOnlyInTheBackground()
        print("PASS: 4 background pointer-move checks (every move passes while the app is active or aimed at a window; window-less moves away from the app's windows are dropped; the one move that leaves a window passes, once; the window under the pointer is read only for a window-less move in the background)")
    }

    private static func movesWhileActiveAllPass() throws {
        var rule = BackgroundMouseMoves()
        for _ in 0..<5 { try check(rule.keeps(appActive: true, aimedAtWindow: false, overOwnWindow: false), "a move while active passes") }
        try check(rule.keeps(appActive: false, aimedAtWindow: true, overOwnWindow: false), "a move aimed at a window passes")
        try check(rule.dropped == 0, "nothing is dropped while the app's moves keep coming")
    }

    private static func windowLessMovesAwayFromTheAppAreDropped() throws {
        var rule = BackgroundMouseMoves()
        for _ in 0..<40 {
            try check(!rule.keeps(appActive: false, aimedAtWindow: false, overOwnWindow: false),
                      "a window-less move in the background, away from the app's windows, is dropped")
        }
        try check(rule.dropped == 40, "each dropped move is counted")
        try check(rule.keeps(appActive: false, aimedAtWindow: false, overOwnWindow: true),
                  "a move over one of the app's windows passes: hover in a window that is not in front")
    }

    private static func theMoveThatLeavesAWindowPassesOnce() throws {
        var rule = BackgroundMouseMoves()
        try check(rule.keeps(appActive: false, aimedAtWindow: false, overOwnWindow: true), "over the window")
        try check(rule.keeps(appActive: false, aimedAtWindow: false, overOwnWindow: false),
                  "the first move outside passes, so the window's hover ends")
        try check(!rule.keeps(appActive: false, aimedAtWindow: false, overOwnWindow: false), "the next one is dropped: the pass does not chain")
        try check(rule.keeps(appActive: true, aimedAtWindow: false, overOwnWindow: false), "active again")
        try check(rule.keeps(appActive: false, aimedAtWindow: false, overOwnWindow: false),
                  "the first move after the app goes to the background passes: the pointer may be leaving its window")
        try check(!rule.keeps(appActive: false, aimedAtWindow: false, overOwnWindow: false), "then the drops start again")
        try check(rule.dropped == 2, "two drops in all")
    }

    private static func theWindowUnderThePointerIsReadOnlyInTheBackground() throws {
        var rule = BackgroundMouseMoves()
        var reads = 0
        func over() -> Bool {
            reads += 1
            return false
        }
        _ = rule.keeps(appActive: true, aimedAtWindow: false, overOwnWindow: over())
        _ = rule.keeps(appActive: false, aimedAtWindow: true, overOwnWindow: over())
        try check(reads == 0, "an active app or a move aimed at a window asks the window server nothing")
        _ = rule.keeps(appActive: false, aimedAtWindow: false, overOwnWindow: over())
        try check(reads == 1, "a window-less move in the background asks once")
    }
}
