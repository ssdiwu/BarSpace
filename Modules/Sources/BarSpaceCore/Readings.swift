import Foundation

public enum Supply: String, Codable, Sendable, CaseIterable {
    case unknown = "待获取"
    case noBattery = "无内置电池"
    case onBattery = "电池供电"
    case drawingWhileConnected = "已接电源 · 正在耗电"
    case charging = "正在充电"
    case reportedCharging
    case powered = "外接供电"
    case connectedAfterFull
    case paused = "暂未充电"
    case limited = "已达上限"
    case charged = "已充满"
    public var title: String {
        switch self {
        case .unknown: L10n.text("Core.supply.unknown")
        case .noBattery: L10n.text("Core.supply.noBattery")
        case .onBattery: L10n.text("Core.supply.onBattery")
        case .drawingWhileConnected: L10n.text("Core.supply.drawingWhileConnected")
        case .charging: L10n.text("Core.supply.charging")
        case .reportedCharging: L10n.text("Core.supply.reportedCharging")
        case .powered, .connectedAfterFull: L10n.text("Core.supply.powered")
        case .paused: L10n.text("Core.supply.paused")
        case .limited: L10n.text("Core.supply.limited")
        case .charged: L10n.text("Core.supply.charged")
        }
    }

    public var symbol: String {
        switch self {
        case .unknown: "questionmark"
        case .noBattery, .powered: "powerplug.fill"
        case .charging, .charged, .connectedAfterFull: "bolt.fill"
        case .reportedCharging: "bolt"
        case .paused: "pause.fill"
        case .limited: "checkmark"
        case .onBattery: "battery.50percent"
        case .drawingWhileConnected: "arrow.down.right"
        }
    }

    public var compact: String {
        switch self {
        case .unknown, .noBattery: "—"
        case .onBattery: L10n.text("Core.supply.compact.onBattery")
        case .drawingWhileConnected: L10n.text("Core.supply.compact.drawingWhileConnected")
        case .charging: L10n.text("Core.supply.compact.charging")
        case .reportedCharging: L10n.text("Core.supply.compact.reportedCharging")
        case .powered, .connectedAfterFull: L10n.text("Core.supply.compact.powered")
        case .paused: L10n.text("Core.supply.compact.paused")
        case .limited: L10n.text("Core.supply.compact.limited")
        case .charged: L10n.text("Core.supply.compact.charged")
        }
    }

    public static func classify(connected: Bool, charging: Bool, full: Bool, level: Double?,
                                limit: Int?, drawingWhileConnected: Bool) -> Supply {
        guard connected else { return .onBattery }
        if drawingWhileConnected { return .drawingWhileConnected }
        if charging { return .charging }
        if let level, level >= 99.5 { return .charged }
        if let limit, limit < 100, let level, level >= Double(limit) { return .limited }
        if full { return .powered }
        return .paused
    }
}

public enum MemoryPressure: Int, Sendable {
    case normal = 1, warning = 2, critical = 4
    public var title: String {
        switch self {
        case .normal: L10n.text("Core.pressure.normal")
        case .warning: L10n.text("Core.pressure.warning")
        case .critical: L10n.text("Core.pressure.critical")
        }
    }
}

public struct ChargeLimitState: Equatable, Sendable {
    public var value: Int?
    public var supported: [Int]
    public var error: String?
    public var writable: Bool { value != nil && supported.count > 1 && error == nil }
    public init(value: Int? = nil, supported: [Int] = [], error: String? = nil) {
        self.supported = Set(supported.filter { (80...100).contains($0) }).sorted()
        self.value = value.flatMap { (0...100).contains($0) ? $0 : nil }
        self.error = error
    }
}

/// The active adapter profile, never the largest profile the charger advertises.
public struct AdapterContract: Equatable, Sendable {
    public let millivolts: Int
    public let milliamps: Int
    public var watts: Double { Double(millivolts * milliamps) / 1_000_000 }

    public init?(millivolts: Int, milliamps: Int) {
        guard (1_000...60_000).contains(millivolts), (1...10_000).contains(milliamps),
              (1_000_000...500_000_000).contains(millivolts * milliamps) else { return nil }
        self.millivolts = millivolts
        self.milliamps = milliamps
    }

