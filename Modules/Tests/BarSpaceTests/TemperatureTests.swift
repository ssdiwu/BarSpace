import Foundation
import Testing
import BarSpaceCore
@testable import BarSpaceSystem

@Suite("温度采样与曲线")
struct TemperatureTests {
    private func reading(at time: TimeInterval, mean: Double = 40, airport: Double = 25) -> Readings {
        var result = Readings()
        result.cpuTemperatureSampledAt = time
        result.batteryTemperatureSampledAt = time
        result[.cpuTemperature] = mean
        result.cpuPeakTemperature = mean + 5
        result.cpuMean30Temperature = mean - 1
        result.airportTemperature = airport
        result[.batteryTemperature] = 32
        result.thermalPressure = .fair
        result.cpuSensorLabel = "sensor A"
        result.cpuMean30SampleCount = 3
        result.cpuMean30ObservedSeconds = 6
        return result
    }

    @Test func publicSourcesAndPressure() throws {
        let sources = TemperatureSource.allCases
        #expect(sources.map(\.id) == [.cpuMean, .cpuPeak, .cpuMean30, .airport])
        let data = try JSONEncoder().encode(sources)
        #expect(try JSONDecoder().decode([TemperatureSource].self, from: data) == sources)
        #expect(sources.allSatisfy { Readings().temperature($0) == nil })
        #expect(Readings().thermalPressure == nil)
        let sample = reading(at: 1)
        #expect(sources.map { sample.temperature($0) } == [40, 45, 39, 25])
        #expect(sample[.batteryTemperature] == 32)
        #expect(ThermalPressure(.nominal) == .nominal)
        #expect(ThermalPressure(.fair) == .fair)
        #expect(ThermalPressure(.serious) == .serious)
        #expect(ThermalPressure(.critical) == .critical)
    }

    @Test func onlyFreshPassesEnterTheWindowAndCurves() {
        var sampler = TemperatureSampler()
        var history = History()
        var polls = 0
        for tick in 0...61 {
            let now = Double(tick)
            var result = Readings()
            sampler.apply(to: &result, at: now) {
                polls += 1
                return .init(mean: 20 + now, peak: 25 + now, count: 18, airport: 33)
            }
            result.batteryTemperatureSampledAt = now
            result[.batteryTemperature] = 31
            history.add(result, at: now, enabled: [.cpu, .battery])
            let stamp = Double(tick / 3 * 3)
            #expect(result.cpuTemperatureSampledAt == stamp)
            #expect(result.cpuSensorLabel == L10n.format("Core.sampler.sensors", 18))
            let fresh = (0...tick).filter { $0.isMultiple(of: 3) && tick - $0 <= 30 }
            #expect(result.cpuMean30SampleCount == fresh.count)
            #expect(result.cpuMean30ObservedSeconds == min(30, now))
            #expect(result.cpuMean30Temperature == 20 + Double(fresh.reduce(0, +)) / Double(fresh.count))
            if tick == 60 {
                #expect(history[temperature: .cpuMean].count == 21)
                #expect(history[temperature: .cpuMean].first?.time == 0)
            }
        }
        #expect(polls == 21)
        let expected = stride(from: 3, through: 60, by: 3).map(Double.init)
        for source in TemperatureSource.allCases {
            #expect(history[temperature: source].map(\.time) == expected)
        }
        #expect(history[.batteryTemperature].isEmpty)
        #expect(history[temperature: .cpuPeak].last?.value == 85)
        #expect(history[temperature: .airport].last?.value == 33)
    }

