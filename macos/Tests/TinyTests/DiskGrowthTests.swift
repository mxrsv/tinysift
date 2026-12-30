import Foundation
import TinyEngine

/// Where the disk grew (D313, D314): the week of measurements kept, which two are compared, rows that add up to the change and name the
/// tool that can clean them, and when a measurement starts by itself.
@MainActor enum DiskGrowthTests {
    static func run() async throws {
        try oneMeasurementADayIsKeptForAWeek()
        try theNearestEarlierMeasurementIsCompared()
        try measurementsWithAndWithoutAccessNeverCompare()
        try theFileRoundTripsAndACorruptOneIsEmpty()
        try rowsAddUpToTheChange()
        try aFolderIsTakenOutOfTheItemThatHoldsIt()
        try oppositeChangesInOneItemBothShow()
        try foldersCrossingTheListedSizeInventNothing()
        try placesOfOneThingAreOneRow()
        try anAppsPlacesAreItsData()
        try whatGrewNamesTheToolThatCleansIt()
        try theSheetListsWhatChanged()
        try theSheetSaysWhyThereIsNothingToList()
        try aRowActsOnThePlaceThatChanged()
        try aCacheNamesTheGroupThatTakesIt()
        try reviewOpensTheToolAtItsGroup()
        try await aFinishedMeasurementIsKept()
        try aMeasurementIsDueOnceADay()
        try await theScheduleMeasuresOnceAndStepsAside()
        print("PASS: 19 disk growth checks (the sheet's What Changed, why it has nothing to list, a row acts on its own place, a cache's group, Review opens the tool, one measurement a day for a week, the nearest earlier one compared, access never mixed, file round trip, rows add up, folders out of their item, opposite changes both show, folders crossing the listed size invent nothing, one row for one thing, an app's data, the tool named, history kept and saved, due once a day, the schedule measures once and steps aside)")
    }

    private static let base = Date(timeIntervalSince1970: 1_798_000_000)
    private static let day: TimeInterval = 86_400
    private static let noApps = LookDiskApps { _ in nil }
    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private static func megabytes(_ count: Double) -> UInt64 { UInt64(count * 1_000_000) }

    private static func place(_ name: String, _ mb: Double, _ kind: DiskGrowthEntry.Place.Kind = .folder,
                              inside: [(String, Double)] = []) -> DiskGrowthEntry.Place {
        DiskGrowthEntry.Place(name: name, path: kind == .volume ? nil : name.replacingOccurrences(of: "~", with: "/Users/me"), kind: kind,
                              bytes: megabytes(mb), inside: inside.map { DiskGrowthEntry.Folder(name: $0.0, bytes: megabytes($0.1)) })
    }

    /// `used` is what the places and the gap hold, plus `other` MB in items too small to be listed.
    private static func entry(_ days: Double, _ places: [DiskGrowthEntry.Place] = [], notMeasured: Double = 0, other: Double = 0,
                              withAccess: Bool = true, total: UInt64? = nil) -> DiskGrowthEntry {
        DiskGrowthEntry(at: base.addingTimeInterval(days * day), seconds: 40, withAccess: withAccess, total: total,
                        used: places.reduce(megabytes(notMeasured + other)) { $0 + $1.bytes }, notMeasured: megabytes(notMeasured), places: places)
    }

    private static func growth(_ old: DiskGrowthEntry, _ new: DiskGrowthEntry, apps: LookDiskApps = noApps) throws -> DiskGrowth {
        let growth = DiskGrowth(from: old, to: new, apps: apps)
        let named = (growth.grew + growth.shrank).reduce(0) { $0 + $1.change }
        try check(named + growth.smaller == growth.total && growth.total == Int64(new.used) - Int64(old.used), "the rows add up to the change in used space")
        try check(Set((growth.grew + growth.shrank).map(\.id)).count == growth.grew.count + growth.shrank.count, "each row once")
        return growth
    }

    private static func changes(_ rows: [DiskGrowth.Row]) -> [String: Int] {
        Dictionary(rows.map { ($0.name, Int($0.change / 1_000_000)) }, uniquingKeysWith: +)
    }