    public var profile: String {
        "\(Self.decimal(Double(millivolts) / 1_000)) V × \(Self.decimal(Double(milliamps) / 1_000)) A"
    }
    public var power: String { Self.decimal(watts, precision: 1) + " W" }

    private static func decimal(_ n: Double, precision: Int = 3) -> String {
        n.formatted(.number.precision(.fractionLength(0...precision)))
    }
}

/// Keep physical power flow separate from the visible supply status.
/// Only the menu also smooths brief reversals during ordinary charging.
public struct MenuChargeTrend: Sendable {
    private var samples: [(time: TimeInterval, watts: Double, drawing: Bool)] = []
    private var sustained = false
    private var fullSession: (time: TimeInterval, holding: Bool)?
    public init() {}

    public mutating func apply(to reading: inout Readings, charging: Bool?, at now: TimeInterval) {
        reading.battery.menuCharging = nil
        let previous = fullSession.flatMap { now > $0.time && now - $0.time < 3 ? $0 : nil }
        fullSession = nil
        let level = reading.externalLevel
        reading.battery.afterFull = previous?.holding == true && level == 99
        if reading.fullSupply != nil {
            // A full battery need not report IsCharging or positive current.
            self = Self()
            if now.isFinite { fullSession = (now, true) }
            reading.battery.minutesToFull = nil
            return
        }
        if previous != nil, let level, level < 100,
           !(reading.battery.state == .charging && (reading[.watts] ?? 0) >= 0.05) {
            // Once below 99%, use actual flow until charging resumes. A slight
            // rebound or an idle sample must not start a new full session.
            self = Self()
            fullSession = (now, false)
            return
        }
        guard charging == true, reading.battery.present, reading.battery.plugged == true,
              reading.menuSupply == .charging || reading.menuSupply == .drawingWhileConnected,
              let watts = reading[.watts], now.isFinite else {
            self = Self()
            return
        }
        if let previous = samples.last, now <= previous.time || now - previous.time >= 3 {
            self = Self()
        }
        samples.removeAll { now - $0.time > 10 }
        samples.append((now, watts, reading.battery.state == .drawingWhileConnected))
        let average = samples.reduce(0) { $0 + $1.watts } / Double(samples.count)
        let draws = samples.filter(\.drawing).count
        if let first = samples.first, now - first.time >= 8,
           draws * 3 >= samples.count * 2, average <= -3 {
            sustained = true
        } else if average > -1 || draws * 2 < samples.count {
            sustained = false
        }
        reading.battery.menuCharging = !sustained
    }
}

public struct BatteryInfo: Equatable, Sendable {
    public var present = false
    public var plugged: Bool?
    public var state = Supply.unknown
    fileprivate var menuCharging: Bool?
    fileprivate var afterFull = false
    public var runtimeMinutes: Int?
    public var minutesToFull: Int?
    public var healthDescription: String?
    public var adapterWatts: Int?
    public var contract: AdapterContract?
    public var inputWatts: Double?
    public var loadWatts: Double?
    /// True only when the sampler corroborated a deficit using one source and sampling pass.
    public var confirmedLoadDeficit = false
    public var charge = ChargeLimitState()

    public init() {}

    public static func remainingRuntime(_ minutes: Int?, connected: Bool?, charging: Bool?) -> Int? {
        guard connected == false, charging == false else { return nil }
        return validDuration(minutes)
    }

    public static func validDuration(_ minutes: Int?) -> Int? {
        guard let minutes, (1...10_080).contains(minutes) else { return nil }
        return minutes
    }

    /// A charge limit is a ceiling. Neither a limit change nor the absence of
    /// current tells us which system policy, if any, is holding charging back.
    public func explanation(watts: Double?) -> String? {
        explanation(for: state, watts: watts)
    }

