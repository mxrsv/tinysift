import Foundation

/// The startup-disk samples kept across Quit (DA3, OV5): file round trip, pruning, a corrupt
/// file, the sign of the change, days to full and the real span.
@MainActor enum DiskRecordTests {
    private static let base = Date(timeIntervalSince1970: 2_000_000)
    private static let gigabyte: UInt64 = 1_000_000_000
    private static let hour: TimeInterval = 3_600

    static func run() throws {
        try samplesLandAboutEveryTenMinutes()
        try theFileRoundTripsAndIsReplacedAtomically()
        try aCorruptOrMissingFileStartsEmpty()
        try aFileIsNotTrustedForOrderOrPlausibility()
        try oldSamplesAreForgottenAfterTheRetention()
        try theChangeHasTheSignOfFreeSpace()
        try daysToFullNeedsFallingSpaceAndUnderThirtyDays()
        try theChangeStatesItsRealSpan()
        try theChangeEndsAtTheNewestReading()
        try aClockSetBackRestartsTheRecordInsteadOfSilencingIt()
        print("PASS: 10 disk record checks (ten-minute cadence, file round trip, corrupt file starts empty, untrusted file, 7-day pruning, sign of the change, days to full, span under 24 h, the change ends at the newest reading, clock set back)")
    }

    private static func at(_ seconds: TimeInterval) -> Date { base.addingTimeInterval(seconds) }

    private static func sample(_ seconds: TimeInterval, free: UInt64, total: UInt64 = 500 * gigabyte) -> DiskSample {
        DiskSample(at: at(seconds), free: free, total: total)
    }

    /// One sample every ten minutes whose free space is `free(hours)`, for `hours` hours.
    private static func record(hours: Double, free: (Double) -> UInt64) -> DiskRecord {
        var record = DiskRecord()
        for step in 0...Int(hours * hour / DiskRecord.sampleInterval) {
            let seconds = TimeInterval(step) * DiskRecord.sampleInterval
            record.append(sample(seconds, free: free(seconds / hour)))
        }
        return record
    }