    // MARK: History

    private static func oneMeasurementADayIsKeptForAWeek() throws {
        var history = DiskGrowthHistory()
        for step in 0...12 { history.append(entry(Double(step)), calendar: utc) }
        try check(history.entries.map(\.at) == (4...12).map { base.addingTimeInterval(Double($0) * day) }, "eight days back, oldest first")
        history.append(entry(12.01, other: 5), calendar: utc)
        try check(history.entries.count == 8 && history.entries.last?.used == megabytes(5), "a day's newest measurement replaces its earlier one")
        history.append(entry(6), calendar: utc)
        try check(DiskGrowthHistory([entry(0, total: 500), entry(1, total: 1_000)], calendar: utc).pair(.day) == nil
                  && DiskGrowthHistory([entry(0), entry(1, total: 1_000)], calendar: utc).pair(.day) != nil, "another Mac's disk is not compared")
        try check(DiskGrowthHistory([entry(0), entry(0.79)], calendar: utc).pair(.day) != nil, "two of one date far enough apart to compare both stay")
        try check(history.entries.map(\.at) == [5, 6].map { base.addingTimeInterval($0 * day) }, "a clock set back drops what is dated after it")
    }

    private static func theNearestEarlierMeasurementIsCompared() throws {
        try check(DiskGrowthHistory([entry(0)], calendar: utc).pair(.week) == nil, "one measurement has nothing to compare with")
        let near = DiskGrowthHistory([entry(0.6), entry(1.1)], calendar: utc)
        try check(near.entries.count == 2 && near.pair(.day) == nil && near.spans.isEmpty, "twelve hours apart is no day")
        let two = DiskGrowthHistory([entry(0), entry(1)], calendar: utc)
        try check(two.pair(.day)?.from == entry(0) && two.pair(.week)?.from == entry(0) && two.spans == [.week], "with two, one comparison and no choice")
        let week = DiskGrowthHistory((0...7).map { entry(Double($0)) }, calendar: utc)
        try check(week.pair(.day)?.from == entry(6) && week.pair(.week)?.from == entry(0) && week.spans == [.day, .week], "a day back, and a week back")
        try check(week.pair(.week)?.to == entry(7), "always against the newest")
    }

    private static func measurementsWithAndWithoutAccessNeverCompare() throws {
        let history = DiskGrowthHistory([entry(0), entry(1, withAccess: false), entry(2)], calendar: utc)
        try check(history.pair(.day)?.from == entry(0), "the measurement without access is passed over")
        try check(DiskGrowthHistory([entry(0, withAccess: false), entry(1)], calendar: utc).pair(.day) == nil,
                  "granting access is not the disk growing")
    }

