#if TINY_SNAPSHOTS
import AppKit
import QuartzCore
import SwiftUI
import TinyEngine
import Vision

/// Development only: TinySift's stage adapter for video-kit's stage kit (`stage/contract.md`). `Tiny --stage <tour file>` opens the
/// real window on the sealed, busy look v2 fixture (`NewLookPageFixture.state(hot: true, sealed: true)`), behind every other app, and plays the tour, so the
/// kit's recorder can film the app as it really draws and moves. A tour file has one step per line, its seconds to hold last:
/// - `open <screen> <s>`: a screen's case name (`overview`, `cpu`, `smartClean`…), shown without a pointer; use it first.
/// - `click [sidebar:|content:]<label> <s>`: the pointer travels to the words `<label>` on screen (a sidebar row, a button) and a
///   real press and release go to the window there, so the control runs its own action and draws its own pressed state. A label
///   that matches in more than one place fails: name the region.
/// - `scroll <s>`: the pointer travels to the tallest list, which then scrolls to its end.
/// - `look [sidebar:|content:]<words> <s>`: the camera is asked to come close to the words `<words>` on screen (a result's figure);
///   the pointer stays where it is and nothing is pressed.
/// - `prepare <page> <s>`: before filming, runs that page's scan to its result (`largeFiles`, `duplicates`, `storage`, `browsers`), so
///   the film opens the page already scanned; the seconds are ignored.
/// - `wait <s>`. Blank lines and lines starting with `#` are skipped.
/// Env (the contract's): `STAGE_TIMELINE=/path.json`, `STAGE_READY=/path` (wait for the recorder's first frame), `STAGE_LEAD=2`; this
/// adapter's own: `STAGE_SIZE=1180x760`, `STAGE_TEXT_DUMP=1`. Nothing reads or writes this Mac's stores.
extension Main {
    enum StageStep {
        case screen(AppState.Screen, TimeInterval)
        case click(String, StageRegion?, TimeInterval)
        case scroll(TimeInterval)
        case look(String, StageRegion?, TimeInterval)
        case wait(TimeInterval)
        case prepare(String)
    }

    /// How long the pointer takes to reach a target, and how long a press holds before the control acts.
    static let stageTravel = 0.75, stagePress = 0.12

    /// Where on the window a label is looked for: the sidebar, or the page beside it.
    enum StageRegion: String { case sidebar, content }

    /// The pages `prepare` can scan ahead of the film.
    static let stagePrepared: Set<String> = ["largeFiles", "duplicates", "storage", "browsers"]

    static func parseStage(_ text: String) throws -> [StageStep] {
        let screens = Dictionary(uniqueKeysWithValues: AppState.Screen.allCases.map { (String(describing: $0), $0) })
        var steps: [StageStep] = []
        for (number, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            var words = line.split(separator: " ").map(String.init)
            guard words.count >= 2, let seconds = Double(words.removeLast()), seconds >= 0 else { throw stageUsage(line: number + 1, line) }
            let verb = words.removeFirst(), rest = words.joined(separator: " ")
            switch verb {
            case "open":
                guard let screen = screens[rest] else { throw stageUsage(line: number + 1, line) }
                steps.append(.screen(screen, seconds))
            case "click" where !rest.isEmpty:
                let parts = rest.split(separator: ":", maxSplits: 1).map(String.init)
                if parts.count == 2, let region = StageRegion(rawValue: parts[0]) {
                    steps.append(.click(parts[1], region, seconds))
                } else {
                    steps.append(.click(rest, nil, seconds))
                }
            case "look" where !rest.isEmpty:
                let parts = rest.split(separator: ":", maxSplits: 1).map(String.init)
                if parts.count == 2, let region = StageRegion(rawValue: parts[0]) {
                    steps.append(.look(parts[1], region, seconds))
                } else {
                    steps.append(.look(rest, nil, seconds))
                }
            case "scroll" where rest.isEmpty: steps.append(.scroll(seconds))
            case "wait" where rest.isEmpty: steps.append(.wait(seconds))
            case "prepare" where stagePrepared.contains(rest): steps.append(.prepare(rest))
            default: throw stageUsage(line: number + 1, line)
            }
        }
        guard !steps.isEmpty else { throw stageUsage(line: 0, "the tour has no steps") }
        return steps
    }

