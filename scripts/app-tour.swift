// The tour scripts/try-app.sh drives: it uses a running TinySift the way a person does, from outside, through the accessibility tree and
// real mouse clicks. It opens every tile, sheet, popover and Settings section, runs the scans, photographs each stop, and fails on a
// crash, a hang, a control that is missing or does nothing, or a scan that fails.
//
//   app-tour <app bundle> <output folder> <first|again>
//
// `first` is a Mac that never ran the app (the welcome cards must come up); `again` is a later launch.
//
// It only ever presses what `Allowed` names, and only when that control is what a click there would reach. Nothing in the list cleans,
// deletes, moves, uninstalls, quits another app or changes a setting of the app (the one answer it gives is no to automatic update checks):
// a new stop that needs another button adds it to that list, where a reviewer sees it.
import AppKit
import ApplicationServices
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)

// MARK: What may be pressed

enum Allowed {
    /// Buttons, by their exact name.
    static let buttons: Set<String> = [
        "Next", "Not Now", "Done", "Close",
        "Scan", "Scan Again", "Scan this Mac", "Scan Without It", "Find Duplicates", "Measure Disk", "Measure Again", "Stop",
        "Scan Everything", "Show all processes",
        // Sparkle's question on the second launch, whether to look for updates by itself. This answer keeps the tour offline.
        "Don’t Check",
    ]
    /// Board tiles, by the name their label starts with. Trash is not here: its tile empties the Trash.
    static let tiles: Set<String> = [
        "Disk", "Smart Clean", "Projects", "Large Files", "Duplicates", "Browsers", "Applications", "Login Items", "CPU", "Memory",
    ]
    /// The top bar's tabs, pressed only inside the group called Page: a button elsewhere may be called Clean.
    static let tabs: Set<String> = ["Board", "Clean", "Apps", "Monitor", "Settings"]
    /// Settings' rows, pressed only inside its list of sections.
    static let settings = ["General", "Menu Bar", "Monitor", "Alerts", "Agents", "Clean", "Permissions", "Updates", "About & Support"]
    /// The answers to a macOS permission question. Access is never given here.
    static let refusals = ["Don’t Allow", "Don't Allow", "Deny", "Not Now"]
}

// MARK: Accessibility

struct Node {
    let element: AXUIElement
    let role: String
    let subrole: String
    /// Title, description and value, the empty ones left out.
    let words: [String]
    let frame: CGRect
    let enabled: Bool

    var label: String { words.first ?? "" }
    func named(_ name: String) -> Bool { words.contains(name) }
    var isControl: Bool { ["AXButton", "AXRadioButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXLink", "AXTab"].contains(role) }
}

enum AX {
    static let names = [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
                        kAXPositionAttribute, kAXSizeAttribute, kAXEnabledAttribute, kAXChildrenAttribute] as [String]

    static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var out: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &out) == .success ? out : nil
    }

    static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] { value(element, name) as? [AXUIElement] ?? [] }

    static func read(_ element: AXUIElement) -> (node: Node, children: [AXUIElement])? {
        var out: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, AXCopyMultipleAttributeOptions(), &out) == .success,
              let values = out as? [AnyObject], values.count == names.count else { return nil }
        func text(_ index: Int) -> String { (values[index] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        var origin = CGPoint.zero, size = CGSize.zero
        // A missing attribute comes back as an AXValue holding an error, which these leave at zero.
        if CFGetTypeID(values[5]) == AXValueGetTypeID() { AXValueGetValue(values[5] as! AXValue, .cgPoint, &origin) }
        if CFGetTypeID(values[6]) == AXValueGetTypeID() { AXValueGetValue(values[6] as! AXValue, .cgSize, &size) }
        let node = Node(element: element, role: text(0), subrole: text(1), words: [text(2), text(3), text(4)].filter { !$0.isEmpty },
                        frame: CGRect(origin: origin, size: size), enabled: values[7] as? Bool ?? true)
        return (node, values[8] as? [AXUIElement] ?? [])
    }

    /// Everything under `roots`, parents first. The cap keeps a list of thousands of rows from taking minutes.
    static func walk(_ roots: [AXUIElement], cap: Int = 5000) -> [Node] {
        var found: [Node] = []
        var queue = roots
        var index = 0
        while index < queue.count, found.count < cap {
            if let (node, children) = read(queue[index]) {
                found.append(node)
                queue.append(contentsOf: children)
            }
            index += 1
        }
        return found
    }
}

// MARK: The record

struct Stop: Codable {
    enum Result: String, Codable { case passed, failed, warning }
    let name: String
    var result: Result
    var notes: [String]
    var pictures: [String]
    var seconds: Double
}

