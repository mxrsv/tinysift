import Foundation
import TinyEngine

/// iPhone and iPad backups on the Large Files sheet: asked for only with the switch, a group of their own with no Select all, in no figure of
/// space to win, never ticked by themselves, and a confirmation that names the device and the date and asks to look at iCloud first.
@MainActor enum LargeFilesBackupsTests {
    private static let gigabyte: UInt64 = 1_000_000_000
    private static let day: Int64 = 86_400
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static var seconds: Int64 { Int64(now.timeIntervalSince1970) }

    static func run() async throws {
        defer { DeviceBackupsSwitch.override = nil }
        try await theScanAsksOnlyWithTheSwitch()
        try await aBackupIsNeverInTheFigureAndNeverPickedForYou()
        try theCaptionSaysTheDateAndWhatTheBackupIs()
        try oneBackupsConfirmationNamesTheDeviceAndTheDate()
        try aMixedConfirmationKeepsBoth()
        try await theResultCountsBackups()
        print("PASS: 6 device backup checks (asked only with the switch, in no figure and no Select all, the caption's date, the confirmation alone and with files, the result's count)")
    }

    private static func backup(_ id: String, _ name: String, _ device: String?, gigabytes: UInt64, daysAgo: Int64, encrypted: Bool? = false) -> FfiLargeFile {
        FfiLargeFile(id: id, path: "/Users/alice/Library/Application Support/MobileSync/Backup/\(id)", name: name, group: "device_backups",
                     reason: "May be the only copy", freesBytes: gigabytes * gigabyte, freesIsExact: true, matchedAppPath: nil,
                     lastChanged: seconds - daysAgo * day, backupDevice: device, lastBackup: seconds - daysAgo * day, backupEncrypted: encrypted)
    }

    private static let phone = backup("b1", "Old iPhone", "iphone", gigabytes: 61, daysAgo: 300, encrypted: true)
    private static let pad = backup("b2", "Test iPad", "ipad", gigabytes: 22, daysAgo: 60)
    private static let recent = backup("b3", "New iPhone", "iphone", gigabytes: 12, daysAgo: 3)
    private static let video = FfiLargeFile(id: "o1", path: "/Users/alice/Movies/trip.mov", name: "trip", group: "only_copy", reason: "Video",
                                            freesBytes: 2 * gigabyte, freesIsExact: true, matchedAppPath: nil, lens: "video")