    fileprivate func explanation(for supply: Supply, watts: Double?) -> String? {
        switch supply {
        case .limited:
            guard let limit = charge.value, limit < 100 else { return L10n.text("Core.battery.checking") }
            return L10n.format("Core.battery.limited", limit)
        case .paused:
            if charge.value == 100 {
                return L10n.text("Core.battery.unlimited")
            }
            return L10n.text("Core.battery.paused")
        case .charging:
            if let watts, abs(watts) < 0.05 { return L10n.text("Core.battery.nearZero") }
            return nil
        case .reportedCharging: return L10n.text("Core.battery.unverified")
        case .charged: return L10n.text("Core.battery.charged")
        case .connectedAfterFull: return L10n.text("Core.battery.afterFull")
        case .drawingWhileConnected:
            if confirmedLoadDeficit, let watts, watts <= -0.05 {
                return L10n.text("Core.battery.supplementing")
            }
            return L10n.text("Core.battery.drawingWhileConnected")
        case .powered: return L10n.text("Core.battery.powered")
        case .unknown: return L10n.text("Core.battery.unknown")
        case .onBattery, .noBattery: return nil
        }
    }
}

/// Byte fields use bytes, rates use bytes per second, times use minutes and ratios use 0…100.
public struct Readings: Equatable, Sendable {
    public var values: [Field: Double] = [:]
    public var battery = BatteryInfo()
    public var diskCapacity: Double?
    public var memoryCapacity: Double?
    public var networkSample: NetworkSample?
    public var interfaces: [String] = []
    public var networkStartedAt: Date?
    public var cpuSensorLabel: String?
    public var thermalPressure: ThermalPressure?
    public var cpuPeakTemperature: Double?
    public var cpuMean30Temperature: Double?
    public var airportTemperature: Double?
    /// Uptime of the sensor pass, including failed attempts. Cached frames keep the original time.
    public var cpuTemperatureSampledAt: TimeInterval?
    public var batteryTemperatureSampledAt: TimeInterval?
    public var cpuMean30SampleCount = 0
    /// Elapsed observation since the first valid reading, capped at 30 seconds.
    public var cpuMean30ObservedSeconds: TimeInterval = 0
    public var updatedAt: Date?
    public var unavailable: [PluginID: String] = [:]

    public init() {}

    public subscript(_ key: Field) -> Double? {
        get {
            switch key {
            case .limit: return battery.charge.value.map(Double.init)
            case .hours, .minutes, .duration, .runtime:
                guard let mins = BatteryInfo.validDuration(battery.runtimeMinutes) else { return nil }
                if key == .hours { return Double(mins / 60) }
                if key == .minutes { return Double(mins % 60) }
                return Double(mins)
            case .progress:
                guard let pct = self[.level], let limit = self[.limit], limit > 0 else { return nil }
                return min(100, max(0, pct * 100 / limit))
            case .supply: return nil
            default: return values[key].flatMap { $0.isFinite ? $0 : nil }
            }
        }
        set {
            values[key] = newValue.flatMap { $0.isFinite ? $0 : nil }
        }
    }

    /// An immediate re-enable must never reveal a previously disabled plugin's snapshot.
    public mutating func discard(_ plugin: PluginID) {
        for key in plugin.manifest.fields { values[key] = nil }
        unavailable[plugin] = nil
        switch plugin {
        case .cpu:
            cpuSensorLabel = nil
            thermalPressure = nil
            cpuPeakTemperature = nil
            cpuMean30Temperature = nil
            airportTemperature = nil
            cpuTemperatureSampledAt = nil
            cpuMean30SampleCount = 0
            cpuMean30ObservedSeconds = 0
        case .memory: memoryCapacity = nil
        case .disk: diskCapacity = nil
        case .network:
            networkSample = nil
            interfaces.removeAll()
            networkStartedAt = nil
        case .battery:
            battery = BatteryInfo()
            batteryTemperatureSampledAt = nil
        case .wechat, .wipe, .shelf, .awake, .screenshot, .cables: break
        }
    }

    public func fraction(_ key: Field) -> Double? {
        guard let value = self[key] else { return nil }
        if key == .minutes { return min(1, max(0, value / 60)) }
        guard key.isPercentage else { return nil }
        return min(1, max(0, value / 100))
    }