struct Failure: Error { let words: String }

/// Ends the whole tour: the app is gone or does not answer.
struct Fatal: Error { let words: String }

// MARK: The tour

final class Tour {
    let bundle: URL
    let out: URL
    let firstLaunch: Bool
    /// Ends a tour that goes on and on well before the job's own limit, whose end leaves no report.
    let deadline = Date().addingTimeInterval(25 * 60)
    var app: NSRunningApplication!
    var ax: AXUIElement!
    var stops: [Stop] = []
    /// The stop being made: its notes and pictures so far.
    /// `problems` fail the stop without ending it there; `warnings` only stand out in the report.
    var notes: [String] = [], problems: [String] = [], warnings: [String] = [], pictures: [String] = []
    var shot = 0

    init(bundle: URL, out: URL, firstLaunch: Bool) {
        self.bundle = bundle
        self.out = out
        self.firstLaunch = firstLaunch
    }

    // MARK: Looking

    func windows() throws -> [AXUIElement] {
        guard !app.isTerminated else { throw Fatal(words: "TinySift is no longer running.") }
        guard Date() < deadline else { throw Fatal(words: "The tour was not through in 25 minutes.") }
        var out: CFTypeRef?
        for attempt in 1...3 {
            let error = AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &out)
            if error == .success { return out as? [AXUIElement] ?? [] }
            if app.isTerminated { throw Fatal(words: "TinySift is no longer running.") }
            if error == .apiDisabled { throw Fatal(words: "This process may not read other apps: macOS refused Accessibility.") }
            // Each try waits up to the messaging timeout, so three are a main thread stuck for half a minute.
            if error == .cannotComplete, attempt == 3 { throw Fatal(words: "TinySift stopped answering for 30 seconds.") }
            pause(0.5)
        }
        return []
    }

    func nodes() throws -> [Node] { AX.walk(try windows()) }

    func control(_ name: String, in nodes: [Node]) -> Node? { nodes.first { $0.isControl && $0.named(name) } }

    func tile(_ name: String, in nodes: [Node]) -> Node? {
        nodes.first { $0.isControl && $0.words.contains { $0 == name || $0.hasPrefix(name + ", ") } }
    }

    func shows(_ words: String, in nodes: [Node]) -> Bool { nodes.contains { $0.words.contains { $0.contains(words) } } }

    /// A sheet is open: only a sheet has a button called Close (the window's own red button has a subrole).
    func sheetOpen(_ nodes: [Node]) -> Bool { nodes.contains { $0.role == "AXButton" && $0.subrole != "AXCloseButton" && $0.named("Close") } }

    func pause(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    /// Reads the app until `check` gives something, answering any macOS question that comes up meanwhile.
    func wait<T>(_ seconds: Double, _ check: ([Node]) throws -> T?) throws -> T? {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            if let found = try check(try nodes()) { return found }
            refuseQuestions()
            pause(0.4)
        } while Date() < deadline
        return nil
    }

    // MARK: Pressing

    func click(_ point: CGPoint, right: Bool = false) {
        let source = CGEventSource(stateID: .hidSystemState)
        func post(_ type: CGEventType) {
            CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: right ? .right : .left)?.post(tap: .cghidEventTap)
        }
        post(.mouseMoved); pause(0.15)
        post(right ? .rightMouseDown : .leftMouseDown); pause(0.06)
        post(right ? .rightMouseUp : .leftMouseUp); pause(0.35)
    }

    enum Kind { case button, tile, tab, section }

    static func allows(_ name: String, as kind: Kind) -> Bool {
        switch kind {
        case .button: Allowed.buttons.contains(name)
        case .tile: Allowed.tiles.contains { name == $0 || name.hasPrefix($0 + ", ") }
        case .tab: Allowed.tabs.contains(name)
        case .section: Allowed.settings.contains(name)
        }
    }

    /// A control of a named group: the top bar's Page, Settings' sections.
    func member(_ name: String, of group: String, in nodes: [Node]) -> Node? {
        nodes.first { $0.named(group) }.flatMap { list in AX.walk([list.element], cap: 100).first { $0.isControl && $0.named(name) } }
    }

    /// A real click in the middle of `node`, after bringing it into view.
    func press(_ node: Node, as kind: Kind = .button) throws {
        let name = node.label
        guard Self.allows(name, as: kind) else {
            throw Fatal(words: "The tour tried to press “\(name)”, which its list does not allow.")
        }
        try bringForward()
        AXUIElementPerformAction(node.element, "AXScrollToVisible" as CFString)
        pause(0.1)
        guard let now = AX.read(node.element)?.node, now.frame.width > 1, now.frame.height > 1 else {
            throw Failure(words: "“\(name)” was gone before it could be clicked.")
        }
        // The control under the name must still be the one that was allowed.
        guard now.label == name || (kind == .tile && Self.allows(now.label, as: .tile)) else { throw Failure(words: "“\(name)” turned into “\(now.label)” before the click.") }
        let point = CGPoint(x: now.frame.midX, y: now.frame.midY)
        if let cover = try cover(of: node.element, at: point) { throw Failure(words: "\(cover) covered “\(name)”, so it was not clicked.") }
        click(point)
    }

    /// What would take a click at `point` instead of `element`: another process, or another control of the app. Nil when the way is free.
    func cover(of element: AXUIElement, at point: CGPoint) throws -> String? {
        for attempt in 1...2 {
            var found: AXUIElement?, owner: pid_t = 0
            guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &found) == .success, var hit = found,
                  AXUIElementGetPid(hit, &owner) == .success else { return nil }
            if owner != app.processIdentifier {
                guard attempt == 2 else { refuseQuestions(); try bringForward(); continue }
                return processName(owner)
            }
            // The hit may be the control's own label or picture: the first control on the way up is what takes the click.
            for _ in 1...12 {
                if CFEqual(hit, element) { return nil }
                if let node = AX.read(hit)?.node, node.isControl {
                    let own = AX.read(element)?.node
                    return node.label == own?.label && node.frame == own?.frame ? nil : "“\(node.label)”"
                }
                guard let parent = AX.value(hit, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return nil }
                hit = parent as! AXUIElement
            }
            return nil
        }
        return nil
    }

    func processName(_ pid: pid_t) -> String {
        NSRunningApplication(processIdentifier: pid).map { $0.localizedName ?? $0.executableURL?.lastPathComponent ?? "Process \(pid)" } ?? "Process \(pid)"
    }

    /// A click on a window behind another app only brings it forward, and keys go to the app in front. Whoever took the front is noted.
    func bringForward() throws {
        pause(0.1)
        guard let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != app.processIdentifier else { return }
        notes.append("\(processName(front.processIdentifier)) was in front; TinySift was brought back.")
        // Opening it again is what the Dock icon does; macOS may ignore a plain activate() from a tool that is not in front itself.
        NSWorkspace.shared.openApplication(at: bundle, configuration: NSWorkspace.OpenConfiguration())
        let deadline = Date().addingTimeInterval(5)
        while NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier {
            guard Date() < deadline else { throw Failure(words: "TinySift did not come back to the front.") }
            pause(0.2)
        }
        pause(0.5)
    }

    func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) throws {
        try bringForward()
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
            pause(0.05)
        }
        pause(0.3)
    }

    func type(_ text: String) {
        for character in text {
            var units = Array(String(character).utf16)
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: &units)
                event?.post(tap: .cghidEventTap)
            }
            pause(0.05)
        }
    }

    // MARK: macOS questions

    /// macOS asks for permissions in windows of its own processes. Each is photographed, noted, and refused.
    func refuseQuestions() {
        for name in ["UserNotificationCenter", "CoreServicesUIAgent"] {
            for process in NSWorkspace.shared.runningApplications where process.executableURL?.lastPathComponent == name {
                let asker = AXUIElementCreateApplication(process.processIdentifier)
                AXUIElementSetMessagingTimeout(asker, 3)
                for window in AX.elements(asker, kAXWindowsAttribute) {
                    let nodes = AX.walk([window], cap: 200)
                    guard let refuse = Allowed.refusals.lazy.compactMap({ self.control($0, in: nodes) }).first else { continue }
                    let words = nodes.filter { $0.role == "AXStaticText" }.map(\.label).joined(separator: " ")
                    photographScreen("macos-asks")
                    notes.append("macOS asked: \(words) Answered \(refuse.label).")
                    if AXUIElementPerformAction(refuse.element, kAXPressAction as CFString) != .success {
                        click(CGPoint(x: refuse.frame.midX, y: refuse.frame.midY))
                    }
                    pause(0.8)
                }
            }
        }
    }

    // MARK: Pictures

    private func capture(_ name: String, _ arguments: [String]) {
        shot += 1
        let file = String(format: "%02d-%@.png", shot, name)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x"] + arguments + [out.appendingPathComponent(file).path]
        guard (try? process.run()) != nil else { return warnings.append("No picture of \(name).") }
        process.waitUntilExit()
        let picture = out.appendingPathComponent(file)
        guard let drawn = NSBitmapImageRep.imageReps(withContentsOf: picture)?.first as? NSBitmapImageRep else { return warnings.append("No picture of \(name).") }
        pictures.append(file)
        // One flat colour all over is a window that drew nothing, or a capture macOS refused.
        var colours = Set<String>()
        for x in stride(from: 0, to: drawn.pixelsWide, by: max(drawn.pixelsWide / 40, 1)) {
            for y in stride(from: 0, to: drawn.pixelsHigh, by: max(drawn.pixelsHigh / 40, 1)) {
                if let colour = drawn.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) {
                    colours.insert("\(Int(colour.redComponent * 32)) \(Int(colour.greenComponent * 32)) \(Int(colour.blueComponent * 32))")
                }
            }
        }
        if colours.count < 4 { problems.append("The picture of \(name) is blank.") }
    }

    /// The app's largest window, without its shadow.
    func photograph(_ name: String) {
        pause(0.5)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let own = list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == app.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0 }
        func area(_ window: [String: Any]) -> Double {
            let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
            return (bounds["Width"] ?? 0) * (bounds["Height"] ?? 0)
        }
        guard let window = own.max(by: { area($0) < area($1) }), let number = window[kCGWindowNumber as String] as? Int else {
            return photographScreen(name)
        }
        capture(name, ["-o", "-l", String(number)])
    }

    /// The whole screen, for what stands outside the window: popovers, menus, macOS questions.
    func photographScreen(_ name: String) {
        pause(0.3)
        capture(name, [])
    }

    // MARK: Stops

    /// One stop. A failure is recorded and the tour goes on from the board; a crash or a hang ends it.
    func stop(_ name: String, _ body: () throws -> Void) throws {
        print("→ \(name)")
        notes = []; problems = []; warnings = []; pictures = []
        let started = Date()
        var result = Stop.Result.passed
        var fatal: Fatal?
        do {
            try body()
            _ = try windows()
            refuseQuestions()
        } catch let failure as Failure {
            result = .failed
            notes.insert(failure.words, at: 0)
            let front = NSWorkspace.shared.frontmostApplication.map { processName($0.processIdentifier) } ?? "nothing"
            notes.append("In front: \(front). Buttons in sight: " + (AX.walk(AX.elements(ax, kAXWindowsAttribute), cap: 1500).filter(\.isControl).map(\.label)
                .filter { !$0.isEmpty }.prefix(30).joined(separator: "; ")) + ".")
            photographScreen("failed-" + slug(name))
        } catch let error as Fatal {
            result = .failed
            notes.insert(error.words, at: 0)
            photographScreen("ended-" + slug(name))
            fatal = error
        } catch let quit as Quit {
            throw quit
        } catch {
            result = .failed
            notes.insert("The tour itself failed: \(error)", at: 0)
        }
        if !problems.isEmpty { result = .failed }
        if result == .passed, !warnings.isEmpty { result = .warning }
        stops.append(Stop(name: name, result: result, notes: problems + warnings + notes, pictures: pictures, seconds: Date().timeIntervalSince(started)))
        print("  \(result.rawValue)" + (problems + warnings + notes).map { "\n    \($0)" }.joined())
        if let fatal { throw fatal }
        if result == .failed { try backToBoard() }
    }

    func slug(_ name: String) -> String {
        name.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: "-")
    }

    /// Closes whatever a failed stop left open, so the next one starts where a person would.
    func backToBoard() throws {
        for _ in 1...4 {
            let nodes = try nodes()
            // Esc also closes what has no Close: Search, a popover, a menu.
            if let close = nodes.first(where: { $0.role == "AXButton" && $0.subrole != "AXCloseButton" && $0.named("Close") }) { try? press(close) }
            else { try? key(53) }
            pause(0.5)
            let left = try self.nodes()
            if !sheetOpen(left), tile("Disk", in: left) != nil { return }
        }
    }

    /// The tile, looked for on each of the board's tabs where the build has them.
    func findTile(_ name: String) throws -> Node {
        if let found = try wait(8, { self.tile(name, in: $0) }) { return found }
        for tab in ["Apps", "Monitor", "Clean"] {
            guard let step = member(tab, of: "Page", in: try nodes()) else { continue }
            try press(step, as: .tab)
            if let found = try wait(3, { self.tile(name, in: $0) }) { return found }
        }
        throw Failure(words: "The board has no \(name) tile.")
    }

    func openSheet(_ name: String) throws {
        try press(try findTile(name), as: .tile)
        guard try wait(8, { self.sheetOpen($0) ? true : nil }) != nil else { throw Failure(words: "A click on \(name) opened nothing.") }
    }

    func closeSheet() throws {
        guard let close = try nodes().first(where: { $0.role == "AXButton" && $0.subrole != "AXCloseButton" && $0.named("Close") }) else {
            throw Failure(words: "The sheet has no Close button.")
        }
        try press(close)
        guard try wait(5, { self.sheetOpen($0) ? nil : true }) != nil else { throw Failure(words: "Close did not close the sheet.") }
    }

    /// Presses the first of `starts` the sheet offers and waits for the scan to end; one still running after `limit` is stopped.
    func scan(_ starts: [String], limit: Double) throws {
        guard let start = try wait(6, { nodes in starts.lazy.compactMap { self.control($0, in: nodes) }.first { $0.enabled } }) else {
            throw Failure(words: "No button starts the scan (looked for \(starts.joined(separator: ", "))).")
        }
        func fresh(_ nodes: [Node]) -> Int { nodes.filter { $0.words.contains { $0.contains("just now") } }.count }
        let before = fresh(try nodes())
        try press(start)
        // Stop or the question about access shows that it began. A very fast scan shows only in what it leaves: another button in the place
        // of the one pressed, or an age that now reads "just now".
        let began = try wait(6) { nodes -> Bool? in
            if self.control("Stop", in: nodes) != nil || self.control("Scan Without It", in: nodes) != nil { return true }
            return self.control(start.label, in: nodes) == nil || fresh(nodes) > before ? true : nil
        }
        guard began != nil else { throw Failure(words: "A click on \(start.label) started nothing.") }
        try waitForScan(limit: limit)
    }

    func waitForScan(limit: Double) throws {
        let started = Date()
        // A scan shows Stop while it runs. A fast one may be over before the first look, so its absence for two seconds counts as the end.
        var quietSince: Date?
        while Date().timeIntervalSince(started) < limit {
            let nodes = try nodes()
            refuseQuestions()
            if let without = control("Scan Without It", in: nodes) {
                if firstLaunch { notes.append("Asked for Full Disk Access; went on without it.") }
                else { problems.append("It asked for Full Disk Access, which this Mac had given it.") }
                try press(without)
                quietSince = nil
            } else if control("Stop", in: nodes) != nil {
                quietSince = nil
            } else if let since = quietSince {
                if Date().timeIntervalSince(since) > 2 {
                    notes.append("Took \(Int(Date().timeIntervalSince(started))) s.")
                    return try checkFailed(nodes)
                }
            } else { quietSince = Date() }
            pause(0.4)
        }
        problems.append("Still scanning after \(Int(limit)) s, so it was stopped.")
        if let stop = control("Stop", in: try nodes()) { try press(stop) }
        guard try wait(20, { self.control("Stop", in: $0) == nil ? true : nil }) != nil else { throw Failure(words: "Stop did not stop the scan in 20 s.") }
    }

    /// The app's own words for a scan or a read that failed (CleanStageCopy, BrowsersCopy, DuplicatesModel, ProjectsModel, LoginItemsCopy,
    /// BoardApplicationsSheetView, ScanEverything, CleanCopy). New wording for a failure belongs here too.
    static let failures = ["scan failed", "measuring failed", "the scan couldn’t finish", "the measurement couldn’t finish", "could not read your projects",
                           "couldn’t read your apps", "no apps found", "couldn’t read what starts on its own", "nothing was scanned",
                           "did not finish", "could not start", "not every tool finished", "cannot be trusted", "another operation is running"]

    func checkFailed(_ nodes: [Node]) throws {
        for node in nodes {
            for said in node.words where Self.failures.contains(where: { said.lowercased().contains($0) }) { throw Failure(words: "The app says “\(said)”.") }
        }
    }

    // MARK: The way round

    func launch() throws {
        let configuration = NSWorkspace.OpenConfiguration()
        var opened: NSRunningApplication?, problem: Error?, done = false
        NSWorkspace.shared.openApplication(at: bundle, configuration: configuration) { app, error in
            DispatchQueue.main.async { opened = app; problem = error; done = true }
        }
        let deadline = Date().addingTimeInterval(60)
        while !done, Date() < deadline { pause(0.2) }
        guard let opened else { throw Fatal(words: "macOS could not open the app: \(problem?.localizedDescription ?? "no answer in 60 s").") }
        app = opened
        ax = AXUIElementCreateApplication(opened.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 10)
    }

    func run() throws {
        try stop("Open the app") {
            try launch()
            guard try wait(30, { $0.contains { $0.role == "AXWindow" } ? true : nil }) != nil else { throw Failure(words: "No window in 30 s.") }
            pause(2)
            photograph("first-window")
        }
        try stop("Welcome cards") { try welcome() }
        // Its window stands over the board, so it is answered first. A build with no update feed never asks.
        try stop("Update question") {
            guard let answer = try wait(firstLaunch ? 1 : 4, { self.control("Don’t Check", in: $0) }) else { return notes.append("Not asked.") }
            photographScreen("update-question")
            try press(answer)
            guard try wait(5, { self.control("Don’t Check", in: $0) == nil ? true : nil }) != nil else { throw Failure(words: "Don’t Check did not close it.") }
            notes.append("Answered Don’t Check.")
        }
        try stop("Board") { try board() }
        // Each with the file or folder scripts/try-app.sh put on this Mac for it to find.
        for (name, starts, slow, finds) in [("Disk", ["Measure Disk", "Measure Again"], 240.0, nil), ("Smart Clean", ["Scan this Mac", "Scan Again"], 240, nil),
                                            ("Projects", ["Scan", "Scan Again"], 120, "tour-project"), ("Large Files", ["Scan", "Scan Again"], 120, "tour-large"),
                                            ("Duplicates", ["Find Duplicates", "Scan Again"], 180, "tour-copy"), ("Browsers", ["Scan", "Scan Again"], 120, nil)]
            as [(String, [String], Double, String?)] {
            try stop(name) {
                if name == "Smart Clean" { try openSmartClean() } else { try openSheet(name) }
                photograph(slug(name))
                // The first click on Smart Clean's tile already starts its scan.
                let open = try nodes()
                if control("Stop", in: open) != nil || control("Scan Without It", in: open) != nil { try waitForScan(limit: slow) }
                else { try scan(starts, limit: slow) }
                photograph(slug(name) + "-scanned")
                if let finds, !shows(finds, in: try nodes()) { throw Failure(words: "The scan did not find \(finds), which is on this Mac.") }
                try closeSheet()
                // Every Mac has some cache, so its tile ends on a size.
                if name == "Smart Clean" {
                    let label = try findTile(name).label
                    guard label.range(of: "[0-9] (KB|MB|GB|TB)", options: .regularExpression) != nil else { throw Failure(words: "Smart Clean found nothing on this Mac: \(label).") }
                }
            }
        }
        for name in ["Applications", "Login Items"] {
            try stop(name) {
                try openSheet(name)
                pause(4)
                guard try wait(30, { nodes in ["Reading your apps…", "Reading…"].contains { self.shows($0, in: nodes) } ? nil : true }) != nil else {
                    throw Failure(words: "\(name) was still reading after 30 s.")
                }
                let read = try nodes()
                try checkFailed(read)
                if shows("The update check failed", in: read) { warnings.append("The update check failed.") }
                photograph(slug(name))
                try closeSheet()
            }
        }
        for name in ["CPU", "Memory"] {
            try stop(name) {
                try press(try findTile(name), as: .tile)
                guard let all = try wait(6, { nodes in nodes.first { $0.named("Show all processes") } }) else {
                    throw Failure(words: "A click on \(name) opened no popover.")
                }
                photographScreen(slug(name) + "-popover")
                try press(all)
                guard try wait(6, { self.sheetOpen($0) ? true : nil }) != nil else { throw Failure(words: "Show all processes opened no sheet.") }
                pause(2)
                photograph(slug(name) + "-processes")
                try closeSheet()
            }
        }
        try stop("Search") {
            func field(_ nodes: [Node]) -> Node? { nodes.first { $0.role == "AXTextField" && $0.words.contains { $0.hasPrefix("Search apps, sessions, ") } } }
            // A person types once the cursor is in the field.
            try bringForward()
            let asked = Date()
            try key(40, .maskCommand) // K
            guard try wait(8, { nodes in field(nodes).flatMap { AX.value($0.element, kAXFocusedAttribute) as? Bool == true ? $0 : nil } }) != nil else {
                throw Failure(words: field(try nodes()) == nil ? "⌘K opened no search field." : "The Search field did not take the keyboard in 8 s.")
            }
            let late = Date().timeIntervalSince(asked)
            let took = String(format: "The field had the keyboard %.1f s after ⌘K, as the tour saw it.", late)
            if late > 2 { warnings.append(took) } else { notes.append(took) }
            try bringForward()
            type("trash")
            guard try wait(4, { nodes in field(nodes)?.named("trash") == true ? true : nil }) != nil else {
                throw Failure(words: "Search holds “\(field(try nodes())?.words.joined(separator: " / ") ?? "")” after “trash” was typed.")
            }
            pause(1)
            photograph("search")
            try key(53) // Esc
            guard try wait(4, { nodes in nodes.contains { $0.role == "AXTextField" && $0.named("trash") } ? nil : true }) != nil else {
                throw Failure(words: "Esc did not close Search.")
            }
        }
        for section in Allowed.settings {
            try stop("Settings, \(section)") { try settings(section) }
        }
        try stop("Back to the board") {
            let nodes = try nodes()
            guard let back = member("Board", of: "Page", in: nodes) ?? member("Clean", of: "Page", in: nodes) else { throw Failure(words: "No way back from Settings.") }
            try press(back, as: .tab)
            _ = try findTile("Disk")
            photograph("board-after")
        }
        try stop("Scan Everything") {
            // Its button names the last results once there are some.
            guard let everything = try nodes().first(where: { $0.isControl && $0.named("Scan Everything") }) else { throw Failure(words: "No Scan Everything button.") }
            try press(everything)
            guard try wait(8, { self.sheetOpen($0) ? true : nil }) != nil else { throw Failure(words: "Scan Everything opened no sheet.") }
            guard try wait(6, { self.control("Stop", in: $0) ?? self.control("Scan Without It", in: $0) }) != nil else { throw Failure(words: "Scan Everything started nothing.") }
            try waitForScan(limit: 420)
            photograph("scan-everything")
            try closeSheet()
        }
        try stop("Menu bar") { try menuBar() }
        try stop("Close the window and open the app again") {
            try key(13, .maskCommand) // W
            guard try wait(6, { $0.contains { $0.role == "AXWindow" && $0.subrole == "AXStandardWindow" } ? nil : true }) != nil else {
                throw Failure(words: "⌘W did not close the window.")
            }
            pause(1)
            photographScreen("window-closed")
            let process = app.processIdentifier
            try launch()
            guard app.processIdentifier == process else { throw Failure(words: "Opening the app again started a second copy.") }
            _ = try findTile("Disk")
            photograph("window-reopened")
        }
        try stop("Memory and CPU at rest") { try rest() }
        try stop("Quit") { try quit() }
    }

    func welcome() throws {
        var seen = 0
        while seen < 8 {
            let nodes = try nodes()
            // Next first; the usage and Full Disk Access cards are refused, as someone in a hurry would.
            guard let step = control("Next", in: nodes) ?? control("Not Now", in: nodes) ?? control("Done", in: nodes) else { break }
            seen += 1
            photograph("welcome-\(seen)")
            let before = nodes.filter { $0.role == "AXHeading" || $0.role == "AXStaticText" }.map(\.label)
            try press(step)
            guard try wait(5, { now in now.filter { $0.role == "AXHeading" || $0.role == "AXStaticText" }.map(\.label) == before ? nil : true }) != nil else {
                throw Failure(words: "“\(step.label)” on card \(seen) did nothing.")
            }
            pause(0.6)
        }
        if firstLaunch, seen == 0 { throw Failure(words: "A Mac that never ran TinySift saw no welcome card.") }
        if !firstLaunch, seen > 0 { throw Failure(words: "The welcome cards came back on a later launch.") }
        notes.append(seen == 0 ? "None, as expected." : "\(seen) cards.")
    }

    func board() throws {
        // Live readings need two samples.
        pause(4)
        let nodes = try nodes()
        photograph("board")
        var missing: [String] = []
        for name in Allowed.tiles.sorted() where tile(name, in: nodes) == nil { missing.append(name) }
        // With the board's tabs each tile is on one of them, which its own stop finds.
        if !missing.isEmpty, member("Board", of: "Page", in: nodes) != nil { throw Failure(words: "The board has no \(missing.joined(separator: ", ")).") }
        for name in ["CPU", "Memory", "Disk"] {
            if let label = tile(name, in: nodes)?.label, label.contains("Unavailable") || label.contains("Collecting") { problems.append("\(name) has no reading: \(label).") }
        }
    }

    func openSmartClean() throws {
        try press(try findTile("Smart Clean"), as: .tile)
        // The first click scans on the tile itself or asks about access in the sheet; the next one opens the sheet.
        for _ in 1...2 {
            if try wait(4, { self.sheetOpen($0) ? true : nil }) != nil { return }
            try press(try findTile("Smart Clean"), as: .tile)
        }
        guard try wait(4, { self.sheetOpen($0) ? true : nil }) != nil else { throw Failure(words: "Clicks on Smart Clean opened no sheet.") }
    }

    func settings(_ section: String) throws {
        var nodes = try nodes()
        if nodes.first(where: { $0.named("Settings sections") }) == nil {
            guard let tab = member("Settings", of: "Page", in: nodes) else { throw Failure(words: "No Settings tab.") }
            try press(tab, as: .tab)
            guard try wait(5, { $0.first { $0.named("Settings sections") } }) != nil else { throw Failure(words: "The Settings tab opened no sections.") }
            nodes = try self.nodes()
        }
        guard let row = member(section, of: "Settings sections", in: nodes) else { throw Failure(words: "Settings has no \(section).") }
        let before = nodes.map(\.label)
        try press(row, as: .section)
        pause(0.8)
        // General is picked already when Settings opens.
        if section != Allowed.settings[0], try self.nodes().map(\.label) == before { throw Failure(words: "A click on \(section) changed nothing.") }
        photograph("settings-" + slug(section))
        if section == "Permissions" {
            // Its first status is Full Disk Access. The later round is only worth its name when the app has it.
            let states = ["Access observed", "Access blocked", "Not verified"]
            let state = try wait(6) { nodes in nodes.lazy.flatMap(\.words).first { word in states.contains { word.contains($0) } } }
            notes.append("Full Disk Access: \(state ?? "no status").")
            if !firstLaunch, state?.contains(states[0]) != true { problems.append("The app does not see the Full Disk Access this Mac gave it.") }
        }
    }

    func menuBar() throws {
        guard let bar = AX.value(ax, "AXExtrasMenuBar"), let item = AX.walk([bar as! AXUIElement], cap: 20).first(where: { $0.role == "AXMenuBarItem" }) else {
            throw Failure(words: "TinySift has no menu bar item.")
        }
        let main = try nodes().filter { $0.isControl }.count
        click(CGPoint(x: item.frame.midX, y: item.frame.midY))
        pause(1.5)
        photographScreen("menu-bar-popover")
        // The popover is a window of its own, or hangs from the item.
        let open = try nodes().filter { $0.isControl }.count + AX.walk([item.element]).filter { $0.isControl }.count
        guard open > main else { throw Failure(words: "A click on the menu bar item opened nothing.") }
        try key(53)
        pause(0.5)
        click(CGPoint(x: item.frame.midX, y: item.frame.midY), right: true)
        pause(0.8)
        photographScreen("menu-bar-menu")
        let shown = AX.walk([item.element], cap: 200) + (try nodes())
        let menu = shown.contains { $0.role == "AXMenuItem" }
        try key(53)
        if !menu { warnings.append("A right click on the menu bar item showed no menu the tour could read.") }
    }

    /// What the app takes once everything it scanned is over: a figure for the report, and a warning for a runaway.
    func rest() throws {
        pause(10)
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/top")
        process.arguments = ["-l", "2", "-s", "8", "-pid", String(app.processIdentifier), "-stats", "cpu,mem"]
        process.standardOutput = pipe
        try process.run()
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        let last = text.split(separator: "\n").last?.split(separator: " ").map(String.init) ?? []
        guard last.count >= 2, let cpu = Double(last[0]) else { return warnings.append("top gave no figure.") }
        notes.append("CPU \(last[0])% of one core, memory \(last[1]).")
        if cpu > 25 { warnings.append("TinySift keeps using \(last[0])% of a core with nothing running.") }
    }

    func quit() throws {
        try key(12, .maskCommand) // Q
        let deadline = Date().addingTimeInterval(15)
        while !app.isTerminated, Date() < deadline { pause(0.3) }
        guard app.isTerminated else {
            photographScreen("still-running")
            app.forceTerminate()
            throw Failure(words: "⌘Q did not quit the app in 15 s.")
        }
        // `stop` looks at the app once more, which is right for every other stop.
        throw Quit()
    }
}