    private static func theFileRoundTripsAndACorruptOneIsEmpty() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-disk-growth-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DiskGrowthStore(file: folder.appendingPathComponent("nested/\(DiskGrowthStore.fileName)"))
        try check(store.load() == DiskGrowthHistory(), "no file is an empty history")
        let history = DiskGrowthHistory([entry(0), entry(2, [place("~/Library/Developer", 900, inside: [("Xcode", 800)])], notMeasured: 7)])
        try check(store.save(history) && store.load(now: base.addingTimeInterval(3 * day)) == history, "what was saved comes back whole")
        try check(store.load(now: base.addingTimeInterval(day)).entries == [entry(0)], "a measurement dated after now is not read")
        try Data("{\"version\":99,\"entries\":[]}".utf8).write(to: store.file)
        try check(store.load() == DiskGrowthHistory(), "another version is not read")
        try Data("{".utf8).write(to: store.file)
        try check(store.load() == DiskGrowthHistory(), "a corrupt file is empty")
    }

    // MARK: The Disk sheet (D345)

    private static func sheet(_ history: DiskGrowthHistory?, measured: Double = 7, now: Double = 7.1, list: BoardDiskSheet.List = .changed,
                              span: DiskGrowthSpan = .week, level: BoardDiskSheet.Level = .disk, query: String = "", access: Bool = true) -> BoardDiskSheet {
        var inputs = BoardDiskSheet.Inputs(diskName: "Macintosh HD", report: DiskBreakdownTests.report(), measuredAt: base.addingTimeInterval(measured * day),
                                           now: base.addingTimeInterval(now * day))
        inputs.history = history
        inputs.list = list
        inputs.span = span
        inputs.query = query
        inputs.accessObserved = access
        return BoardDiskSheet(inputs: inputs, level: level, apps: noApps)
    }

    private static func rows(_ sheet: BoardDiskSheet) throws -> [BoardDiskSheet.Row] {
        guard case .rows(let rows) = sheet.body else { throw CheckFailure(message: "rows expected: \(sheet.body)") }
        return rows
    }

    private static func unwrap<Value>(_ value: Value?) throws -> Value {
        guard let value else { throw CheckFailure(message: "missing value") }
        return value
    }

    private static let week = DiskGrowthHistory([
        entry(0, [place("~/Downloads", 1_000), place("~/.Trash", 3_000)]),
        entry(6, [place("~/Downloads", 9_000), place("~/.Trash", 3_000)]),
        entry(7, [place("~/Downloads", 11_000), place("~/.Trash", 1_000)], other: 150),
    ], calendar: utc)

    private static func theSheetListsWhatChanged() throws {
        let sheet = sheet(week), grew = try rows(sheet)
        try check(grew.map(\.name) == ["Downloads", "Smaller changes"] && sheet.shrank.map(\.name) == ["Trash"], "what grew with the rest, then what shrank")
        let downloads = try unwrap(grew.first?.change), trash = try unwrap(sheet.shrank.first?.change)
        try check(downloads.text == "+\(BoardSystem.size(megabytes(10_000)))" && downloads.share == 1 && downloads.now == BoardSystem.size(megabytes(11_000))
                  && downloads.tool == .largeFiles, "its change, its size now and its tool: \(downloads)")
        try check(trash.text == "\u{2212}\(BoardSystem.size(megabytes(2_000)))" && trash.share == 0.2 && !trash.grew && trash.tool == nil,
                  "on one scale with what grew, and nothing to review: \(trash)")
        try check(grew.last?.change?.now == nil && grew.last?.reveal == nil, "the rest is no one place")
        try check(sheet.spans.map(\.title) == ["24 hours", "7 days"] && sheet.over == nil && sheet.leadsWithMarks, "a day or the week")
        let daily = Self.sheet(week, span: .day)
        let day = try rows(daily)
        try check(day.first?.change?.text == "+\(BoardSystem.size(megabytes(2_000)))" && daily.change == sheet.change, "the day's change; the summary keeps the week's")
        try check(sheet.change == "\(BoardSystem.size(megabytes(8_150))) more used than 7 days ago" && sheet.changeLeads, "the summary: \(sheet.change ?? "nil")")
        try check(Self.sheet(week, now: 9).change == nil, "a measurement two days old is not counted from now")
        let used = Self.sheet(week, list: .used)
        try check(used.list == .used && used.shrank.isEmpty && used.body == Self.sheet(nil).body && !used.leadsWithMarks, "Space Used is the list as it was")
        try check(Self.sheet(week, level: .group(.developer)).list == nil && Self.sheet(nil).list == nil, "one level, and only with a history")
        let down = try rows(Self.sheet(week, query: "down"))
        try check(down.map(\.name) == ["Downloads"] && Self.sheet(week, query: "zzz").body == .noMatch("zzz"), "the filter works on it")
        let shrankOnly = Self.sheet(week, query: "trash")
        let none = try rows(shrankOnly)
        try check(none.isEmpty && shrankOnly.shrank.count == 1, "a match among what shrank is a match")
    }

    private static func theSheetSaysWhyThereIsNothingToList() throws {
        let one = DiskGrowthHistory([entry(7)], calendar: utc)
        try check(sheet(one).body == .empty(BoardDiskSheet.firstMeasurement) && sheet(one).list == .changed, "one measurement needs another")
        try check(sheet(one, access: false).body == .empty("\(BoardDiskSheet.firstMeasurement) \(BoardDiskSheet.allowDaily)"), "and says what takes it by itself")
        try check(sheet(week, measured: 6.5).body == .empty(BoardDiskSheet.firstMeasurement) && sheet(week, measured: 6.5).change == nil,
                  "a history that does not end at the sheet's measurement is not its")
        let quiet = sheet(DiskGrowthHistory([entry(4), entry(7, other: 120)], calendar: utc))
        guard case .empty(let words) = quiet.body else { throw CheckFailure(message: "words expected") }
        let crowd = Self.sheet(DiskGrowthHistory([entry(4), entry(7, [place("~/Downloads", 300)], other: 3_600)], calendar: utc)), rows = try rows(crowd)
        try check(rows.map(\.name) == ["Downloads", "Smaller changes"] && rows.last?.change?.share == 1 && (rows.first?.change?.share ?? 1) < 0.1,
                  "the small changes together can be the largest, on the one scale")
        let many = try Self.rows(Self.sheet(DiskGrowthHistory([entry(4), entry(7, other: 3_600)], calendar: utc)))
        try check(many.map(\.name) == ["Smaller changes"], "gigabytes in small changes are never nothing")
        try check(words.hasSuffix("over 3 days.") && quiet.over == "Over 3 days" && quiet.spans.isEmpty, "nothing large changed: \(words)")
    }

    private static func aRowActsOnThePlaceThatChanged() throws {
        let app = "/Applications/Notes Example.app"
        let apps = LookDiskApps { $0 == "com.example.notes" ? app : nil }
        let history = DiskGrowthHistory([
            entry(0, [place("~/Library/Caches", 900, inside: [("com.example.gone", 900)])]),
            entry(7, [place("~/Library/Caches", 1_000, inside: [("com.example.notes", 1_000)]), place("~/Library/Application Support", 500, inside: [("com.example.notes", 500)]),
                      place("com.example.notes", 300, .container)]),
        ], calendar: utc)
        var inputs = BoardDiskSheet.Inputs(diskName: "Macintosh HD", report: DiskBreakdownTests.report(), measuredAt: base.addingTimeInterval(7 * day),
                                           now: base.addingTimeInterval(7.1 * day))
        inputs.history = history
        inputs.list = .changed
        let sheet = BoardDiskSheet(inputs: inputs, level: .disk, apps: apps)
        let cache = try unwrap(try rows(sheet).first { $0.detail == "App cache" }), data = try unwrap(try rows(sheet).first { $0.detail == "App data" })
        try check(cache.picture == .app(app) && cache.reveal?.hasSuffix("Library/Caches/com.example.notes") == true && cache.isFolder,
                  "the app's icon, and Finder on the cache itself: \(cache)")
        try check(data.picture == .app(app) && data.reveal == nil, "an app's data in two places keeps its icon and has no one place")
        inputs.history = DiskGrowthHistory([entry(0), entry(7, [place("~/film.mov", 900, .file)])], calendar: utc)
        for (access, picture) in [(true, BoardDiskSheet.Row.Picture.file("/Users/me/film.mov")), (false, .mark(.file))] {
            inputs.accessObserved = access
            let film = try unwrap(try rows(BoardDiskSheet(inputs: inputs, level: .disk, apps: apps)).first)
            try check(film.picture == picture && !film.isFolder, "a file's own picture, only where macOS lets the app read it: \(film)")
        }
        let packages = [place("~/Library/pnpm", 1_300), place("~/.cargo", 6_000, inside: [("registry", 6_000)])]
        let merged = try growth(entry(0, [place("~/Library/pnpm", 1_000), place("~/.cargo", 1_000, inside: [("registry", 1_000)])]), entry(1, packages))
        try check(merged.grew.first?.tool == .smartClean(category: "cargo"), "a row of several places opens the tool of the one that changed most: \(merged.grew)")
        let mixed = try growth(entry(0, [place("~/Library/pnpm", 4_000), place("~/.npm", 1_000), place("~/.bun", 1_000)]),
                               entry(1, [place("~/Library/pnpm", 1_000), place("~/.npm", 3_500), place("~/.bun", 3_000)]))
        try check(mixed.grew.first?.tool == .smartClean(category: "npm"), "never the one that went the other way: \(mixed.grew)")
        inputs.history = history
        let gone = try unwrap(sheet.shrank.first)
        try check(gone.name == "com.example.gone" && gone.reveal == nil, "what is gone is not offered in Finder")
        inputs.cleanedAt = base.addingTimeInterval(7.05 * day)
        try check(sheet.change != nil && BoardDiskSheet(inputs: inputs, level: .disk, apps: apps).change == nil, "a clean since then ends the summary's line")
    }

    private static func aCacheNamesTheGroupThatTakesIt() throws {
        let expected: [String: String?] = [
            "Example Browser": "user-caches", "Google/Chrome": "browser-caches", "Firefox": "browser-caches", "com.apple.Safari": "browser-caches",
            "JetBrains/IntelliJIdea2026.3": "jetbrains", "Cypress": "cypress", "ms-playwright": "playwright", "com.apple.Music": nil, "com.spotify.client": nil,
            "Google/AndroidStudio2026.1": nil, "deno": nil,
        ]
        for (folder, category) in expected {
            let parent = folder.split(separator: "/").first.map(String.init) ?? folder
            let inside = [(folder, 900.0)] + (parent == folder ? [] : [(parent, 900.0)])
            let growth = try growth(entry(0), entry(1, [place("~/Library/Caches", 900, inside: inside)]))
            try check(growth.grew.count == 1 && growth.grew[0].tool == category.map { .smartClean(category: $0) }, "\(folder): \(growth.grew)")
        }
    }

    @MainActor private static func reviewOpensTheToolAtItsGroup() throws {
        let suite = "tinysift-disk-review-\(UUID().uuidString)"
        let defaults = try unwrap(UserDefaults(suiteName: suite)), markers = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: markers)
        }
        let state = AppState(storageEngine: FakeDiskEngine(), markerDirectory: markers, cleanDefaults: defaults)
        let opens: [(DiskGrowth.Tool, BoardSheet)] = [
            (.smartClean(category: "xcode-derived"), .review(.group("xc"))), (.smartClean(category: "npm"), .review(.group("pkg"))),
            (.smartClean(category: "no such"), .review(.top)), (.largeFiles, .largeFiles), (.projects, .projects), (.applications("/Applications/Cursor.app"), .applications),
        ]
        for (tool, sheet) in opens {
            state.openDiskSheet()
            state.boardReviewChange(tool)
            try check(state.boardSheet == sheet && state.boardTrail == [.disk], "\(tool) opens \(sheet): \(String(describing: state.boardSheet))")
            state.boardBack()
        }
        for category in ["xcode-derived", "xcode-archives", "xcode-devicesupport", "simulator-devices", "user-logs", "cargo", "npm", "pnpm", "yarn", "uv", "bun-cache",
                         "pip-cache", "go-cache", "gradle-maven", "user-caches", "browser-caches", "jetbrains", "cypress", "playwright"] {
            try check(CleanCatalog.card(containing: category) != nil, "\(category) is in a group Smart Clean has")
        }
    }

    // MARK: Comparison

    private static func rowsAddUpToTheChange() throws {
        let old = entry(0, [place("~/Downloads", 1_000), place("~/.Trash", 3_000), place("~/.zsh", 100)], notMeasured: 500, other: 50)
        let new = entry(7, [place("~/Downloads", 4_100), place("~/.Trash", 200), place("~/.zsh", 250), place("~/Movies", 700)], notMeasured: 900, other: 90)
        let growth = try growth(old, new)
        try check(growth.grew.map(\.name) == ["Downloads", "Movies", "Not measured"], "largest first, a new folder and the gap among them")
        try check(changes(growth.shrank) == ["Trash": -2_800], "what shrank is apart")
        try check(growth.smaller == 190_000_000, "a small folder's change and the unlisted ones are the smaller changes")
        try check(growth.grew.first?.now == megabytes(4_100), "with its size now")
        let gone = try Self.growth(entry(0, [place("~/Old", 900)]), entry(1))
        try check(changes(gone.shrank) == ["Other in ~/Old": -900], "a folder that is gone shrank by all of it")
    }

    private static func aFolderIsTakenOutOfTheItemThatHoldsIt() throws {
        let old = entry(0, [place("~/Library/Developer", 10_000, inside: [("Xcode", 9_000), ("Xcode/DerivedData", 7_000)]),
                            place("~/Library/Mail", 100, inside: [("V10", 100)])])
        let new = entry(1, [place("~/Library/Developer", 21_000, inside: [("Xcode", 19_000), ("Xcode/DerivedData", 16_000), ("CoreSimulator", 900)]),
                            place("~/Library/Mail", 2_100, inside: [("V10", 2_100)])])
        let growth = try growth(old, new)
        try check(changes(growth.grew) == ["Xcode build files": 9_000, "Xcode": 1_000, "Simulators": 900, "~/Library/Mail": 2_000],
                  "each folder's own change, the rest with what holds it, and Mail as one place")
        try check(growth.smaller == 100_000_000, "the 100 MB elsewhere in Developer is small")
        try check(growth.grew.first { $0.name == "Xcode" }?.now == megabytes(3_000), "a parent's size leaves out the folders that have rows")
    }

    private static func oppositeChangesInOneItemBothShow() throws {
        let old = entry(0, [place("~/Library/Caches", 5_000, inside: [("Homebrew", 4_000), ("Yarn", 500)])])
        let new = entry(1, [place("~/Library/Caches", 5_000, inside: [("Homebrew", 500), ("Yarn", 4_000)])])
        let growth = try growth(old, new)
        try check(growth.total == 0 && changes(growth.grew) == ["Downloaded packages": 3_500] && changes(growth.shrank) == ["Homebrew": -3_500],
                  "an item that did not change can still hold two that did")
    }

    private static func foldersCrossingTheListedSizeInventNothing() throws {
        let names = (0..<60).map { "app\($0)" }
        let growth = try growth(entry(0, [place("~/Library/Caches", 1_000)]), entry(1, [place("~/Library/Caches", 1_060, inside: names.map { ($0, 10.5) })]))
        try check(growth.grew.isEmpty && growth.shrank.isEmpty && growth.smaller == 60_000_000, "sixty folders that each grew a little are no large change")
        let gone = try Self.growth(entry(0, [place("~/Library/Caches", 3_000, inside: names.map { ($0, 45) })]), entry(1, [place("~/Library/Caches", 300)]))
        try check(gone.shrank.isEmpty && gone.smaller == -2_700_000_000, "sixty deleted ones leave nothing behind in the folder's own row")
    }

    private static func placesOfOneThingAreOneRow() throws {
        let growth = try growth(entry(0, [place("~/.npm", 100), place("~/.cargo", 1_000, inside: [("registry", 800)]), place("System volume", 10_000, .volume)]),
                                entry(1, [place("~/.npm", 250), place("~/.cargo", 1_150, inside: [("registry", 950)]), place("System volume", 10_300, .volume),
                                          place("Preboot", 100, .volume), place("Work", 500, .volume)]))
        try check(changes(growth.grew) == ["Downloaded packages": 300, "macOS": 400, "Work": 500],
                  "two small package folders are one row, as macOS's volumes are, and a volume of the person's own keeps its name")
        try check(growth.grew.first { $0.name == "Downloaded packages" }?.path == nil, "with no one place to show in Finder")
    }

    private static func anAppsPlacesAreItsData() throws {
        let apps = LookDiskApps { $0 == "com.example.notes" ? "/Applications/Notes Example.app" : nil }
        let growth = try growth(entry(0), entry(1, [place("com.example.notes.widget", 300, .container),
                                                    place("~/Library/Application Support", 900, inside: [("com.example.notes", 400), ("Other Tool", 500)]),
                                                    place("Notes Example", 250, .app), place("com.gone.tool", 260, .container)]), apps: apps)
        try check(changes(growth.grew.filter { $0.detail == "App data" }) == ["Notes Example": 700, "Other Tool": 500, "com.gone.tool": 260],
                  "an app's container and support folder are one row with its name")
        try check(growth.grew.first { $0.detail == "The app itself" }?.change == 250_000_000, "apart from the app")
    }

    private static func whatGrewNamesTheToolThatCleansIt() throws {
        let app = "/Applications/Cursor.app"
        let bundle = DiskGrowthEntry.Place(name: "Cursor", path: app, kind: .app, bytes: megabytes(400), inside: [])
        let growth = try growth(entry(0), entry(1, [
            place("~/Library/Developer", 900, inside: [("Xcode", 900), ("Xcode/DerivedData", 900)]), place("~/Downloads", 800),
            place("~/Developer", 700, inside: [("tinysift", 700)]), place("~/Documents", 600, inside: [("Taxes", 600)]), bundle, place("~/.Trash", 300), place("/private/var", 250, inside: [("folders", 250)]),
        ]))
        let tools = Dictionary(uniqueKeysWithValues: growth.grew.map { ($0.name, $0.tool) })
        try check(tools == ["Xcode build files": .smartClean(category: "xcode-derived"), "Downloads": .largeFiles, "tinysift": .projects, "Taxes": .largeFiles,
                            "Cursor": .applications(app), "Trash": nil, "Temporary files": nil], "each row's tool, and none where there is nothing to clean")
        for row in growth.grew {
            if case .smartClean(let category)? = row.tool { try check(CleanCatalog.card(containing: category) != nil, "\(category) is on a card") }
        }
    }

    // MARK: Measuring

    private static func aFinishedMeasurementIsKept() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-disk-growth-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DiskGrowthStore(file: folder.appendingPathComponent(DiskGrowthStore.fileName))
        let engine = FakeDiskEngine()
        await engine.use(DiskBreakdownTests.report())
        let clock = TestClock(base)
        let state = DiskBreakdownState(engine: engine, now: { clock.date })
        state.keepHistory(in: store)
        let measuring = state.measure()
        clock.date = base.addingTimeInterval(30)
        await measuring?.value
        try check(state.history.entries.count == 1 && state.history.entries[0].seconds == 30, "the measurement and how long it took are kept")
        try check(state.history.entries[0].used == state.result?.report.usedBytes, "with the disk's own figure")
        try check(store.load(now: clock.date) == state.history, "and saved")
        await engine.fail(.Busy)
        await state.measure()?.value
        try check(state.history.entries.count == 1, "a failure adds nothing")
    }

    private static func aMeasurementIsDueOnceADay() throws {
        func verdict(finished: Double? = nil, tried: Double? = nil, hasAccess: Bool = true, onMains: Bool = true, quiet: Bool = true) -> DiskMeasureRule.Verdict {
            DiskMeasureRule.verdict(lastFinished: finished.map { base.addingTimeInterval(-$0 * 3_600) }, lastAttempt: tried.map { base.addingTimeInterval(-$0 * 3_600) },
                                    now: base, hasAccess: hasAccess, onMains: onMains, quiet: quiet)
        }
        try check(verdict() == .start && verdict(finished: 21) == .start, "never measured, or not since yesterday")
        try check(verdict(finished: 19) == .notDue && verdict(finished: 40, tried: 2) == .notDue, "not again the same day, nor soon after a failed try")
        try check(verdict(finished: -5) == .start, "a date after now is not trusted")
        try check(verdict(hasAccess: false) == .noAccess, "without Full Disk Access macOS would ask for folders")
        try check(verdict(onMains: false) == .onBattery && verdict(quiet: false) == .busy, "on mains with nothing running")
    }

    private static func theScheduleMeasuresOnceAndStepsAside() async throws {
        let engine = FakeDiskEngine()
        await engine.use(DiskBreakdownTests.report())
        let suite = "tinysift-disk-growth-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: markers)
        }
        let app = AppState(storageEngine: engine, markerDirectory: markers, cleanDefaults: defaults)
        app.visible = true
        var isFront = false
        app.isFront = { isFront }
        let power = ScheduledScanTests.FakePower()
        var hasAccess = false
        app.breakdown.accessObserved = { hasAccess }
        app.breakdown.showsDisk = false
        let clock = TestClock(Date())
        let schedule = DiskMeasureSchedule(state: app, power: power, defaults: defaults, now: { clock.date })
        try check(schedule.check() == nil && schedule.verdict() == .noAccess, "nothing starts without Full Disk Access")
        hasAccess = true

        await engine.hold()
        let stopped = schedule.check()
        try check(stopped != nil && app.breakdown.isMeasuring && !app.breakdown.showsDisk, "due: it measures, and moves nothing on screen")
        try await DiskBreakdownTests.waitUntil { await engine.holding }
        let started = clock.date
        clock.date += DiskMeasureSchedule.retryAfter - 60
        let relaunched = DiskMeasureSchedule(state: AppState(storageEngine: engine, markerDirectory: markers, cleanDefaults: defaults), power: power,
                                             defaults: defaults, now: { clock.date })
        try check(relaunched.verdict() == .notDue, "the app quit in the middle does not start again at every launch")
        clock.date += 120
        try check(relaunched.verdict() != .notDue, "but tries again in an hour, not a day")
        clock.date = started
        isFront = true
        try await DiskBreakdownTests.waitUntil { !app.breakdown.isMeasuring }
        await engine.release()
        await stopped?.value
        try check(app.breakdown.result == nil && !schedule.isRunning, "the person coming to the app stops it: a clean there would have waited")
        clock.date += DiskMeasureSchedule.retryAfter - 60
        try check(schedule.verdict() == .notDue, "the next try is not at the next check")
        clock.date += 120
        try check(schedule.check() == nil && schedule.verdict() == .busy, "nor while the person is there")
        isFront = false
        app.popoverOpen = true
        try check(schedule.verdict() == .busy, "or has the popover open")
        app.popoverOpen = false

        await engine.hold()
        let unplugged = schedule.check()
        try check(unplugged != nil, "then it tries again, the window still open behind another app")
        try await DiskBreakdownTests.waitUntil { await engine.holding }
        power.isOnMains = false
        try await DiskBreakdownTests.waitUntil { !app.breakdown.isMeasuring }
        await engine.release()
        await unplugged?.value
        power.isOnMains = true
        clock.date += DiskMeasureSchedule.retryAfter + 60
        try check(app.breakdown.result == nil, "unplugging stops it")

        await engine.fail(.Io(detail: "Input/output error"))
        await schedule.check()?.value
        try check(app.breakdown.phase == .idle && app.breakdown.toast == nil, "one nobody asked for fails without a word")
        try check(schedule.verdict() == .notDue, "and waits for the next day")
        await engine.fail(nil)
        clock.date += DiskMeasureRule.interval + 60

        await schedule.check()?.value
        try check(app.breakdown.result != nil, "which measures")
        try check(schedule.check() == nil && schedule.verdict() == .notDue, "and a finished one waits for the next day")
        clock.date += 21 * 3_600
        try check(schedule.verdict() == .start, "which then comes")

        await engine.hold()
        let late = schedule.check()
        try await DiskBreakdownTests.waitUntil { await engine.holding }
        isFront = true
        try await DiskBreakdownTests.waitUntil { !app.breakdown.isMeasuring }
        let own = app.breakdown.measure()
        try await Task.sleep(for: .milliseconds(600))
        try check(own != nil && app.breakdown.isMeasuring, "a measurement the person asks for before the stopped one has unwound goes on")
        await engine.release()
        await late?.value
        await own?.value
    }

    @MainActor private final class TestClock {
        var date: Date
        init(_ date: Date) { self.date = date }
    }
}
