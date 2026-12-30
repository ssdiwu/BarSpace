import Foundation

public enum UsagePeriod: String, Codable, CaseIterable, Sendable {
    case today, last24Hours, week, month

    public var hourly: Bool { self == .today || self == .last24Hours }

    func start(ending end: Date, calendar: Calendar) -> Date {
        if self == .last24Hours { return end.addingTimeInterval(-86_400) }
        let today = calendar.startOfDay(for: end)
        guard self != .today else { return today }
        // Midnight may be skipped today or repeated on the first day.
        // Resolve that day's earliest instant after shifting the date.
        let firstDay = calendar.date(byAdding: .day, value: self == .week ? -6 : -29, to: today) ?? today
        return calendar.startOfDay(for: firstDay)
    }
}

/// Only live samples have interface identities. No encoder for this type.
public struct NetworkSample: Equatable, Sendable {
    public let date: Date
    public let uptime: TimeInterval
    public let continuousTime: TimeInterval
    public let counters: [String: CounterPair]

    public init(date: Date, uptime: TimeInterval, counters: [String: CounterPair], continuousTime: TimeInterval? = nil) {
        self.date = date
        self.uptime = uptime
        self.continuousTime = continuousTime ?? uptime
        self.counters = counters
    }
}

public struct UsageRow: Identifiable, Sendable {
    public var id: Date { start }
    public let start: Date
    public let end: Date
    public fileprivate(set) var first: Date?
    public fileprivate(set) var upload: UInt64 = 0
    public fileprivate(set) var download: UInt64 = 0
    public var total: UInt64 { upload + download }
    public var recorded: Bool { first != nil }
    public var partial: Bool { recorded && (gap || abs((through ?? start).timeIntervalSince(end)) > 0.000001) }
    private var through: Date?
    private var gap = false

    fileprivate init(_ start: Date, _ end: Date) {
        self.start = start
        self.end = end
    }

    fileprivate mutating func add(_ from: Date, _ to: Date, _ up: UInt64, _ down: UInt64, incomplete: Bool) {
        if first == nil { first = from }
        gap = gap || incomplete || abs((through ?? start).timeIntervalSince(from)) > 0.000001
        through = to
        upload += up
        download += down
    }
}

public struct UsageReport: Sendable {
    public let summary: UsageRow
    public let rows: [UsageRow]
}

// Absolute minutes keep the two occurrences of a repeated local hour distinct.
// Limit a minute's combined bytes so even a full month of corrupt input cannot overflow.
struct UsageMinute: Codable {
    var start: Double
    var end: Double
    var up: UInt64
    var down: UInt64
    var gap: Bool

    static let limit = UInt64.max / (32 * 1440)
    var midnight: Int { Int(start / 86_400) }
    var boundary: Double { (floor(start / 60) + 1) * 60 }
    var valid: Bool {
        start >= 0 && start < 253_402_300_800 && end > start && end <= boundary &&
            up <= Self.limit && down <= Self.limit - up
    }
}

/// Serialized by the host. A successful clear invalidates both the dirty set and
/// the live baseline before another sample can run. No queued snapshot writers.
public final class NetworkUsage {
    public enum Problem: Sendable { case read, save, clear, busy }
    public private(set) var problem: Problem?
    public private(set) var lastSample: Date?
    private var previous: NetworkSample?
    private var clockOffset: TimeInterval?
    private var clockPending = false
    private var minutes: [UsageMinute] = []
    private var dirty: Set<Int> = []
    private var lastFlush: TimeInterval?
    private var currentDay: Int?
    private let files: UsageFiles?
    private var readable = true

    public init(directory: URL? = nil, now: Date = Date()) {
        files = directory.map(UsageFiles.init)
        do {
            minutes = try files?.load() ?? []
            clockOffset = try files?.readClock()
        } catch {
            readable = false
            problem = files?.locked == true ? .read : .busy
        }
    }

    public func interrupt() {
        previous = nil
        flush()
    }

    public func clear() {
        do {
            try files?.clear()
            previous = nil
            clockOffset = nil
            clockPending = false
            minutes.removeAll()
            dirty.removeAll()
            lastFlush = nil
            lastSample = nil
            readable = true
            problem = nil
        } catch { problem = .clear }
    }

    public func flush() {
        guard readable, clockPending || !dirty.isEmpty else { return }
        do {
            if let files {
                if let clockOffset { try files.saveClock(clockOffset) }
                for day in dirty.sorted() {
                    try files.save(minutes.filter { $0.midnight == day }, day: day)
                }
            }
            clockPending = false
            dirty.removeAll()
            if problem == .save { problem = nil }
        } catch { problem = .save }
    }

    private func prune(_ date: Date) {
        let today = Int(date.timeIntervalSince1970 / 86_400)
        guard today != currentDay else { return }
        currentDay = today
        minutes.removeAll { minute in
            // Newer files can be valid if the Mac's clock moved backwards.
            if minute.midnight >= today - 30 { return false }
            dirty.insert(minute.midnight)
            return true
        }
    }