    // Match the whole percentage shown in the panel. A lower charge limit
    // has its own checkmark and must never be treated as a full connection.
    fileprivate var externalLevel: Double? {
        guard battery.present, battery.plugged == true, battery.state != .noBattery,
              battery.state != .onBattery, let level = self[.level], (0...100).contains(level)
        else { return nil }
        if let limit = battery.charge.value, (80..<100).contains(limit) {
            return nil
        }
        return level.rounded(.toNearestOrEven)
    }

    fileprivate var fullSupply: Supply? {
        switch externalLevel {
        case 100: .charged
        case 99 where battery.afterFull: .connectedAfterFull
        default: nil
        }
    }

    public var supplyExplanation: String? {
        battery.explanation(for: fullSupply ?? battery.state, watts: self[.watts])
    }

    public var menuSupply: Supply {
        if let fullSupply { return fullSupply }
        guard battery.present, battery.plugged == true,
              battery.state != .noBattery, battery.state != .onBattery else { return battery.state }
        if battery.charge.error == nil, let limit = battery.charge.value, (80..<100).contains(limit),
           let level = self[.level], (0...100).contains(level),
           level.rounded(.toNearestOrEven) == Double(limit) { return .limited }
        if let charging = battery.menuCharging, battery.state == .charging || battery.state == .drawingWhileConnected {
            return charging ? .charging : .drawingWhileConnected
        }
        return battery.state
    }

    /// Read the same condition as the compact UI, with full spoken units.
    public func menuAccessibilityValue(_ key: Field) -> String {
        key == .supply ? menuSupply.title : string(key)
    }

    public func string(_ key: Field, mode: ValueFormat = .detail) -> String {
        if key == .supply {
            return mode == .detail ? (fullSupply ?? battery.state).title : menuSupply.compact
        }
        guard let n = self[key], abs(n) < 1.0e18 else { return "—" }
        if key.isPercentage { return Format.whole(n) + (mode == .dial ? "" : "%") }
        let compact = mode == .compact || mode == .dial
        switch key {
        case .runtime: return Format.duration(Int(n), compact: mode != .detail)
        case .hours:
            if mode == .detail { return L10n.format("Core.time.hours", Int(n)) }
            return "\(Int(n))" + (mode == .dial ? "" : "h")
        case .duration:
            return mode == .detail ? L10n.format("Core.time.totalMinutes", Int(n)) : "\(Int(n))m"
        case .minutes:
            let minutes = String(format: "%02d", Int(n))
            if mode == .detail { return L10n.format("Core.time.minutes", minutes) }
            return minutes + (mode == .dial ? "" : "m")
        case .batteryTemperature, .cpuTemperature:
            if mode == .dial { return Format.whole(n) }
            return mode == .detail ? String(format: "%.1f °C", n) : Format.whole(n) + "°"
        case .cycles:
            let count = Format.whole(n)
            guard mode == .detail else { return count }
            return count == "1" ? L10n.format("Core.battery.cycle", count)
                                : L10n.format("Core.battery.cycles", count)
        case .watts:
            let unit = mode == .detail ? " W" : "W"
            let value = abs(n) < 0.05 ? 0 : n
            return (value > 0 ? "+" : "") + String(format: "%.1f", value) + unit
        case .memoryPressure: return MemoryPressure(rawValue: Int(n))?.title ?? "—"
        case .diskFree, .diskUsed, .memoryFree, .memoryUsed, .swap, .uploaded, .downloaded:
            let memory = [.memoryFree, .memoryUsed, .swap].contains(key)
            return Format.bytes(n, compact: compact, binary: memory)
        case .diskRead, .diskWrite, .upload, .download:
            return Format.bytes(n, compact: compact, rate: true)
        default: return Format.whole(n)
        }
    }
}

public enum ValueFormat: Sendable { case compact, full, detail, dial }

public enum Format {
    public static func whole(_ n: Double) -> String { String(format: "%.0f", n) }

