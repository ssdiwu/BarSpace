import Foundation

public struct WipeSession: Sendable {
    public enum Exit: Equatable, Sendable {
        case elapsed, escape, unavailable, interrupted, sleep, quit
    }
    public static let holdInterval: TimeInterval = 3
    public let duration: WipeDuration
    public let started: TimeInterval
    public let deadline: TimeInterval
    public private(set) var pressedAt: TimeInterval?
    public private(set) var exit: Exit?

    public init(_ duration: WipeDuration, now: TimeInterval) {
        self.duration = duration
        self.started = now
        self.deadline = now + TimeInterval(duration.rawValue)
    }

    public var active: Bool { exit == nil }

    public mutating func escape(down: Bool, repeated: Bool, now: TimeInterval) {
        tick(now)
        guard active else { return }
        if down {
            if !repeated && pressedAt == nil { pressedAt = now }
        } else {
            pressedAt = nil
        }
    }

    public mutating func tick(_ now: TimeInterval) {
        guard active else { return }
        if now >= deadline { end(.elapsed) }
        else if let pressedAt, now - pressedAt >= Self.holdInterval { end(.escape) }
    }

    public mutating func end(_ reason: Exit) {
        guard active else { return }
        pressedAt = nil
        exit = reason
    }

    public func remaining(_ now: TimeInterval) -> Int {
        guard active, now.isFinite else { return 0 }
        return Int(ceil(min(TimeInterval(duration.rawValue), max(0, deadline - now))))
    }

    public func holdFraction(_ now: TimeInterval) -> Double {
        Self.holdFraction(pressedAt: pressedAt, now: now)
    }

    /// The display samples the same monotonic clock as the exit check, independently
    /// of the driver's watchdog and screen refresh rate. end() clears pressedAt.
    public static func holdFraction(pressedAt: TimeInterval?, now: TimeInterval) -> Double {
        guard let pressedAt, pressedAt.isFinite, now.isFinite else { return 0 }
        return min(1, max(0, (now - pressedAt) / Self.holdInterval))
    }
}

public enum ChargeError: Error, Equatable, Sendable, LocalizedError {
    case unavailable
    case unsupported
    case changed
    case rejected(String)
    case mismatch

    public var errorDescription: String? {
        switch self {
        case .unavailable: L10n.text("Core.charge.unavailable")
        case .unsupported: L10n.text("Core.charge.unsupported")
        case .changed: L10n.text("Core.charge.changed")
        case .rejected(let reason): reason
        case .mismatch: L10n.text("Core.charge.mismatch")
        }
    }
}

public protocol ChargeBackend: Sendable {
    func read() -> ChargeLimitState
    func apply(_ value: Int) throws
}

public enum ChargeTransaction {
    /// Only called when a user finishes moving the control. Never infer success from a write call.
    public static func commit(_ target: Int, expected: Int, via backend: some ChargeBackend) throws -> ChargeLimitState {
        try Task.checkCancellation()
        let before = backend.read()
        guard before.writable else { throw ChargeError.unavailable }
        guard before.value == expected else { throw ChargeError.changed }
        guard before.supported.contains(target) else { throw ChargeError.unsupported }
        if before.value == target { return before }
        try Task.checkCancellation()
        try backend.apply(target)
        let verified = backend.read()
        guard verified.value == target && verified.error == nil else { throw ChargeError.mismatch }
        return verified
    }
}

public enum IslandNotice: Equatable, Sendable {
    case powerConnected(Int?)
    case negotiatedPower(AdapterContract)
    case cable(Int)
    case powerDisconnected(Int?)
    case reachedLimit(Int)
    case copied
    case copyFailed

    public var plugin: PluginID {
        switch self {
        case .powerConnected, .negotiatedPower, .powerDisconnected, .reachedLimit: .battery
        case .cable: .cables
        case .copied, .copyFailed: .wechat
        }
    }
    public var symbol: String {
        switch self {
        case .cable: PluginID.cables.symbol
        case .powerConnected, .negotiatedPower: "bolt.fill"
        case .powerDisconnected: "battery.50percent"
        case .reachedLimit: "checkmark.circle.fill"
        case .copied: "doc.on.clipboard.fill"
        case .copyFailed: "exclamationmark.circle.fill"
        }
    }
    public var title: String {
        switch self {
        case .cable(let port): L10n.format("Cable.connected", port)
        case .powerConnected(let w):
            w.map { L10n.format("Core.notice.connectedWatts", $0) }
                ?? L10n.text("Core.notice.connected")
        case .negotiatedPower(let profile): L10n.format("Core.notice.negotiatedPower", profile.power)
        case .powerDisconnected(let minutes):
            minutes.map { L10n.format("Core.notice.batteryTime", Format.duration($0, compact: true)) }
                ?? Supply.onBattery.title
        case .reachedLimit(let value): L10n.format("Core.notice.reachedLimit", value)
        case .copied: L10n.text("Core.notice.copied")
        case .copyFailed: L10n.text("Core.notice.copyFailed")
        }
    }

    public func allowed(in prefs: Preferences) -> Bool {
        guard let action = prefs.action(plugin, at: .island),
              action == .notify || action == .details else { return false }
        switch self {
        case .powerConnected, .negotiatedPower, .powerDisconnected: return prefs.island.onPowerChange
        case .reachedLimit: return prefs.island.onChargeLimit
        case .cable: return prefs.cableNotices
        case .copied: return prefs.island.onCopySuccess
        case .copyFailed: return prefs.island.onCopyFailure
        }
    }

    public static func power(from previous: BatteryInfo?, to next: BatteryInfo) -> IslandNotice? {
        guard let previous, previous.present, next.present,
              let before = previous.plugged, let after = next.plugged else { return nil }
        if before != after {
            guard after else { return .powerDisconnected(next.runtimeMinutes) }
            if let profile = next.contract { return .negotiatedPower(profile) }
            return .powerConnected(next.adapterWatts)
        }
        if after, previous.state == .charging, next.state == .limited, let value = next.charge.value,
           value < 100, previous.charge.value == value {
            return .reachedLimit(value)
        }
        return nil
    }
}
