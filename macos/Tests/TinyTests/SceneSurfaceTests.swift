/// R3 of spec 2026-12-05-snapshot-scenes-follow-app: every scene draws a page the sidebar lists, a popover tab or a listed Settings
/// section (`SceneSurface.byScene`); a scene of a parked page (Battery, Network) fails, naming the scene.
enum SceneSurfaceTests {
    static func run() throws {
        let unreachable = SceneSurface.byScene.sorted { $0.key < $1.key }.compactMap { scene, surface in
            surface.unreachable.map { "\(scene): \($0)" }
        }
        try check(unreachable.isEmpty, "every scene draws a surface the app reaches, but \(unreachable.joined(separator: "; "))")
        try check(SceneSurface.window(.battery).unreachable != nil, "a scene of the parked Battery page fails")
        try check(SceneSurface.window(.network).unreachable != nil, "a scene of the parked Network page fails")
        try check(SceneSurface.popover(.network).unreachable != nil, "a popover page no tab opens fails")
        try check(SceneSurface.popover(.battery).unreachable != nil, "the popover's Battery page, which no tab opens, fails")
        try check(SceneSurface.window(.apps).unreachable == nil, "the Applications opener counts as Storage, which the sidebar lists")
        print("PASS: \(SceneSurface.byScene.count) scenes each draw a page, popover tab or Settings section the app reaches; Battery and Network fail")
    }
}