    private static func scanned(_ files: [FfiLargeFile]) async -> (LargeFilesState, FakeLargeFilesEngine) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-backups-\(UUID().uuidString)")
        let engine = FakeLargeFilesEngine()
        await engine.use(files)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: folder))
        let state = LargeFilesState(engine: engine, actions: actions, now: { now })
        state.runRecorder.store = CleanRunReportStore(directory: folder.appendingPathComponent("runs"))
        state.runRecorder.readFreeSpace = { 100 }
        state.runRecorder.settleDelay = .milliseconds(1)
        await state.scan()?.value
        return (state, engine)
    }

    private static func theScanAsksOnlyWithTheSwitch() async throws {
        DeviceBackupsSwitch.override = nil
        try check(!DeviceBackupsSwitch.isOn, "off in a release")
        let (state, engine) = await scanned([])
        DeviceBackupsSwitch.override = true
        await state.scan()?.value
        let asked = await engine.scanBackups
        try check(asked == [false, true], "core is asked for backups only with the switch on")
    }

    private static func aBackupIsNeverInTheFigureAndNeverPickedForYou() async throws {
        let (state, _) = await scanned([phone, recent, video])
        try check(state.picked.isEmpty, "nothing is picked by a scan")
        try check(state.sections.map(\.group) == [.deviceBackups, .onlyCopy], "the backups come first: \(state.sections.map(\.group))")
        try check(state.foundTotal.bytes == 2 * gigabyte && state.summary.files == 1, "the board's and the sheet's figures leave backups out")
        let other = BoardLargeFilesSheet.chips(state).first { $0.id == LargeFilesLens.other.rawValue }
        try check(other?.count == 2 && other?.note == "· 2 \(LargeFilesLens.notInTotal)", "the chip says what the card leaves out: \(other?.note ?? "nil")")
        try check(LargeFilesBackupCopy.search(phone)?.symbol == "iphone" && LargeFilesBackupCopy.search(video) == nil, "search knows a backup")
        state.togglePickAll(.deviceBackups)
        try check(state.picked.isEmpty && !LargeFilesGroup.deviceBackups.canPickAll, "no Select all")
        state.toggle("b1")
        var sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: now)
        try check(sheet.footerWords == "1 selected" && sheet.share == 0, "a backup is not one of the card's files: \(sheet.footerWords)")
        try check(sheet.moveTitle == "Move \(LargeFilesFigure(files: [phone]).text) to Trash…", "the button still says its size: \(sheet.moveTitle)")
        try check(sheet.legend == "1 backup selected", "the card never says more GB selected than it holds: \(sheet.legend)")
        state.toggle("o1")
        sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: now)
        try check(sheet.legend == "\(LargeFilesFigure(files: [video]).text) selected · 1 backup" && sheet.share == 1, "a backup is counted apart: \(sheet.legend)")
        state.toggle("o1")
        state.toggle("b1")
        state.toggle("o1")
        sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: now)
        try check(sheet.footerWords == "1 of 1 selected", "files alone count as before: \(sheet.footerWords)")
    }

    private static func theCaptionSaysTheDateAndWhatTheBackupIs() throws {
        guard let date = LargeFilesBackupCopy.date(phone) else { throw CheckFailure(message: "a date") }
        try check(LargeFilesBackupCopy.caption(phone, now: now) == "Last backup \(date) · encrypted", LargeFilesBackupCopy.caption(phone, now: now))
        let ago = LargeFilesDetails.age(of: now.addingTimeInterval(-3 * 86_400), now: now)
        try check(LargeFilesBackupCopy.caption(recent, now: now, newest: true) == "Last backup \(ago) · newest", LargeFilesBackupCopy.caption(recent, now: now, newest: true))
        try check(!recent.displayReason.contains(ago), "a list kept for later says the date: \(recent.displayReason)")
        try check(LargeFilesBackupCopy.newest(in: [phone, recent, video]) == "b3" && LargeFilesBackupCopy.newest(in: [phone, video]) == nil,
                  "one backup alone is not called the newest")
        try check([phone, pad, backup("b4", "Thing", nil, gigabytes: 1, daysAgo: 1)].map(LargeFilesBackupCopy.symbol) == ["iphone", "ipad", "externaldrive"], "the glyphs")
        let details = LargeFilesDetails(file: phone, modified: nil, now: now)
        try check(details.whatItIs.contains("Old iPhone") && details.ifRemoved.contains("Check iCloud"), "the details: \(details.ifRemoved)")
    }

    private static func oneBackupsConfirmationNamesTheDeviceAndTheDate() throws {
        let copy = LargeFilesCopy.confirmation([phone])
        try check(copy.title == "Move this iPhone backup to the Trash?", copy.title)
        try check(copy.message == "It may be the only copy of this iPhone’s photos and messages. Check iCloud or the iPhone itself first.", copy.message)
        try check(copy.rows == [.init(id: "b1", title: "Old iPhone", caption: LargeFilesBackupCopy.moment(phone).map { "\($0) · encrypted" }, trailing: LargeFilesFigure(files: [phone]).text, symbol: "iphone")],
                  "\(copy.rows)")
        try check(copy.note == LargeFilesBackupCopy.spaceNote && copy.confirmLabel == "Move to Trash" && !copy.isDestructive, "the note and the button")
        let two = LargeFilesCopy.confirmation([pad, phone], hidden: ["b2"])
        try check(two.title == "Move 2 iPhone and iPad backups to the Trash?" && two.rows.map(\.id) == ["b1", "b2"], "every backup has its row: \(two.title)")
        let twin = FfiLargeFile(id: "b9", path: phone.path + "-2", name: phone.name, group: phone.group, reason: "", freesBytes: phone.freesBytes, freesIsExact: true,
                                matchedAppPath: nil, lastChanged: nil, backupDevice: "iphone", lastBackup: (phone.lastBackup ?? 0) + 3_600, backupEncrypted: true)
        let twins = LargeFilesCopy.confirmation([phone, twin], newestBackup: "b9").rows.compactMap(\.caption)
        try check(Set(twins).count == 2 && twins.contains { $0.hasSuffix(" · newest") }, "two backups of one name on one day differ: \(twins)")
        try check(two.rows[1].caption?.hasSuffix(LargeFilesCopy.hiddenMark) == true, "a backup a filter hides says so")
    }

    private static func aMixedConfirmationKeepsBoth() throws {
        let copy = LargeFilesCopy.confirmation([video, pad])
        try check(copy.title == "Move 2 items to the Trash?" && copy.rows.map(\.id) == ["b2"], "\(copy.title) \(copy.rows)")
        try check(copy.message.hasPrefix("One of them is an iPad backup. It may be the only copy of this iPad’s") && copy.message.contains("trip · "), copy.message)
        try check(!copy.message.contains("frees") && copy.message.hasSuffix("1 file may be your only copy too."), "no figure for the files alone: \(copy.message)")
        let hidden = LargeFilesCopy.confirmation([video, pad], hidden: ["o1"])
        try check(hidden.message.contains("1 of these is hidden by the current filter."), "hidden picks are counted over the whole move: \(hidden.message)")
        try check(LargeFilesCopy.confirmation([video]).rows.isEmpty, "files alone keep their dialog")
    }

    private static func theResultCountsBackups() async throws {
        let (state, _) = await scanned([phone, video])
        state.toggle("b1")
        var previewId: String?
        await state.requestMove { _, id in previewId = id }?.value
        guard let previewId else { throw CheckFailure(message: "a preview") }
        await state.finishConfirmation(true, previewId: previewId)?.value
        try check(state.notice?.hasPrefix("1 backup in the Trash · frees ") == true, state.notice ?? "no notice")
        try check(state.canUndo && !state.found.contains { $0.id == "b1" }, "it can be put back")
        await state.undo()?.value
        try check(state.notice == "1 backup put back.", state.notice ?? "no notice")
        try check(LargeFilesCopy.moving(1, of: [phone]).contains("1 backup") && LargeFilesCopy.stopped(.cancelled, notAttempted: 2, of: [phone, video]).contains("2 items were"),
                  "the running and the stopped line")
    }
}
