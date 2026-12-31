import Foundation

public enum TemperatureSource: String, Codable, Sendable, CaseIterable, Identifiable {
    case cpuMean, cpuPeak, cpuMean30, airport

    public var id: Self { self }
}

public enum ThermalPressure: String, Sendable {
    case nominal, fair, serious, critical
}

extension Readings {
    public func temperature(_ source: TemperatureSource) -> Double? {
        let value = switch source {
        case .cpuMean: self[.cpuTemperature]
        case .cpuPeak: cpuPeakTemperature
        case .cpuMean30: cpuMean30Temperature
        case .airport: airportTemperature
        }
        return value.flatMap { $0.isFinite ? $0 : nil }
    }
}

extension History.Sample {
    /// Compare adjacent samples of the same source, including failed attempts.
    public func temperatureConnects(to previous: History.Sample, source _: TemperatureSource) -> Bool {
        guard value?.isFinite == true, previous.value?.isFinite == true else { return false }
        // A three-second poll can slip by a display tick. Two full polls are a gap.
        return time > previous.time && time - previous.time < 6
    }
}

/// The publication clock ages all curves, even while a slow sensor returns its cached pass.
struct TemperatureHistory: Equatable, Sendable {
    private var series: [TemperatureSource: [History.Sample]] = [:]
    private var publishedAt: TimeInterval?

    subscript(_ source: TemperatureSource) -> [History.Sample] { series[source] ?? [] }

    mutating func discard(_ plugin: PluginID) {
        if plugin == .cpu { self = Self() }
    }

    mutating func add(_ readings: Readings, at now: TimeInterval, enabled: Set<PluginID>) {
        let cutoff = now - History.length
        guard enabled.contains(.cpu), let stamp = readings.cpuTemperatureSampledAt,
              (cutoff...now).contains(stamp) else {
            if !series.isEmpty { self = Self() }
            return
        }
        if let publishedAt, now < publishedAt { self = Self() }
        for source in TemperatureSource.allCases {
            if let last = series[source]?.last, stamp < last.time {
                series[source] = nil
            } else if let first = series[source]?.first, first.time < cutoff {
                let expired = series[source, default: []].prefix { $0.time < cutoff }.count
                series[source, default: []].removeFirst(expired)
            }
            guard series[source]?.last?.time != stamp else { continue }
            // A window can still contain valid samples while the current
            // CPU pass failed. Leave a gap rather than plotting a new point.
            let missed = source == .cpuMean30 && readings.temperature(.cpuMean) == nil
            series[source, default: []].append(.init(stamp, missed ? nil : readings.temperature(source)))
        }
        publishedAt = now
    }
}
