import Foundation
import Testing
@testable import BarSpaceCore
@testable import BarSpaceSystem

@Suite("网络用量")
struct NetworkUsageTests {
    private let midnight = Date(timeIntervalSince1970: 20_000 * 86_400)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }
    private func frame(_ t: Double, _ bytes: UInt64, _ down: UInt64 = 0) -> NetworkSample {
        NetworkSample(date: midnight.addingTimeInterval(t), uptime: t, counters: ["en9": .init(bytes, down)])
    }
    private func temp() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    @Test func carriersOnlyAndChurn() {
        let usage = NetworkUsage()
        func collect(_ t: Double, _ a: Int, _ b: Int?, index: Int = 1) {
            let virtual: [NSNumber] = [NSNumber(value: Int(t) * 100_000_000), 0, 99]
            var fields = ["en0": [NSNumber(value: a), 0, NSNumber(value: index)],
                          "utun1": virtual, "lo0": virtual, "bridge0": virtual, "vmenet1": virtual,
                          "en5": virtual, "enX": virtual, "awdl0": virtual]
            if let b { fields["en2"] = [NSNumber(value: b), 0, 2] }
            let result = SystemSampler.carriers(fields, physical: Set(fields.keys).subtracting(["en5"]),
                                                date: midnight.addingTimeInterval(t), uptime: t)
            #expect(result.names == (b == nil ? ["en0"] : ["en0", "en2"]))
            usage.record(result.sample)
        }
        func total(_ t: Double) -> UsageRow { usage.report(.today, ending: midnight.addingTimeInterval(t), calendar: utc).summary }
        collect(0, 0, nil)
        collect(1, 105_000_000, nil)
        #expect(total(1).upload == 105_000_000 && !total(1).partial)
        collect(2, 105_000_000, 99_999)
        collect(3, 205_000_000, 100_099_999)
        #expect(total(3).upload == 305_000_000 && total(3).partial)
        collect(4, 1, 100_100_009)
        collect(5, 2000, 100_100_019, index: 3)
        collect(6, 2005, nil, index: 3)
        #expect(total(6).upload == 305_000_025)
    }

    @Test func zeroLowFrequencyGapsAndSleep() {
        let usage = NetworkUsage()
        func row(_ t: Double) -> UsageRow { usage.report(.today, ending: midnight.addingTimeInterval(t), calendar: utc).summary }
        usage.record(frame(0, 42))
        #expect(!row(1).recorded)
        usage.record(frame(1, 42))
        #expect(row(1).recorded && !row(1).partial && row(1).total == 0)
        usage.record(frame(31, 542, 100))
        usage.record(frame(111, 643, 200))
        #expect(row(111).total == 801 && !row(111).partial)
        usage.interrupt()
        usage.record(frame(115, 10000))
        usage.record(frame(116, 10001))
        usage.record(NetworkSample(date: midnight.addingTimeInterval(117), uptime: 117, counters: [:]))
        usage.record(frame(118, 12000))
        usage.record(NetworkSample(date: midnight.addingTimeInterval(218), uptime: 119, counters: ["en9": .init(99999, 0)]))
        #expect(row(218).total == 802 && row(218).partial)
    }

    @Test func midnightConservationRollingWindowAndCalendarDays() {
        let usage = NetworkUsage()
        usage.record(frame(-30, 0))
        usage.record(frame(30, 101, 99))
        let end = midnight.addingTimeInterval(30)
        let day = usage.report(.today, ending: end, calendar: utc)
        #expect(day.summary.upload == 51 && day.summary.download == 50 && !day.summary.partial)
        for period in UsagePeriod.allCases where period != .today {
            let result = usage.report(period, ending: end, calendar: utc)
            #expect(result.rows.count == (period == .week ? 7 : period == .month ? 30 : 25))
            #expect(result.summary.total == 200 && result.summary.partial)
            #expect(result.rows.reduce(UInt64(0)) { $0 + $1.upload } == result.summary.upload)
            #expect(result.rows.reduce(UInt64(0)) { $0 + $1.download } == result.summary.download)
        }
        let cut = usage.report(.last24Hours, ending: midnight.addingTimeInterval(86_415), calendar: utc)
        #expect(cut.summary.start == midnight.addingTimeInterval(15))
        #expect(cut.summary.upload == 25 && cut.summary.download == 25)
    }

    @Test func daylightSavingHours() throws {
        var cal = utc
        cal.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        for (month, day, count) in [(3, 8, 23), (11, 1, 25)] {
            let end = try #require(cal.date(from: DateComponents(year: 2026, month: month, day: day, hour: 23, minute: 59)))
            let usage = NetworkUsage()
            let start = cal.startOfDay(for: end)
            for t in stride(from: 0, through: count * 3600 - 60, by: 60) {
                usage.record(NetworkSample(date: start.addingTimeInterval(Double(t)), uptime: Double(t),
                                           counters: ["en0": .init(UInt64(t), 0)]))
            }
            let report = usage.report(.today, ending: end, calendar: cal)
            #expect(report.rows.count == count && Set(report.rows.map(\.id)).count == count)
            #expect(report.summary.total == UInt64(count * 3600 - 60) && !report.summary.partial)
            #expect(report.rows.allSatisfy { $0.recorded && !$0.partial })
            let rolling = usage.report(.last24Hours, ending: end, calendar: cal)
            #expect(end.timeIntervalSince(rolling.summary.start) == 86_400)
        }
    }

    @Test func firstDayOfCalendarWindowsWhenTodaySkipsMidnight() throws {
        var cal = utc
        cal.timeZone = try #require(TimeZone(identifier: "America/Santiago"))
        let end = try #require(cal.date(from: DateComponents(year: 2024, month: 9, day: 8, hour: 12)))
        let today = cal.startOfDay(for: end)
        try #require(cal.component(.hour, from: today) == 1)

        for (period, month, day, count) in [(UsagePeriod.week, 9, 2, 7), (.month, 8, 10, 30)] {
            let start = try #require(cal.date(from: DateComponents(year: 2024, month: month, day: day, hour: 0)))
            let usage = NetworkUsage()
            // One minute on either side of the first day's midnight. Only the second belongs.
            for (seconds, up, down) in [(-60, 0, 0), (0, 50, 70), (60, 61, 83)] {
                usage.record(NetworkSample(date: start.addingTimeInterval(Double(seconds)), uptime: Double(seconds + 60),
                                           counters: ["en0": .init(UInt64(up), UInt64(down))]))
            }
            let report = usage.report(period, ending: end, calendar: cal)
            #expect(report.summary.start == start)
            #expect(report.summary.upload == 11 && report.summary.download == 13)
            #expect(report.rows.count == count && report.rows.last?.start == today)
            #expect(report.rows.first?.start == start && report.rows.first?.total == 24)
            #expect(report.rows.reduce(UInt64(0)) { $0 + $1.total } == report.summary.total)
            #expect(usage.report(.today, ending: end, calendar: cal).summary.start == today)
            #expect(usage.report(.last24Hours, ending: end, calendar: cal).summary.start == end.addingTimeInterval(-86_400))
        }
    }

    @Test func calendarWindowsIncludeBothOccurrencesOfMidnight() throws {
        var cal = utc
        cal.timeZone = try #require(TimeZone(identifier: "America/Havana"))
        // On November 3, 2024, both 04:00 and 05:00 UTC were local midnight.
        let start = try #require(utc.date(from: DateComponents(year: 2024, month: 11, day: 3, hour: 4)))
        let usage = NetworkUsage()
        for offset in [0, 3600] {
            let instant = start.addingTimeInterval(Double(offset))
            try #require(cal.component(.hour, from: instant) == 0)
            for t in [0, 60] {
                usage.record(NetworkSample(date: instant.addingTimeInterval(Double(t)), uptime: Double(offset + t),
                                           counters: ["en0": .init(UInt64(t), 0)]))
            }
            usage.interrupt()
        }
        for (period, month, day) in [(UsagePeriod.week, 11, 9), (.month, 12, 2)] {
            let end = try #require(cal.date(from: DateComponents(year: 2024, month: month, day: day, hour: 12)))
            let report = usage.report(period, ending: end, calendar: cal)
            #expect(report.summary.start == start && report.summary.upload == 120)
            #expect(report.rows.first?.end == start.addingTimeInterval(25 * 3600))
            #expect(report.rows.first?.upload == 120)
        }
    }

    @Test func batchedSaveReopenExclusiveWriterAndClear() throws {
        let dir = temp(), fm = FileManager.default
        defer { try? fm.removeItem(at: dir) }
        let root = dir.appendingPathComponent("NetworkUsage")
        let file = root.appendingPathComponent("20000.json")
        do {
            let usage = NetworkUsage(directory: dir, now: midnight)
            try #require(usage.problem == nil)
            for i in 0..<300 { usage.record(frame(Double(i), UInt64(i))) }
            #expect(!fm.fileExists(atPath: file.path))
            usage.record(frame(300, 300))
            let data = try Data(contentsOf: file)
            let rows = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
            #expect(rows.count == 5 && rows.allSatisfy { Set($0.keys) == ["start", "end", "up", "down", "gap"] })
            let competitor = NetworkUsage(directory: dir, now: midnight)
            #expect(competitor.problem == .busy)
            competitor.clear()
            usage.record(frame(310, 310))
            #expect(try Data(contentsOf: file) == data)
            usage.interrupt()
        }
        do {
            let usage = NetworkUsage(directory: dir, now: midnight)
            try #require(usage.problem == nil)
            usage.record(frame(380, 9999))
            usage.record(frame(381, 10001))
            let row = usage.report(.today, ending: midnight.addingTimeInterval(381), calendar: utc).summary
            #expect(row.total == 312 && row.partial)
            usage.clear()
            usage.flush()
            #expect(!fm.fileExists(atPath: file.path))
            usage.record(frame(382, 30000))
            usage.record(frame(383, 30001))
            usage.flush()
        }
        let reopened = NetworkUsage(directory: dir, now: midnight)
        #expect(reopened.report(.today, ending: midnight.addingTimeInterval(383), calendar: utc).summary.total == 1)
    }

    @Test func damagedFileWriteFailureAndRecovery() throws {
        let dir = temp(), fm = FileManager.default
        defer { try? fm.removeItem(at: dir) }
        let root = dir.appendingPathComponent("NetworkUsage")
        let file = root.appendingPathComponent("20000.json")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        for bytes in [Data("broken".utf8), Data("[]".utf8), Data("[{\"start\":-1,\"end\":2,\"up\":1,\"down\":0,\"gap\":false}]".utf8)] {
            try bytes.write(to: file)
            let usage = NetworkUsage(directory: dir, now: midnight)
            #expect(usage.problem == .read)
            usage.record(frame(0, 1))
            usage.record(frame(1, 2))
            usage.interrupt()
            #expect(try Data(contentsOf: file) == bytes)
            usage.clear()
            #expect(usage.problem == nil)
        }
        let usage = NetworkUsage(directory: dir, now: midnight)
        try fm.createDirectory(at: file, withIntermediateDirectories: false)
        usage.record(frame(0, 0))
        usage.record(frame(30, 500))
        usage.flush()
        #expect(usage.problem == .save)
        usage.clear()
        #expect(usage.problem == .clear)
        try fm.removeItem(at: file)
        usage.clear()
        #expect(usage.problem == nil)
    }

    @Test func backgroundConsentRequiresCurrentSessionAndValidPreferences() throws {
        let dir = temp()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = PreferencesRepository(directory: dir)
        var prefs = Preferences()
        prefs.setEnabled(.network, true)
        try repo.save(prefs)
        #expect(!repo.permitsBackground(active: true))
        try repo.authorizeBackground(true)
        #expect(!repo.permitsBackground(active: false))
        #expect(repo.permitsBackground(active: true))
        prefs.setEnabled(.network, false)
        try repo.save(prefs)
        #expect(!repo.permitsBackground(active: true))
        try Data("broken".utf8).write(to: repo.url)
        #expect(!repo.permitsBackground(active: true))
        try FileManager.default.removeItem(at: repo.url)
        #expect(!repo.permitsBackground(active: true))
        try repo.authorizeBackground(false)
        try repo.authorizeBackground(false)
        #expect(!repo.hasBackgroundConsent)
    }

    @Test func handoffAfterSingleBaselinePreservesEarlierHistory() throws {
        let dir = temp()
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let original = NetworkUsage(directory: dir, now: midnight)
            original.record(frame(0, 0))
            original.record(frame(1, 77))
            original.interrupt()
        }
        // Simulate a history file from the previous build without a clock anchor.
        let anchor = dir.appendingPathComponent("UsageClock.plist")
        try FileManager.default.removeItem(at: anchor)
        do {
            let first = NetworkUsage(directory: dir, now: midnight)
            first.record(frame(2, 0))
            #expect(FileManager.default.fileExists(atPath: anchor.path))
            first.interrupt()
        }
        do {
            let future = midnight.addingTimeInterval(31 * 86400)
            let next = NetworkUsage(directory: dir, now: future)
            next.record(.init(date: future.addingTimeInterval(3), uptime: 3, counters: [:]))
            next.interrupt()
            #expect(next.lastSample == nil)
        }
        let restored = NetworkUsage(directory: dir, now: midnight)
        #expect(restored.report(.today, ending: midnight.addingTimeInterval(4), calendar: utc).summary.total == 77)
    }

    @Test func clockJumpDuringBothHandoffsCannotDeleteSavedUsage() throws {
        let dir = temp()
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let usage = NetworkUsage(directory: dir, now: midnight)
            usage.record(frame(0, 0))
            usage.record(frame(1, 77))
            usage.interrupt()
        }
        for second in [2.0, 4.0] {
            let future = midnight.addingTimeInterval(31 * 86400)
            let next = NetworkUsage(directory: dir, now: future)
            for t in [second, second + 1] {
                next.record(.init(date: future.addingTimeInterval(t), uptime: t, counters: ["en9": .init(800, 0)]))
            }
            next.interrupt()
            #expect(next.lastSample == nil)
        }
        let restored = NetworkUsage(directory: dir, now: midnight)
        #expect(restored.report(.today, ending: midnight.addingTimeInterval(6), calendar: utc).summary.total == 77)
    }

    @Test func forwardClockJumpCannotExpireHistory() throws {
        try checkClockJump(interrupt: false)
    }

    @Test func sleepAcrossMidnightResumesWithFreshCounters() {
        let usage = NetworkUsage()
        usage.record(frame(-30, 200))
        usage.record(frame(-10, 230))
        usage.interrupt()
        for second in [60, 61] {
            usage.record(.init(date: midnight.addingTimeInterval(Double(second)), uptime: Double(second - 69),
                               counters: ["en9": .init(UInt64(3000 + second), 0)], continuousTime: Double(second)))
        }
        let report = usage.report(.last24Hours, ending: midnight.addingTimeInterval(61), calendar: utc)
        #expect(report.summary.upload == 31 && report.summary.partial)
        #expect(report.rows.last?.upload == 1)
    }

    @Test func clockGuardSurvivesDisableDuringBadDates() throws {
        try checkClockJump(interrupt: true)
    }

    private func checkClockJump(interrupt: Bool) throws {
        let dir = temp()
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let usage = NetworkUsage(directory: dir, now: midnight)
            usage.record(frame(0, 0))
            usage.record(frame(1, 100_000_000))
            usage.flush()
            for tick in [2.0, 3.0, 304.0] {
                if interrupt && tick == 304 { usage.interrupt() }
                usage.record(.init(date: midnight.addingTimeInterval(31 * 86400 + tick), uptime: tick,
                                   counters: ["en9": .init(200_000_000, 0)]))
            }
            usage.record(frame(305, 300_000_000))
            usage.record(frame(306, 300_000_001))
            usage.interrupt()
        }
        let restored = NetworkUsage(directory: dir, now: midnight)
        let row = restored.report(.today, ending: midnight.addingTimeInterval(306), calendar: utc).summary
        #expect(row.upload == 100_000_001 && row.partial)
    }

    @Test func rollbackDoesNotEraseSavedDay() throws {
        let dir = temp()
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let usage = NetworkUsage(directory: dir, now: midnight)
            usage.record(frame(0, 0))
            usage.record(frame(1, 100_000_000))
            usage.interrupt()
        }
        do {
            let rollback = NetworkUsage(directory: dir, now: midnight.addingTimeInterval(-86400))
            rollback.record(frame(-30, 0))
            rollback.record(frame(-10, 77))
            rollback.interrupt()
            #expect(rollback.problem == nil)
        }
        let restored = NetworkUsage(directory: dir, now: midnight)
        let result = restored.report(.last24Hours, ending: midnight.addingTimeInterval(2), calendar: utc)
        #expect(result.summary.upload == 100_000_000)
    }

    @Test func rollingCutInsideAnInterruptedMinuteAfterRestart() throws {
        let dir = temp()
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let usage = NetworkUsage(directory: dir, now: midnight)
            usage.record(frame(0, 0))
            usage.record(frame(10, 1000))
            usage.interrupt()
            usage.record(frame(50, 5000))
            usage.record(frame(60, 5000))
            usage.interrupt()
        }
        let usage = NetworkUsage(directory: dir, now: midnight)
        #expect(usage.problem == nil)
        let result = usage.report(.last24Hours, ending: midnight.addingTimeInterval(86430), calendar: utc)
        #expect(result.summary.recorded && result.summary.partial)
        #expect(result.summary.first == midnight.addingTimeInterval(50))
        #expect(result.summary.total == 0)
        #expect(usage.report(.today, ending: midnight.addingTimeInterval(60), calendar: utc).summary.total == 1000)
    }

    @Test func lateTimersPreserveAwakeDeltas() {
        for t: Double in [299, 300, 301, 3602] {
            let usage = NetworkUsage()
            usage.record(frame(0, 0))
            usage.record(frame(t, 100_000_000, 777))
            let row = usage.report(.today, ending: midnight.addingTimeInterval(t), calendar: utc).summary
            #expect(row.recorded && !row.partial && row.total == 100_000_777)
        }
    }

    @Test func boundedFilesAndPreferences() throws {
        let dir = temp(), fm = FileManager.default
        defer { try? fm.removeItem(at: dir) }
        let usage = NetworkUsage(directory: dir, now: midnight)
        for day in 0..<45 {
            let t = Double(day * 86400)
            usage.record(frame(t, 0))
            usage.record(frame(t + 1, 1))
            usage.interrupt()
        }
        let files = try fm.contentsOfDirectory(atPath: dir.appendingPathComponent("NetworkUsage").path)
        #expect(files.count == 31 && !files.contains("20000.json"))
        let report = usage.report(.month, ending: midnight.addingTimeInterval(44 * 86400 + 1), calendar: utc)
        #expect(report.summary.total == 30)
        var prefs = try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8))
        #expect(prefs.usagePeriod == .today)
        for value in UsagePeriod.allCases {
            prefs.usagePeriod = value
            prefs.resetMenu()
            #expect(try PreferencesFile.decode(PreferencesFile(prefs).data()).usagePeriod == value)
        }
    }
}