    private static func stageUsage(line: Int, _ text: String) -> NSError {
        NSError(
            domain: "Tiny", code: 64,
            userInfo: [
                NSLocalizedDescriptionKey: "Tour line \(line): \"\(text)\". Steps: open <screen> <s>, click [sidebar:|content:]<label> <s>, "
                    + "look [sidebar:|content:]<words> <s>, scroll <s>, wait <s>, prepare <\(stagePrepared.sorted().joined(separator: "|"))> <s> (screens: \(AppState.Screen.allCases.map { String(describing: $0) }.joined(separator: " ")))"
            ])
    }

    @MainActor static func runStage(_ arguments: [String]) async throws -> Bool {
        guard arguments.count == 3, arguments[1] == "--stage" else { return false }
        // The tour films the released app's pages; with the board on, no page would open (widget-board D68).
        WidgetBoardSwitch.override = false
        let steps = try parseStage(try String(contentsOfFile: arguments[2], encoding: .utf8))
        let env = ProcessInfo.processInfo.environment
        let parts = env["STAGE_SIZE"]?.split(separator: "x").compactMap { Double($0) }
        let size = if let parts, parts.count == 2 { NSSize(width: parts[0], height: parts[1]) } else { NSSize(width: 1180, height: 760) }
        let lead = env["STAGE_LEAD"].flatMap(Double.init) ?? 2
        // A recording of a window behind other apps must not be throttled by App Nap.
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "Stage recording")

        let state = try await NewLookPageFixture.state(hot: true, sealed: true)
        // A recording must never reach this Mac's data: refuse to run while any part of the state still talks to the real engine.
        let leaks = stageRealEngines(in: state)
        guard leaks.isEmpty else {
            throw NSError(
                domain: "Tiny", code: 66,
                userInfo: [
                    NSLocalizedDescriptionKey:
                        "The stage fixture leaves the real engine connected at \(leaks.joined(separator: ", ")); give it a fixture engine"
                ])
        }
        // Scans the tour asks for ahead of the film, one after another: they share core's scan slots.
        for case .prepare(let page) in steps {
            let task: Task<Void, Never>? = switch page {
            case "largeFiles": state.largeFiles.scan()
            case "duplicates": state.duplicates.scan()
            case "storage": state.breakdown.measure()
            default: state.browsers.scan()
            }
            await task?.value
        }
        // Vision loads its text model on first use, which took a minute on a busy Mac; load it before the window (and so the
        // recording) starts, so the first click does not stall the tour.
        let warm = CACurrentMediaTime()
        stageWarmUpText()
        print(String(format: "STAGE text reader ready in %.2f s", CACurrentMediaTime() - warm))
        if case .screen(let first, _) = steps.first { state.screen = first }
        let host = StageHostingView(
            rootView: ProcessesView(state: state, startsPolling: false).frame(maxWidth: .infinity, maxHeight: .infinity)
                .environment(\.windowCompact, size.width < WindowLayout.compactWidth))
        host.sizingOptions = []
        let window = StageWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        StageWindow.takeOverMouseLocation()
        StageWindow.current = window
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = "TinySift Stage"
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.setContentSize(size)
        window.center()
        // Hover is the app's own: the pointer below hands its moves to the views' tracking areas.
        window.acceptsMouseMovedEvents = true
        // No opening animation: the window would be filmed at the slightly smaller size it scales up from.
        window.animationBehavior = .none
        // Behind every other app, never in front of the owner's work.
        window.orderBack(nil)