/// The tour's normal end.
struct Quit: Error {}

// MARK: Main

let arguments = CommandLine.arguments
guard arguments.count == 4, ["first", "again"].contains(arguments[3]) else {
    FileHandle.standardError.write(Data("usage: app-tour <app bundle> <output folder> <first|again>\n".utf8))
    exit(2)
}
// The shell script refuses a real Mac too; this holds however the tour is started.
var virtual: Int32 = 0
var size = MemoryLayout<Int32>.size
guard sysctlbyname("kern.hv_vmm_present", &virtual, &size, nil, 0) == 0, virtual == 1 else {
    FileHandle.standardError.write(Data("The tour runs in a virtual machine only: it takes the mouse and scans the disk.\n".utf8))
    exit(2)
}
let output = URL(fileURLWithPath: arguments[2], isDirectory: true)
let tour = Tour(bundle: URL(fileURLWithPath: arguments[1]), out: output, firstLaunch: arguments[3] == "first")
var ended = false
do { try tour.run() } catch is Quit {
    tour.stops.append(Stop(name: "Quit", result: .passed, notes: tour.notes, pictures: tour.pictures, seconds: 0))
    print("  passed")
    ended = true
} catch let fatal as Fatal {
    print("ENDED: \(fatal.words)")
} catch { print("ENDED: \(error)") }

let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
try encoder.encode(tour.stops).write(to: output.appendingPathComponent("stops.json"))
exit(ended && !tour.stops.contains { $0.result == .failed } ? 0 : 1)