    public static func bytes(_ n: Double?, compact: Bool = false, binary: Bool = false, rate: Bool = false) -> String {
        guard var n, n >= 0, n.isFinite else { return "—" }
        let base = binary ? 1024.0 : 1000.0
        let names = compact ? ["B", "K", "M", "G", "T", "P", "E"] : ["B", "KB", "MB", "GB", "TB", "PB", "EB"]
        var index = 0
        while n >= base && index < names.count - 1 {
            n /= base
            index += 1
        }
        if n.rounded() >= base && index < names.count - 1 {
            n /= base
            index += 1
        }
        let fractional = index > 0 && (n < 10 || (!compact && n < 100))
        var digits = fractional ? String(format: "%.1f", n) : whole(n)
        if digits.hasSuffix(".0") { digits.removeLast(2) }
        return digits + (compact ? "" : " ") + names[index] + (rate && !compact ? "/s" : "")
    }

    public static func duration(_ minutes: Int?, compact: Bool = false) -> String {
        guard let minutes = BatteryInfo.validDuration(minutes) else { return "—" }
        if minutes < 60 { return compact ? "\(minutes)m" : L10n.format("Core.time.totalMinutes", minutes) }
        let min = String(format: "%02d", minutes % 60)
        let hr = minutes / 60
        return compact ? "\(hr)h\(min)m" : L10n.format("Core.time.hourMinute", hr, min)
    }
}

public struct History: Equatable, Sendable {
    public struct Sample: Equatable, Sendable {
        public let time: TimeInterval
        public let value: Double?
        public init(_ time: TimeInterval, _ value: Double?) { self.time = time; self.value = value }
        public func connects(to previous: Sample) -> Bool {
            value != nil && previous.value != nil && time > previous.time && time - previous.time <= 2.7
        }
    }

    public static func hasLine(_ series: [Sample]) -> Bool {
        zip(series, series.dropFirst()).contains { $1.connects(to: $0) }
    }

    public static let length: TimeInterval = 60
    public static let tracked: [Field] = [.cpuLoad, .memoryLoad, .diskRead, .diskWrite, .upload, .download, .level, .watts]
    // Each tracked field belongs to one built-in plugin. Resolve it once per process.
    private static let sources = tracked.compactMap { field in
        PluginCatalog.all.first { $0.fields.contains(field) }.map { (field, $0.id) }
    }
    public private(set) var table: [Field: [Sample]] = [:]
    private var temperatures = TemperatureHistory()
    public subscript(temperature source: TemperatureSource) -> [Sample] { temperatures[source] }
    public init() {}

    public mutating func add(_ readings: Readings, at now: TimeInterval, enabled: Set<PluginID>) {
        guard now.isFinite else { return }
        temperatures.add(readings, at: now, enabled: enabled)
        guard !enabled.isEmpty else { table.removeAll(); return }
        for (field, plugin) in Self.sources {
            guard enabled.contains(plugin) else { table[field] = nil; continue }
            Self.append(Sample(now, readings[field]), to: &table[field, default: []])
        }
    }

    private static func append(_ sample: Sample, to series: inout [Sample]) {
        let now = sample.time
        // One sample per second, including both ends. A sizing hint only.
        let regular = Int(length) + 1
        if let last = series.last?.time, last >= now || now - last > 6 {
            series.removeAll(keepingCapacity: series.capacity < 2 * regular)
        } else {
            // Times increase strictly between resets. Only a prefix can expire.
            let cutoff = now - length
            let expired = series.prefix { $0.time < cutoff }.count
            if expired > 0 {
                if series.capacity >= 2 * regular, series.count - expired < regular {
                    // A burst can leave a large buffer unique long after its points expire.
                    var recent: [Sample] = []
                    recent.reserveCapacity(regular)
                    recent.append(contentsOf: series.dropFirst(expired))
                    series = recent
                } else {
                    // Detach shared storage at the current count before sliding the window.
                    series.reserveCapacity(series.count)
                    series.removeFirst(expired)
                }
            } else if series.count >= regular, series.count < regular + 8, series.count == series.capacity {
                // A restart can add a few samples to a full window. Avoid doubling it.
                series.reserveCapacity(regular + 8)
            }
        }
        series.append(sample)
    }

    public mutating func discard(_ plugin: PluginID) {
        temperatures.discard(plugin)
        for key in plugin.manifest.fields { table[key] = nil }
    }

    public subscript(_ field: Field) -> [Sample] { table[field] ?? [] }
}
