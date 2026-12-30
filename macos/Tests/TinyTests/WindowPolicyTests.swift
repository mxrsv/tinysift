import CoreGraphics
import Foundation

@MainActor enum WindowPolicyTests {
    static func run() throws {
        let large = CGRect(x: 0, y: 25, width: 1470, height: 956), small = CGRect(x: 0, y: 25, width: 1024, height: 665)
        let old = CGRect(x: 40, y: 60, width: 1440, height: 850)

        let first = WindowPolicy.frame(visible: large, saved: nil, storedVersion: 0)
        try check(first.size == CGSize(width: 880, height: 920), "a 1470 x 956 screen opens the default 880 x 920")
        try check(first.midX == large.midX && large.contains(first), "and it is centred on the screen")
        let fitSmall = WindowPolicy.frame(visible: small, saved: nil, storedVersion: 0)
        try check(fitSmall.size == CGSize(width: 880, height: 665) && small.contains(fitSmall), "a 1024 x 665 screen shrinks the height to fit")

        let replaced = WindowPolicy.frame(visible: large, saved: old, storedVersion: 0)
        try check(replaced.size == CGSize(width: 880, height: 920), "a saved 1440 x 850 frame from an older version is dropped")
        let devBuild = WindowPolicy.frame(visible: large, saved: old, storedVersion: 1)
        try check(devBuild.size == CGSize(width: 880, height: 920), "a Mac that stored version 1 (a development build) drops its frame again")
        let user = CGRect(x: 100, y: 100, width: 1000, height: 700)
        try check(WindowPolicy.frame(visible: large, saved: user, storedVersion: WindowPolicy.version) == user, "a frame set after the policy is kept")

        let wide = WindowPolicy.frame(visible: large, saved: CGRect(x: 0, y: 25, width: 1400, height: 800), storedVersion: WindowPolicy.version)
        try check(wide.width == 1120, "the width stops at 1120")
        let narrowScreen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        try check(WindowPolicy.frame(visible: narrowScreen, saved: CGRect(x: 0, y: 0, width: 1200, height: 800), storedVersion: WindowPolicy.version).width == 1000,
                  "a screen narrower than the cap caps it")
        let tiny = WindowPolicy.frame(visible: large, saved: CGRect(x: 10, y: 30, width: 300, height: 200), storedVersion: WindowPolicy.version)
        try check(tiny.size == CGSize(width: 740, height: 600), "the minimum 740 x 600 holds")
        let moved = WindowPolicy.frame(visible: small, saved: CGRect(x: 500, y: 300, width: 1000, height: 900), storedVersion: WindowPolicy.version)
        try check(small.contains(moved), "moving to a smaller display brings the window fully onto it")

        try check(!WindowPolicySwitch.isOn && WindowLayout.minimumWidth == BoardLayout.Tabs.width && WindowLayout.defaultWidth == 1440 && WindowLayout.maximumWidth > 100_000,
                  "the policy is off in every build: landscape sizes, down to the board's own width")
        let off = WindowLayout.sizes(policyOn: false), on = WindowLayout.sizes(policyOn: true)
        try check(off.minimumWidth == 1024 && off.minimumHeight == 640 && off.defaultWidth == 1440 && off.defaultHeight == 850 && off.maximumWidth > 100_000,
                  "policy off: the old 1024 x 640 minimum, 1440 x 850 default and no width cap")
        try check(on.minimumWidth == 740 && on.minimumHeight == 600 && on.defaultWidth == 880 && on.defaultHeight == 920 && on.maximumWidth == 1120,
                  "policy on: 740 x 600, 880 x 920, capped at 1120")

        let fits = CGRect(x: 900, y: 100, width: 1000, height: 600)
        try check(WindowPolicy.refit(fits, in: small) == fits, "a frame that fits the new display stays exactly where it is")
        let big = WindowPolicy.refit(CGRect(x: 600, y: 300, width: 1200, height: 900), in: small)
        try check(big.size == CGSize(width: 1024, height: 665) && small.contains(big), "a frame too big for the new display shrinks to it and stays on it")
        let tall = WindowPolicy.refit(CGRect(x: 100, y: 300, width: 800, height: 900), in: small)
        try check(tall.width == 800 && tall.height == 665 && tall.minX == 100 && small.contains(tall), "only the side that does not fit shrinks; the other keeps its size")
        print("PASS: 16 window policy checks (default fit, old frame dropped once, version 1 dropped again, user frame kept, switch off, width cap, minimum, smaller display, policy off keeps the old sizes, refit)")
    }
}