        let timeline = StageTimeline(window: window)
        let start = CACurrentMediaTime()
        func mark(_ what: String) { print(String(format: "STAGE %6.2f %@", CACurrentMediaTime() - start, what)); fflush(stdout) }
        mark("window \(window.windowNumber) \(Int(size.width))x\(Int(size.height))")
        if env["STAGE_TEXT_DUMP"] == "1" {
            try await Task.sleep(for: .seconds(1))
            for (text, box, _) in stageText(in: window) { print("TEXT \"\(text)\" \(box.integral)") }
            return true
        }
        // The recorder writes this file once it has the window's first frame: the tour starts only then (stage-record.sh).
        if let ready = env["STAGE_READY"] {
            let by = CACurrentMediaTime() + 120
            while !FileManager.default.fileExists(atPath: ready) {
                guard CACurrentMediaTime() < by else {
                    throw NSError(domain: "Tiny", code: 67, userInfo: [NSLocalizedDescriptionKey: "The recorder never started filming"])
                }
                try await Task.sleep(for: .milliseconds(20))
            }
            mark("recorder filming")
        }
        timeline.add("start")
        let pointer = StagePointer(window: window, timeline: timeline, at: CGPoint(x: size.width * 0.97, y: size.height * 0.96))
        // The tour runs here, in the async main: while it awaits, the main run loop draws the window. `NSApplication.run()` would
        // block the main queue this job holds, so nothing queued on the main actor would run.
        /// The words `label` on screen now (`stageControl`), read again for up to two seconds while Vision loads; a missing or
        /// ambiguous label stops the tour.
        func locate(_ label: String, _ region: StageRegion?) async throws -> CGRect {
            // The sidebar ends a little right of its width; anything further right is the page.
            let edge = state.sidebarWidth + 8
            let written = region.map { "\($0.rawValue):\(label)" } ?? label
            // Vision can come back empty while it is still loading on a busy Mac: look again for up to two seconds.
            let looked = CACurrentMediaTime()
            var lines = stageText(in: window)
            var found = stageControl(label, in: region, edge: edge, lines: lines)
            var tries = 1
            while case .missing = found, tries < 8 {
                try await Task.sleep(for: .milliseconds(250))
                lines = stageText(in: window)
                found = stageControl(label, in: region, edge: edge, lines: lines)
                tries += 1
            }
            // Every page is read once more right before the pointer leaves it, so the privacy check sees what it showed.
            timeline.saw(lines.map(\.0))
            mark(
                String(format: "found %@ in %.2f s (%d tries, %d lines on screen)", written, CACurrentMediaTime() - looked, tries, lines.count))
            let target: CGRect
            switch found {
            case .found(let frame): target = frame
            case .missing:
                throw NSError(domain: "Tiny", code: 65, userInfo: [NSLocalizedDescriptionKey: "No control labelled \(written) on screen"])
            case .ambiguous(let frames):
                let places = frames.map { "(\(Int($0.minX)), \(Int($0.minY)))" }.joined(separator: ", ")
                throw NSError(domain: "Tiny", code: 68, userInfo: [NSLocalizedDescriptionKey:
                    "\(written) is on screen \(frames.count) times, at \(places): write sidebar:\(label) or content:\(label)"])
            }
            return target
        }
        try await Task.sleep(for: .seconds(lead))
        for step in steps {
            switch step {
            case .screen(let screen, let seconds):
                state.screen = screen
                timeline.add("screen", label: String(describing: screen))
                mark("screen \(screen)")
                try await Task.sleep(for: .seconds(seconds))
            case .click(let label, let region, let seconds):
                let edge = state.sidebarWidth + 8
                let written = region.map { "\($0.rawValue):\(label)" } ?? label
                let target = try await locate(label, region)
                let point = CGPoint(x: target.midX, y: target.midY)
                let nav = region == .sidebar || (region == nil && target.minX < edge)
                timeline.add("move", label: written, rect: target, point: point, nav: nav)
                try await pointer.travel(to: point, over: stageTravel)
                timeline.add("press", label: written, rect: target, point: point)
                try await pointer.click(holding: stagePress)
                timeline.add("click", label: written, rect: target, point: point)
                mark("click \(written) at \(Int(target.midX)),\(Int(target.midY))")
                try await Task.sleep(for: .seconds(seconds))
            case .look(let label, let region, let seconds):
                let written = region.map { "\($0.rawValue):\(label)" } ?? label
                let target = try await locate(label, region)
                timeline.add("look", label: written, rect: target)
                mark("look \(written) at \(Int(target.midX)),\(Int(target.midY))")
                try await Task.sleep(for: .seconds(seconds))
            case .scroll(let seconds):
                timeline.saw(stageText(in: window).map(\.0))
                guard let scroll = tallestList(in: host) else { mark("scroll: no list"); continue }
                let frame = timeline.windowRect(scroll.convert(scroll.bounds, to: nil))
                let point = CGPoint(x: frame.midX, y: frame.minY + frame.height * 0.42)
                timeline.add("move", label: "list", rect: frame, point: point)
                try await pointer.travel(to: point, over: stageTravel)
                let duration = min(seconds, 1.6)
                timeline.add("scroll", label: "list", rect: frame, duration: duration)
                scrollToEnd(scroll, over: duration)
                mark("scroll")
                try await Task.sleep(for: .seconds(seconds))
            case .prepare: continue
            case .wait(let seconds):
                try await Task.sleep(for: .seconds(seconds))
            }
        }
        timeline.saw(stageText(in: window).map(\.0))
        timeline.add("end")
        mark("end")
        if let path = env["STAGE_TIMELINE"] { try timeline.write(to: URL(fileURLWithPath: path)) }
        withExtendedLifetime(window) {}
        ProcessInfo.processInfo.endActivity(activity)
        return true
    }

    // MARK: - A fixture that cannot reach this Mac

    /// What `NewLookPageFixture.state(sealed:)` puts in every slot the page fixture leaves to the real engine.
    struct StageSeal {
        let largeFiles: any LargeFilesEngine
        let duplicates: any DuplicatesEngine
        let cask: any CaskEngine
        let worktrees: any WorktreeEngine
        let browsers: any BrowsersEngine
        let tabs: any BrowserTabSource
        let loginItems: any LoginItemsEngine
        let docker: any DockerEngine
        let permissions: PermissionsState
        let home: URL
        let terminate: ActionState.Terminate
        let quitApp: ActionState.QuitApp
    }

    @MainActor static func stageSeal(defaults: UserDefaults, folder: URL) -> StageSeal {
        let home = folder.appendingPathComponent("home")
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let granted: @Sendable () -> PermissionObservation = { .observed("Granted (stage fixture)") }
        return StageSeal(
            largeFiles: DisplayLargeFilesEngine(),
            duplicates: DisplayDuplicatesEngine(scan: DuplicatesFixture.scan(.typical, empty: false, blocked: false),
                                                groups: DuplicatesFixture.groups(.typical)),
            cask: LookAppsFixtureCask(homebrew: .present, long: false),
            worktrees: StageWorktreeEngine(), browsers: DisplayBrowsersEngine(state: .normal),
            tabs: DisplayBrowserTabSource(access: .granted, list: BrowsersFixture.tabs(23)),
            loginItems: DisplayLoginItemsEngine(items: LoginItemsFixture.typical),
            docker: DockerFixture(),
            permissions: PermissionsState(
                defaults: defaults,
                probes: PermissionProbes(
                    fullDiskAccess: granted,
                    finderAutomation: granted,
                    safariData: granted),
                open: { _ in true }),
            home: home,
            terminate: { _, _ in throw FfiError.Io(detail: "A stage recording never quits a process.") },
            quitApp: { _ in .notSent })
    }

    /// Storage's folder tree and a fixed disk measurement, over `disk`.
    static func stageStorage(disk: FfiDiskCapacity, report: FfiDiskBreakdown) -> any StorageEngine {
        var engine = DisplayDiskEngine(capacity: disk)
        engine.report = report
        return engine
    }

    /// Paths inside `state` whose value is the real `Engine`, a few levels down. A new engine slot left to its default shows up here.
    @MainActor static func stageRealEngines(in state: AppState) -> [String] {
        var found: [String] = [], seen: Set<ObjectIdentifier> = []
        func walk(_ value: Any, _ path: String, _ depth: Int) {
            if value is Engine { found.append(path); return }
            let mirror = Mirror(reflecting: value)
            if mirror.displayStyle == .class {
                let id = ObjectIdentifier(value as AnyObject)
                guard !seen.contains(id) else { return }
                seen.insert(id)
            }
            guard depth < 4 else { return }
            for child in mirror.children { walk(child.value, path + "." + (child.label ?? "?"), depth + 1) }
        }
        walk(state, "state", 0)
        return found
    }

    // MARK: - Finding a control by its words, and clicking it

    enum StageMatch { case found(CGRect), missing, ambiguous([CGRect]) }

    /// The words `label` on screen now, read with Vision from the window's own drawing (SwiftUI builds no accessibility tree until an
    /// assistive app asks, so the words are what a person would aim at), within `region` when the tour names one. A whole line equal
    /// to the label wins over the label inside a longer line; two candidates of the same kind are ambiguous, never guessed.
    @MainActor static func stageControl(_ label: String, in region: StageRegion?, edge: CGFloat,
                                        lines: [(String, CGRect, (String) -> CGRect?)]) -> StageMatch {
        func inRegion(_ frame: CGRect) -> Bool {
            switch region {
            case .sidebar: frame.minX < edge
            case .content: frame.minX >= edge
            case nil: true
            }
        }
        let exact = lines.filter { $0.0 == label }.map(\.1).filter(inRegion)
        let inside = lines.compactMap { text, _, find in text != label && text.contains(label) ? find(label) : nil }.filter(inRegion)
        let candidates = exact.isEmpty ? inside : exact
        switch candidates.count {
        case 0: return .missing
        case 1: return .found(candidates[0])
        default: return .ambiguous(candidates)
        }
    }

    /// Runs one text request on a small drawing, only so Vision loads its model; what it reads does not matter.
    static func stageWarmUpText() {
        let size = NSSize(width: 240, height: 60)
        let image = NSImage(size: size, flipped: false) { _ in
            ("Overview" as NSString).draw(at: NSPoint(x: 12, y: 18), withAttributes: [.font: NSFont.systemFont(ofSize: TypeScale.size(.title))])
            return true
        }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: cg).perform([request])
    }

    /// Every line of text Vision reads in the window: its string, its box, and a way to box a part of it (window points).
    @MainActor static func stageText(in window: NSWindow) -> [(String, CGRect, (String) -> CGRect?)] {
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return [] }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let image = rep.cgImage else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch { print("STAGE text reader failed: \(error)") }
        let size = view.bounds.size
        func points(_ box: CGRect) -> CGRect {
            CGRect(x: box.minX * size.width, y: (1 - box.maxY) * size.height, width: box.width * size.width, height: box.height * size.height)
        }
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string
            return (
                text, points(observation.boundingBox),
                { part in
                    guard let range = text.range(of: part), let box = try? candidate.boundingBox(for: range) else { return nil }
                    return points(box.boundingBox)
                }
            )
        }
    }

    // MARK: - Scrolling

    @MainActor private static func tallestList(in root: NSView) -> NSScrollView? {
        var pending: [NSView] = [root], best: NSScrollView?
        var bestOverflow: CGFloat = 0
        while let view = pending.popLast() {
            if let scroll = view as? NSScrollView, let document = scroll.documentView {
                let overflow = document.bounds.height - scroll.contentSize.height
                if overflow > bestOverflow { best = scroll; bestOverflow = overflow }
            }
            pending += view.subviews
        }
        return best
    }

    /// Scrolls to the end with an eased animation, as a trackpad flick settles.
    @MainActor private static func scrollToEnd(_ scroll: NSScrollView, over seconds: TimeInterval) {
        guard let document = scroll.documentView else { return }
        let y = document.isFlipped ? document.bounds.maxY - scroll.contentSize.height : document.bounds.minY
        NSAnimationContext.runAnimationGroup { context in
            context.duration = seconds
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1)
            scroll.contentView.animator().setBoundsOrigin(NSPoint(x: scroll.contentView.bounds.minX, y: y))
        } completionHandler: {
            MainActor.assumeIsolated { scroll.reflectScrolledClipView(scroll.contentView) }
        }
    }
}