    private static func aClockSetBackRestartsTheRecordInsteadOfSilencingIt() throws {
        var record = DiskRecord()
        record.append(sample(0, free: 10 * gigabyte))
        record.append(sample(600, free: 9 * gigabyte))
        record.append(sample(86_400, free: 8 * gigabyte))
        try check(record.append(sample(1_200, free: 7 * gigabyte)), "a sample from a corrected clock is kept")
        try check(record.samples.map(\.free) == [10 * gigabyte, 9 * gigabyte, 7 * gigabyte], "what was dated after it is dropped")
        try check(record.append(sample(1_800, free: 6 * gigabyte)), "recording goes on after the correction")
        var jitter = DiskRecord()
        jitter.append(sample(600, free: 5 * gigabyte))
        try check(!jitter.append(sample(598, free: 4 * gigabyte)) && jitter.samples.count == 1, "a second of jitter drops the new sample, not the old one")
        let file = temporaryFile()
        let store = DiskRecordStore(file: file)
        var saved = DiskRecord()
        saved.append(sample(0, free: gigabyte))
        saved.append(sample(72_000, free: 2 * gigabyte))
        store.save(saved)
        try check(store.load(now: at(1_800)).samples.map(\.free) == [gigabyte], "a sample dated after now is not loaded from the file")
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent().deletingLastPathComponent())
    }

    private static func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-disk-record-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("nested", isDirectory: true).appendingPathComponent(DiskRecordStore.fileName)
    }

    private static func removeFolder(of file: URL) {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent().deletingLastPathComponent())
    }

    private static func samplesLandAboutEveryTenMinutes() throws {
        var record = DiskRecord()
        try check(record.append(sample(0, free: 100 * gigabyte)), "the first sample is kept")
        try check(!record.append(sample(60, free: 100 * gigabyte)) && !record.append(sample(599, free: 100 * gigabyte)),
                  "the one-minute disk reads in between are not kept")
        try check(record.append(sample(600, free: 99 * gigabyte)), "ten minutes later the next is kept")
        try check(!record.append(sample(1_800, free: 600 * gigabyte, total: 500 * gigabyte)), "more free than total is not a reading")
        try check(!record.append(sample(1_800, free: 1, total: 0)), "no total is not a reading")
        try check(record.samples.count == 2, "two samples on record")
        try check(record.append(sample(1_200, free: 0)), "a full disk is a real reading")
    }

    private static func theFileRoundTripsAndIsReplacedAtomically() throws {
        let file = temporaryFile()
        defer { removeFolder(of: file) }
        let store = DiskRecordStore(file: file)
        try check(!FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path), "nothing exists before the first save")
        let record = DiskRecordTests.record(hours: 3) { 100 * gigabyte - UInt64($0 * 1e9) }
        try check(store.save(record), "the first save creates the folder and the file")
        try check(store.load() == record, "what was saved is what loads")
        var longer = record
        longer.append(sample(3 * hour + 600, free: 90 * gigabyte))
        try check(store.save(longer) && store.load() == longer, "a second save replaces the first")
        let siblings = try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)
        try check(siblings == [DiskRecordStore.fileName], "no temporary file is left beside it")
    }

    private static func aCorruptOrMissingFileStartsEmpty() throws {
        let file = temporaryFile()
        defer { removeFolder(of: file) }
        let store = DiskRecordStore(file: file)
        try check(store.load().samples.isEmpty, "a missing file starts empty")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        for garbage in ["", "not json", "{\"samples\": 3}", "{\"samples\": [{\"at\": \"x\"}]}", "[1, 2]"] {
            try Data(garbage.utf8).write(to: file)
            try check(store.load().samples.isEmpty, "a corrupt file (\(garbage.prefix(12))) starts empty")
        }
        var record = DiskRecord()
        record.append(sample(0, free: 10 * gigabyte))
        try check(store.save(record) && store.load() == record, "the next save replaces the corrupt file")
    }

    private static func aFileIsNotTrustedForOrderOrPlausibility() throws {
        let loaded = DiskRecord(normalizing: [sample(1_200, free: 3), sample(0, free: 1), sample(600, free: 2),
                                              sample(900, free: 9), sample(1_800, free: 5, total: 4)])
        try check(loaded.samples.map(\.free) == [1, 2, 3], "sorted by time, repeats inside ten minutes and impossible readings dropped")
    }

    private static func oldSamplesAreForgottenAfterTheRetention() throws {
        let days: TimeInterval = 8
        let record = DiskRecordTests.record(hours: days * 24) { _ in 100 * gigabyte }
        let newest = record.samples.last!.at, oldest = record.samples.first!.at
        try check(newest.timeIntervalSince(oldest) <= DiskRecord.retention && newest.timeIntervalSince(oldest) >= DiskRecord.retention - 600,
                  "only seven days are kept")
        try check(DiskRecord.retention == 7 * 24 * hour, "the retention is the recommended seven days (open question 12)")
        try check(record.samples.count <= 7 * 144 + 1, "about 144 a day: a week stays small")
    }

    private static func theChangeHasTheSignOfFreeSpace() throws {
        let falling = DiskRecordTests.record(hours: 5) { 100 * gigabyte - UInt64($0 * 1e9) }
        let fell = falling.change
        try check(fell != nil && fell!.delta < 0 && abs(fell!.delta + 5 * Int64(gigabyte)) < 10_000_000, "free space that fell is a negative change")
        let growing = DiskRecordTests.record(hours: 5) { 100 * gigabyte + UInt64($0 * 1e9) }
        try check(growing.change!.delta > 0, "free space that grew is a positive change")
        let flat = DiskRecordTests.record(hours: 5) { _ in 100 * gigabyte }
        try check(flat.change?.delta == 0 && flat.daysToFull == nil, "no movement is zero and has no days to full")
    }

    private static func daysToFullNeedsFallingSpaceAndUnderThirtyDays() throws {
        // 5 GB a day from 100 GB free: full in 20 days.
        let falling = DiskRecordTests.record(hours: 24) { 100 * gigabyte - UInt64($0 / 24 * 5e9) }
        let days = falling.daysToFull
        try check(days != nil && abs(days! - 19) < 0.5, "about 19 days left at 5 GB a day from 95 GB (\(days ?? -1))")
        let slow = DiskRecordTests.record(hours: 24) { 100 * gigabyte - UInt64($0 / 24 * 1e9) }
        try check(slow.change!.delta < 0 && slow.daysToFull == nil, "falling but 30 days or more away says nothing")
        let growing = DiskRecordTests.record(hours: 24) { 100 * gigabyte + UInt64($0 / 24 * 5e9) }
        try check(growing.daysToFull == nil, "growing space has no days to full")
        let early = DiskRecordTests.record(hours: 0.5) { 100 * gigabyte - UInt64($0 * 50e9) }
        try check(early.change == nil && early.daysToFull == nil, "under an hour of samples states no change and no projection")
    }

    /// A read between two samples, such as the one a clean ends with, moves the change and the days to full at once.
    private static func theChangeEndsAtTheNewestReading() throws {
        var record = DiskRecordTests.record(hours: 24) { 100 * gigabyte - UInt64($0 / 24 * 5e9) }
        try check(record.change?.delta == -5 * Int64(gigabyte) && record.daysToFull != nil, "the day used 5 GB")
        let kept = record.samples
        try check(!record.append(sample(24 * hour + 60, free: 107 * gigabyte)) && record.samples == kept, "a minute later is not a sample")
        let after = record.change
        try check(after != nil && after!.delta > 6 * Int64(gigabyte) && after!.coversFullDay && record.daysToFull == nil,
                  "a clean that freed 12 GB turns the day's loss into a gain without waiting for the next sample")
        try check(!record.append(sample(24 * hour + 120, free: 1, total: 0)) && record.latest?.free == 107 * gigabyte, "an impossible reading is not the newest")
        try check(DiskRecord(normalizing: record.samples).latest == kept.last, "a record from the file ends at its last sample")
    }

    private static func theChangeStatesItsRealSpan() throws {
        let day = DiskRecordTests.record(hours: 30) { 100 * gigabyte - UInt64($0 * 1e8) }
        let full = day.change!
        try check(full.coversFullDay && abs(full.span - 24 * hour) <= DiskRecord.sampleInterval, "30 hours of samples compare over 24 hours")
        let seven = DiskRecordTests.record(hours: 7) { 100 * gigabyte - UInt64($0 * 1e8) }
        try check(!seven.change!.coversFullDay && abs(seven.change!.span - 7 * hour) < 1, "7 hours on file says 7 hours, not 24")
        let none = DiskRecordTests.record(hours: 0.9) { _ in 100 * gigabyte }
        try check(none.change == nil, "under one hour it is not shown")
        let one = DiskRecordTests.record(hours: 1) { 100 * gigabyte - UInt64($0 * 1e9) }
        try check(one.change != nil && one.change!.span == hour, "at one hour it is")
        var gap = DiskRecord()
        gap.append(sample(0, free: 100 * gigabyte)); gap.append(sample(3 * 86_400, free: 90 * gigabyte)); gap.append(sample(3 * 86_400 + 7_200, free: 89 * gigabyte))
        try check(gap.change?.span == 7_200 && gap.change?.delta == -Int64(gigabyte), "a days-long gap is never counted into the day")
    }
}