    public func record(_ sample: NetworkSample) {
        guard readable else { return }
        let time = sample.date.timeIntervalSince1970
        guard time >= 0, time < 253_402_300_800, sample.uptime.isFinite,
              sample.continuousTime.isFinite else { previous = nil; return }
        // A wall-clock jump cannot authorize expiry. Keep the last reliable
        // offset across repeated bad frames, but discard the counter baseline.
        // Unlike uptime, continuousTime advances through sleep. Its reference
        // survives disable/sleep even while counter continuity is broken.
        let offset = time - sample.continuousTime
        if let clockOffset, abs(offset - clockOffset) >= 1,
           floor(time / 86_400) != floor((sample.continuousTime + clockOffset) / 86_400) {
            previous = nil
            return
        }
        // A handoff can happen before the first usable pair of frames. The
        // first trustworthy reference must not depend on any traffic delta.
        clockPending = clockPending || clockOffset == nil
        clockOffset = offset
        if clockPending { flush() }
        prune(sample.date)
        lastSample = sample.date
        defer {
            previous = sample
            if lastFlush == nil { lastFlush = sample.uptime }
            if sample.uptime - (lastFlush ?? 0) >= 300 {
                flush()
                lastFlush = sample.uptime
            }
        }
        guard let prior = previous else { return }
        let span = sample.date.timeIntervalSince(prior.date)
        let elapsed = sample.uptime - prior.uptime
        // A delayed timer alone is not a sleep. Reject clock jumps and unobserved
        // suspension when wall time and the awake clock disagree.
        guard span > 0, elapsed > 0, abs(span - elapsed) < 1 else { return }
        var valid = 0, up: UInt64 = 0, down: UInt64 = 0
        for (key, next) in sample.counters {
            guard let old = prior.counters[key], next.a >= old.a, next.b >= old.b else { continue }
            let a = next.a - old.a, b = next.b - old.b
            guard a <= UsageMinute.limit - up - down, b <= UsageMinute.limit - up - down - a else { continue }
            up += a
            down += b
            valid += 1
        }
        guard valid > 0 else { return }
        let partial = valid != prior.counters.count || valid != sample.counters.count
        var cursor = prior.date.timeIntervalSince1970
        // Do not count the same wall interval twice after a clock rollback.
        guard cursor >= (minutes.last?.end ?? 0) else { return }
        // Bound work by the retention window even for a very late timer.
        let cutoff = Double(Int(time / 86_400) - 30) * 86_400
        if cursor < cutoff {
            let fraction = (time - cutoff) / (time - cursor)
            up = UInt64(Double(up) * fraction)
            down = UInt64(Double(down) * fraction)
            cursor = cutoff
        }
        while cursor < time {
            let stop = min(time, (floor(cursor / 60) + 1) * 60)
            let fraction = (stop - cursor) / (time - cursor)
            let a = stop == time ? up : UInt64(Double(up) * fraction)
            let b = stop == time ? down : UInt64(Double(down) * fraction)
            var item = UsageMinute(start: cursor, end: stop, up: a, down: b, gap: partial)
            var remaining = UsageMinute.limit - a - b
            for earlier in minutes.reversed() {
                if earlier.boundary <= cursor { break }
                guard earlier.up + earlier.down <= remaining else { return }
                remaining -= earlier.up + earlier.down
            }
            // Fold continuous observations only. Keep disjoint coverage in a
            // minute separate so a moving cutoff never allocates bytes to a gap.
            if let old = minutes.last, old.boundary > cursor, old.end == cursor {
                item.start = old.start
                item.up += old.up
                item.down += old.down
                item.gap = partial || old.gap
                minutes.removeLast()
            }
            minutes.append(item)
            dirty.insert(item.midnight)
            cursor = stop
            up -= a
            down -= b
        }
    }

    public func report(_ period: UsagePeriod, ending end: Date, calendar: Calendar = .current) -> UsageReport {
        let start = period.start(ending: end, calendar: calendar)
        var summary = UsageRow(start, end)
        var rows = [UsageRow]()
        var cursor = start
        var i = 0, upper = minutes.count
        while i < upper {
            let mid = (i + upper) / 2
            if minutes[mid].end <= start.timeIntervalSince1970 { i = mid + 1 } else { upper = mid }
        }
        while cursor < end {
            let boundary = calendar.dateInterval(of: period.hourly ? .hour : .day, for: cursor)?.end ?? end
            let next = boundary > cursor ? min(boundary, end) : end
            var row = UsageRow(cursor, next)
            while i < minutes.count, minutes[i].start < next.timeIntervalSince1970 {
                let m = minutes[i]
                let lo = max(cursor.timeIntervalSince1970, m.start), hi = min(next.timeIntervalSince1970, m.end)
                // Cut the leading minute of a rolling window at its actual boundary.
                func portion(_ bytes: UInt64) -> UInt64 {
                    if lo == m.start && hi == m.end { return bytes }
                    let rate = Double(bytes) / (m.end - m.start)
                    return UInt64((rate * (hi - m.start)).rounded()) - UInt64((rate * (lo - m.start)).rounded())
                }
                let a = portion(m.up), b = portion(m.down)
                let from = Date(timeIntervalSince1970: lo), to = Date(timeIntervalSince1970: hi)
                row.add(from, to, a, b, incomplete: m.gap)
                summary.add(from, to, a, b, incomplete: m.gap)
                if m.end > hi { break }
                i += 1
            }
            rows.append(row)
            cursor = next
        }
        return UsageReport(summary: summary, rows: rows)
    }
}