/// The stage's window reports the tour's pointer as the mouse. SwiftUI checks hover against where the mouse really is, which is
/// wherever the owner left it, so without this a hover drawn for the pointer is taken back on the next pass. Development only, and
/// only in the `--stage` process: the system's own mouse is never moved or read for anything else.
/// The stage's content: its window sits behind every other app and is never key, so without this AppKit would take the tour's first
/// press on a SwiftUI control as the click that brings the window forward, and the control would not act.
final class StageHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class StageWindow: NSWindow {
    /// The pointer in window coordinates (bottom-left origin).
    @MainActor static var current: StageWindow?
    var pointer: NSPoint?

    override var mouseLocationOutsideOfEventStream: NSPoint { pointer ?? super.mouseLocationOutsideOfEventStream }

    /// `NSEvent.mouseLocation` answers the pointer's screen position in this process.
    @MainActor static func takeOverMouseLocation() {
        guard let original = class_getClassMethod(NSEvent.self, #selector(getter: NSEvent.mouseLocation)),
            let stage = class_getClassMethod(NSEvent.self, #selector(getter: NSEvent.stageMouseLocation))
        else { return }
        method_exchangeImplementations(original, stage)
    }
}

extension NSEvent {
    /// After `takeOverMouseLocation`, this body answers `mouseLocation`, and `stageMouseLocation` calls the system's.
    @objc dynamic class var stageMouseLocation: NSPoint {
        MainActor.assumeIsolated {
            guard let window = StageWindow.current, let pointer = window.pointer else { return NSEvent.stageMouseLocation }
            return window.convertPoint(toScreen: pointer)
        }
    }
}

/// The tour's pointer: it moves like a hand on a trackpad (marketing/stage/shared/stage-motion.js: minimum-jerk speed, a slight bow,
/// a small overshoot and its correction, still between moves) and hands every frame's position to the tracking areas under it, as
/// AppKit does for a real mouse, so rows and buttons draw their own hover; presses go to the window as real mouse events. Each position goes into the timeline with the cursor the app asked for.
@MainActor final class StagePointer {
    private let window: StageWindow
    private let timeline: StageTimeline
    private(set) var position: CGPoint
    private var side = 1.0

    init(window: StageWindow, timeline: StageTimeline, at position: CGPoint) {
        self.window = window
        self.timeline = timeline
        self.position = position
        send(.mouseMoved)
    }

    func travel(to target: CGPoint, over seconds: Double) async throws {
        let from = position, dx = target.x - from.x, dy = target.y - from.y, length = max(hypot(dx, dy), 1)
        let bow = min(30, length * 0.07) * side
        side = -side
        let start = CACurrentMediaTime()
        while true {
            let p = min((CACurrentMediaTime() - start) / seconds, 1)
            let main = min(p / 0.85, 1), fix = max(0, min((p - 0.85) / 0.15, 1))
            let minJerk = main * main * main * (10 - 15 * main + 6 * main * main), outCubic = 1 - pow(1 - fix, 3)
            let k = minJerk * 1.012 - outCubic * 0.012
            let arc = sin(.pi * max(0, min(k, 1))) * bow
            position = CGPoint(x: from.x + dx * k - dy / length * arc, y: from.y + dy * k + dx / length * arc)
            send(.mouseMoved)
            if p >= 1 { break }
            try await Task.sleep(for: .milliseconds(16))
        }
    }

    /// A press and a release where the pointer is, as the trackpad sends them.
    func click(holding seconds: Double) async throws {
        send(.leftMouseDown)
        try await Task.sleep(for: .seconds(seconds))
        send(.leftMouseUp)
    }

    /// The tracking areas the pointer is inside, so it can say entered and exited as AppKit does for a real mouse.
    private var inside: Set<ObjectIdentifier> = []

    /// AppKit sends a real mouse's moves to the tracking areas under it, not to the window, so a window-level event shows no hover.
    /// The pointer does the same walk: every tracking area of every view, in its own coordinates.
    private func hover(at location: NSPoint) {
        guard let root = window.contentView else { return }
        var pending: [NSView] = [root], now: Set<ObjectIdentifier> = []
        while let view = pending.popLast() {
            pending += view.subviews
            for area in view.trackingAreas {
                guard let owner = area.owner as? NSResponder else { continue }
                let rect = area.options.contains(.inVisibleRect) ? view.visibleRect : area.rect
                let isIn = rect.contains(view.convert(location, from: nil))
                let id = ObjectIdentifier(area)
                func event(_ type: NSEvent.EventType) -> NSEvent? {
                    type == .mouseMoved
                        ? mouseEvent(.mouseMoved, at: location)
                        : NSEvent.enterExitEvent(
                            with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0,
                            userData: nil)
                }
                if isIn {
                    now.insert(id)
                    if !inside.contains(id), area.options.contains(.mouseEnteredAndExited), let e = event(.mouseEntered) {
                        owner.mouseEntered(with: e)
                    }
                    if area.options.contains(.mouseMoved), let e = event(.mouseMoved) { owner.mouseMoved(with: e) }
                } else if inside.contains(id), area.options.contains(.mouseEnteredAndExited), let e = event(.mouseExited) {
                    owner.mouseExited(with: e)
                }
            }
        }
        inside = now
    }

    private func mouseEvent(_ type: NSEvent.EventType, at location: NSPoint) -> NSEvent? {
        NSEvent.mouseEvent(
            with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0,
            clickCount: type == .mouseMoved ? 0 : 1, pressure: type == .leftMouseDown ? 1 : 0)
    }

    private func send(_ type: NSEvent.EventType) {
        let location = NSPoint(x: position.x, y: window.frame.height - position.y)
        window.pointer = location
        if type == .mouseMoved {
            // Moves go only to the tracking areas: through the window, AppKit checks them against the real mouse, which is outside,
            // and takes the hover back.
            hover(at: location)
        } else if let event = mouseEvent(type, at: location) {
            window.sendEvent(event)
        }
        timeline.addPointer(position, hand: NSCursor.current == NSCursor.pointingHand)
    }
}

/// Agent worktrees for a stage recording: none, and nothing can be moved.
struct StageWorktreeEngine: WorktreeEngine {
    func worktreeRemember(_ sessions: [FfiAgentProcess]) async {}
    func worktreeList(_ sessions: [FfiAgentProcess]) async throws -> FfiWorktreeList { FfiWorktreeList(gitMissing: nil, repos: []) }
    func worktreeSizes() async -> [FfiWorktreeSize] { [] }
    func worktreeMove(
        _ items: [FfiWorktreeMoveItem], sessions: [FfiAgentProcess], token: CancellationToken,
        progress: any ProgressListener
    ) async throws -> FfiWorktreeMoveReport {
        throw FfiError.Io(detail: "A stage recording never moves a worktree.")
    }
}

/// What the tour did and when, on the host clock (`CACurrentMediaTime`, the clock ScreenCaptureKit stamps its frames with).
@MainActor final class StageTimeline {
    private let window: NSWindow
    private var events: [[String: Any]] = []
    /// Every line of text read on screen during the tour, for the privacy check before a cut.
    private var screenText: Set<String> = []

    init(window: NSWindow) { self.window = window }

    func windowRect(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: window.frame.height - rect.maxY, width: rect.width, height: rect.height)
    }

    func add(_ kind: String, label: String? = nil, rect: CGRect? = nil, point: CGPoint? = nil, duration: Double? = nil, nav: Bool? = nil) {
        var event: [String: Any] = ["kind": kind, "host": CACurrentMediaTime()]
        if let label { event["label"] = label }
        if let rect { event["rect"] = [rect.minX, rect.minY, rect.width, rect.height] }
        if let point { event["point"] = [point.x, point.y] }
        if let nav { event["nav"] = nav }
        if let duration { event["duration"] = duration }
        events.append(event)
    }

    func saw(_ lines: [String]) { screenText.formUnion(lines) }

    func addPointer(_ point: CGPoint, hand: Bool) {
        events.append(["kind": "pointer", "host": CACurrentMediaTime(), "point": [point.x, point.y], "hand": hand])
    }

    func write(to url: URL) throws {
        // The window in global coordinates with a top-left origin, as ScreenCaptureKit reports the window it films, so the two can
        // be lined up exactly (the capture leaves out the window's invisible edge).
        let top = (NSScreen.screens.first?.frame.maxY ?? window.frame.maxY) - window.frame.maxY
        // The build the stage app came from (stage-build.json, written by marketing/tools/stage-build.sh), so a take names its commit.
        let build = Bundle.main.url(forResource: "stage-build", withExtension: "json")
            .flatMap { try? JSONSerialization.jsonObject(with: Data(contentsOf: $0)) } ?? [:]
        let body: [String: Any] = [
            "version": 1, "build": build,
            "window": [window.frame.width, window.frame.height], "travel": Main.stageTravel,
            "windowScreen": [window.frame.minX, top, window.frame.width, window.frame.height],
            "press": Main.stagePress, "events": events, "screenText": screenText.sorted(),
        ]
        try JSONSerialization.data(withJSONObject: body, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .atomic)
    }
}
#else
extension Main {
    @MainActor static func runStage(_ arguments: [String]) async throws -> Bool { false }
}
#endif