    @Test func irregularPassesUseActualTimeAndEqualPointWeights() {
        var sampler = TemperatureSampler()
        func sample(_ time: Double, _ value: Double) -> Readings {
            var result = Readings()
            sampler.apply(to: &result, at: time) {
                .init(mean: value, peak: value, count: 1, airport: nil)
            }
            return result
        }
        let first = sample(0, 80)
        #expect(first.cpuSensorLabel == L10n.format("Core.sampler.sensor", 1))
        #expect(first.cpuMean30Temperature == 80 && first.cpuMean30ObservedSeconds == 0)
        for t in [1.0, 1.5, 2.9] { #expect(sample(t, 99).cpuMean30SampleCount == 1) }
        for t in [3.25, 7.5, 11, 15.5, 19, 23, 26.5] { _ = sample(t, 40) }
        let boundary = sample(30, 40)
        #expect(boundary.cpuMean30SampleCount == 9)
        #expect(boundary.cpuMean30Temperature == 400.0 / 9)
        let later = sample(33.5, 40)
        #expect(later.cpuMean30SampleCount == 8 && later.cpuMean30Temperature == 40)
        #expect(later.cpuMean30ObservedSeconds == 30)
        #expect(sample(35, 10).cpuMean30Temperature == 40)
        let earlier = sample(34, 50)
        #expect(earlier.cpuMean30SampleCount == 1 && earlier.cpuMean30Temperature == 50)
        #expect(sample(40, 65).cpuMean30Temperature == 65)
        sampler = TemperatureSampler()
        #expect(sample(41, 45).cpuMean30Temperature == 45)
    }

    @Test func expiredSamplesLeaveTheMeanEvenOnCachedAndFailedPasses() {
        var sampler = TemperatureSampler()
        var history = History()
        let samples: [Int: Double] = [0: 90, 6: 40, 26: 70]
        var polls: [Int] = []
        var results: [Int: Readings] = [:]
        for tick in [0, 3, 6, 10, 14, 18, 22, 26, 29, 31, 32, 36, 37, 40, 44, 48, 52, 55, 56, 57] {
            var result = Readings()
            sampler.apply(to: &result, at: Double(tick)) {
                polls.append(tick)
                let m = samples[tick]
                return .init(mean: m, peak: m, count: m == nil ? 0 : 1, airport: 27)
            }
            history.add(result, at: Double(tick), enabled: [.cpu])
            results[tick] = result
        }
        #expect(!polls.contains(31) && !polls.contains(37) && !polls.contains(57))
        #expect(results[31]?.cpuMean30Temperature == 55 && results[31]?.cpuMean30SampleCount == 2)
        #expect(results[36]?.cpuMean30Temperature == 55)
        #expect(results[37]?.cpuMean30Temperature == 70 && results[37]?.cpuMean30SampleCount == 1)
        #expect(results[40]?.cpuMean30Temperature == 70 && results[40]?.temperature(.cpuMean) == nil)
        #expect(results[56]?.cpuMean30Temperature == 70)
        #expect(results[57]?.cpuMean30Temperature == nil && results[57]?.cpuMean30SampleCount == 0)
        #expect(results[57]?.cpuMean30ObservedSeconds == 0)
        let graph = history[temperature: .cpuMean30]
        #expect(graph.map(\.time) == polls.map(Double.init))
        #expect(graph.compactMap(\.value) == [90, 65, 200.0 / 3])
        #expect(graph.filter { $0.time > 26 }.allSatisfy { $0.value == nil })
    }

    @Test func cpuAndAirportCanFailIndependently() {
        var sampler = TemperatureSampler()
        var history = History()
        for tick in 0...3 {
            let time = Double(tick * 3)
            var result = Readings()
            sampler.apply(to: &result, at: time) {
                if tick == 1 { return .init(mean: .nan, peak: .nan, count: 0, airport: 26) }
                return .init(mean: 40 + time, peak: 50 + time, count: 7, airport: tick == 2 ? .infinity : 25)
            }
            if tick == 1 {
                #expect(result.cpuSensorLabel == nil && result.cpuPeakTemperature == nil)
                #expect(result.cpuMean30Temperature == 40 && result.cpuMean30SampleCount == 1)
            }
            history.add(result, at: time + 0.1, enabled: [.cpu])
        }
        #expect(history[temperature: .cpuMean].map(\.value) == [40, nil, 46, 49])
        #expect(history[temperature: .cpuPeak].map(\.value) == [50, nil, 56, 59])
        #expect(history[temperature: .cpuMean30].map(\.value) == [40, nil, 43, 45])
        #expect(history[temperature: .airport].map(\.value) == [25, 26, nil, 25])
        for source in TemperatureSource.allCases {
            let series = history[temperature: source]
            let lines = zip(series, series.dropFirst()).map { $1.temperatureConnects(to: $0, source: source) }
            #expect(lines == (source == .airport ? [true, false, false] : [false, false, true]))
        }
    }

    @Test func firstValidPointAfterAnEmptyWindowRestartsObservation() {
        var sampler = TemperatureSampler()
        var result = Readings()
        for tick in 0...11 {
            let valid = tick == 0 || tick == 11
            sampler.apply(to: &result, at: Double(3 * tick)) {
                .init(mean: valid ? 42 : nil, peak: valid ? 46 : nil, count: valid ? 2 : 0, airport: 24)
            }
        }
        #expect(result.cpuMean30Temperature == 42)
        #expect(result.cpuMean30SampleCount == 1)
        #expect(result.cpuMean30ObservedSeconds == 0)
    }

    @Test func connectionIntervalsAreSourceSpecific() {
        let start = History.Sample(0, 40)
        let next = History.Sample(3.5, 40)
        #expect(!next.connects(to: start))
        #expect(History.Sample(2.7, 30).connects(to: start))
        for source in TemperatureSource.allCases {
            #expect(next.temperatureConnects(to: start, source: source))
            for point in [History.Sample(1, nil), .init(1, .nan), .init(0, 1), .init(-1, 1), .init(6, 1)] {
                #expect(!point.temperatureConnects(to: start, source: source))
            }
        }
    }

    @Test func pluginStopClearsOnlyItsOwnData() {
        let sample = reading(at: 1)
        var history = History()
        history.add(sample, at: 1, enabled: [.cpu, .battery])
        let snapshot = history
        for plugin in [PluginID.cpu, .battery] {
            var removed = sample
            removed.discard(plugin)
            var discarded = history
            discarded.discard(plugin)
            var disabled = history
            disabled.add(reading(at: 2), at: 2, enabled: plugin == .cpu ? [.battery] : [.cpu])
            for source in TemperatureSource.allCases {
                let cleared = plugin == .cpu
                #expect((removed.temperature(source) == nil) == cleared)
                #expect(discarded[temperature: source].isEmpty == cleared)
                #expect(disabled[temperature: source].isEmpty == cleared)
                #expect(snapshot[temperature: source].count == 1)
            }
            #expect(removed[.batteryTemperature] == (plugin == .battery ? nil : 32))
            #expect(removed.cpuSensorLabel == (plugin == .cpu ? nil : "sensor A"))
            #expect(removed.thermalPressure == (plugin == .cpu ? nil : .fair))
            #expect(removed.cpuMean30SampleCount == (plugin == .cpu ? 0 : 3))
            #expect(removed.cpuMean30ObservedSeconds == (plugin == .cpu ? 0 : 6))
            #expect((removed.cpuTemperatureSampledAt == nil) == (plugin == .cpu))
            #expect((removed.batteryTemperatureSampledAt == nil) == (plugin == .battery))
        }
        history.add(sample, at: 2, enabled: [])
        #expect(history == History())
    }

    @Test func batterySamplesNeverEnterThermalHistory() {
        var withBattery = History(), withoutBattery = History()
        for tick in 0...65 {
            let t = Double(tick)
            var sample = reading(at: t)
            sample[.batteryTemperature] = t
            withBattery.add(sample, at: t, enabled: [.battery])
            withoutBattery.add(Readings(), at: t, enabled: [.battery])
        }
        #expect(withBattery == withoutBattery)
        for source in TemperatureSource.allCases { #expect(withBattery[temperature: source].isEmpty) }
    }

    @Test func staleOrInvalidTimestampsDoNotInventSamples() {
        var history = History()
        func add(_ sample: Readings, _ time: TimeInterval) {
            history.add(sample, at: time, enabled: [.cpu, .battery])
        }
        add(reading(at: 10), 10)
        add(reading(at: 10), 12)
        #expect(history[temperature: .cpuMean] == [.init(10, 40)])
        add(reading(at: 11), 11)
        #expect(history[temperature: .cpuMean] == [.init(11, 40)])
        var sample = reading(at: 12)
        sample.cpuTemperatureSampledAt = 9
        add(sample, 12)
        #expect(history[temperature: .cpuMean] == [.init(9, 40)])
        #expect(sample[.batteryTemperature] == 32)
        for stamp: Double? in [nil, .nan, .infinity, 15, -50] {
            sample.cpuTemperatureSampledAt = stamp
            add(sample, 13)
            #expect(history[temperature: .cpuMean].isEmpty)
        }
        var broken = reading(at: 15, mean: .infinity, airport: .nan)
        broken[.batteryTemperature] = nil
        add(broken, 15)
        for source in TemperatureSource.allCases {
            #expect(history[temperature: source].last == .init(15, nil))
        }
    }
}
