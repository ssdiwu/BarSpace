import Foundation
import Testing
import BarSpaceCore
@testable import BarSpaceSystem

@Suite("网络接口计量与展示")
struct NetworkCarrierTests {
    @Test func meterOmitsOnlyDisplayNames() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let large = (UInt64(1) << 54) + 1
        let fields: [String: [NSNumber]] = [
            "en2": [NSNumber(value: large), 0, NSNumber(value: UInt32.max)],
            "en10": [0, NSNumber(value: UInt64.max), 7],
            "en7": [1, 2, 0], "en8": [1, 2], "en9": [1, 2, 3],
            "enX": [1, 2, 5], "bridge0": [1, 2, 6]
        ]
        let physical = Set(fields.keys).subtracting(["en9"])
        let display = SystemSampler.carriers(fields, physical: physical, date: date, uptime: 8.5, continuousTime: 90.25)
        let meter = SystemSampler.carriers(fields, physical: physical, date: date, uptime: 8.5,
                                           continuousTime: 90.25, includeNames: false)
        #expect(display.names == ["en10", "en2"])
        #expect(meter.names.isEmpty)
        #expect(meter.sample == display.sample)
        #expect(meter.sample == NetworkSample(date: date, uptime: 8.5, counters: [
            "en2#4294967295": CounterPair(large, 0), "en10#7": CounterPair(0, UInt64.max)
        ], continuousTime: 90.25))
    }

    @Test func zeroDisconnectIndexChangeAndSleepKeepSeparateBaselines() {
        let start = Date(timeIntervalSince1970: 20_000 * 86_400)
        let usage = NetworkUsage(now: start)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func record(_ t: Double, _ bytes: Int?, _ index: Int, asleep: Double = 0) -> UsageRow {
            let date = start.addingTimeInterval(t)
            let fields: [String: [NSNumber]] = bytes.map { ["en0": [NSNumber(value: $0), 0, NSNumber(value: index)]] } ?? [:]
            let frame = SystemSampler.carriers(fields, physical: ["en0"], date: date, uptime: t - asleep,
                                                continuousTime: t, includeNames: false)
            #expect(frame.names.isEmpty)
            #expect(frame.sample.counters.isEmpty == (bytes == nil))
            usage.record(frame.sample)
            return usage.report(.today, ending: date, calendar: calendar).summary
        }
        #expect(!record(0, 0, 1).recorded)
        let zero = record(30, 0, 1)
        #expect(zero.recorded && zero.total == 0 && !zero.partial)
        #expect(record(60, 1_000, 2).total == 0)
        #expect(record(90, 1_042, 2).upload == 42)
        #expect(record(120, nil, 2).partial)
        #expect(record(150, 2_000, 2).upload == 42)
        #expect(record(180, 2_007, 2).upload == 49)
        #expect(record(270, 9_000, 2, asleep: 60).upload == 49)
        #expect(record(300, 9_009, 2, asleep: 60).upload == 58)
    }
}
