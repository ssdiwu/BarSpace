import Foundation

/// USB PD Discover Identity, passive USB-C cable plug only. SOP (the device)
/// and missing fields cannot identify a cable. Keep unsupported encodings unknown.
public struct CableIdentity: Equatable, Sendable {
    public let milliwatts: Int?
    public let megabitsPerSecond: Int?
    public let vendorReported: Bool

    public static func decode(sopPrime words: [UInt32]) -> Self? {
        guard (4...7).contains(words.count), (words[0] >> 27) & 7 == 3 else { return nil }
        let cable = words[3]
        // A zero-filled or truncated word can look like a 5 A USB 2 cable.
        // Interpret only a complete passive Type-C plug, with valid v1.0
        // version, termination, latency and independent capability fields.
        let vendorReported = words[0] & 0xffff != 0
        guard (cable >> 21) & 7 == 0,
              (cable >> 18) & 3 == 2, (1...8).contains((cable >> 13) & 15),
              (cable >> 11) & 3 < 2 else { return nil }
        let epr = cable & (1 << 17) != 0
        let voltage = (cable >> 9) & 3
        let current = (cable >> 5) & 3
        let power: Int? = switch (current, voltage, epr) {
        case (1, 0, false): 60_000
        case (2, 0, false): 100_000
        case (2, 3, true): 240_000
        default: nil
        }
        let speed: Int? = switch cable & 7 {
        case 0 where current == 1 || current == 2: 480
        case 1: 5_000
        case 2: 10_000
        case 3: 40_000
        case 4: 80_000
        default: nil
        }
        guard speed != nil || power != nil else { return nil }
        // A zero VID means the maker isn't identified. Accept only complete,
        // internally consistent ratings for these plugs, and flag them in UI.
        guard vendorReported || (power != nil && speed != nil) else { return nil }
        return Self(milliwatts: power, megabitsPerSecond: speed, vendorReported: vendorReported)
    }
}
