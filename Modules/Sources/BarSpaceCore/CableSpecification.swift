/// Offline public specifications. Each article is the corresponding Apple
/// technical specifications page. See doc/PORT_SPECS.md for the source index.
public struct MacPortSpecification: Sendable, Equatable {
    public enum Technology: Sendable, Equatable {
        case tb5, tb4, tb3USB4, usb10, usb2
    }

    public enum Layout: Sendable, Equatable {
        case uniform(Technology)
        case desktop(front: Technology, rear: Technology?)
        case mixedIMac
        case neo
    }

    public let family: String
    public let count: Int
    public let article: Int
    public let layout: Layout

    public func technology(at location: String?) -> Technology? {
        switch layout {
        case let .uniform(technology): return technology
        case let .desktop(front, rear):
            switch location {
            case "front", "left-front", "right-front": return front
            case "back", "left-back", "right-back": return rear
            default: return nil
            }
        case .mixedIMac: return nil
        case .neo:
            switch location {
            case "left-back": return .usb10
            case "left-front": return .usb2
            default: return nil
            }
        }
    }

    public static func lookup(_ model: String, chip: String? = nil) -> Self? {
        func pro(_ article: Int, _ technology: Technology, _ count: Int = 3) -> Self {
            Self(family: "MacBook Pro", count: count, article: article, layout: .uniform(technology))
        }
        func air(_ article: Int, _ technology: Technology) -> Self {
            Self(family: "MacBook Air", count: 2, article: article, layout: .uniform(technology))
        }
        func mini(_ article: Int, _ count: Int, _ layout: Layout) -> Self {
            Self(family: "Mac mini", count: count, article: article, layout: layout)
        }
        func studio(_ article: Int, _ layout: Layout) -> Self {
            Self(family: "Mac Studio", count: 6, article: article, layout: layout)
        }
        func iMac(_ article: Int, _ count: Int, _ layout: Layout) -> Self {
            Self(family: "iMac", count: count, article: article, layout: layout)
        }
        switch model {
        case "Mac18,1": return pro(148300, .tb4)
        case "Mac17,11", "Mac17,13": return pro(148301, .tb5)
        case "Mac17,10", "Mac17,12": return pro(148302, .tb5)
        case "Mac17,7", "Mac17,9": return pro(126318, .tb5)
        case "Mac17,6", "Mac17,8": return pro(126319, .tb5)
        case "Mac17,2": return pro(125405, .tb4)
        case "Mac16,1": return pro(121552, .tb4)
        case "Mac16,6", "Mac16,8": return pro(121553, .tb5)
        case "Mac16,7", "Mac16,5": return pro(121554, .tb5)
        case "Mac15,3": return pro(117735, .tb3USB4, 2)
        case "Mac15,6", "Mac15,8", "Mac15,10": return pro(117736, .tb4)
        case "Mac15,7", "Mac15,9", "Mac15,11": return pro(117737, .tb4)
        case "Mac14,5", "Mac14,9": return pro(111340, .tb4)
        case "Mac14,6", "Mac14,10": return pro(111838, .tb4)
        case "Mac14,7": return pro(111869, .tb3USB4, 2)
        case "MacBookPro18,3", "MacBookPro18,4": return pro(111902, .tb4)
        case "MacBookPro18,1", "MacBookPro18,2": return pro(111901, .tb4)
        case "MacBookPro17,1": return pro(111893, .tb3USB4, 2)
        case "Mac17,4": return air(126321, .tb4)
        case "Mac17,3": return air(126320, .tb4)
        case "Mac16,13": return air(122210, .tb4)
        case "Mac16,12": return air(122209, .tb4)
        case "Mac15,13": return air(118552, .tb3USB4)
        case "Mac15,12": return air(118551, .tb3USB4)
        case "Mac14,15": return air(111346, .tb3USB4)
        case "Mac14,2": return air(111867, .tb3USB4)
        case "MacBookAir10,1": return air(111883, .tb3USB4)
        case "Mac17,5": return Self(family: "MacBook Neo", count: 2, article: 126322, layout: .neo)
        case "Macmini9,1": return mini(111894, 2, .uniform(.tb3USB4))
        case "Mac14,3": return mini(111837, 2, .uniform(.tb4))
        case "Mac14,12": return mini(111837, 4, .uniform(.tb4))
        case "Mac16,10", "Mac16,11":
            // Apple groups these identifiers together. Don't infer the chip
            // from the order of the model list or the port number.
            let rear: Technology? = switch chip {
            case "Apple M4": .tb4
            case "Apple M4 Pro": .tb5
            default: nil
            }
            return mini(121555, 5, .desktop(front: .usb10, rear: rear))
        case "Mac18,5": return mini(128108, 5, .desktop(front: .usb10, rear: .tb4))
        case "Mac17,16": return mini(128108, 5, .desktop(front: .usb10, rear: .tb5))
        case "Mac13,1": return studio(111900, .desktop(front: .usb10, rear: .tb4))
        case "Mac13,2": return studio(111900, .uniform(.tb4))
        case "Mac14,13": return studio(111835, .desktop(front: .usb10, rear: .tb4))
        case "Mac14,14": return studio(111835, .uniform(.tb4))
        case "Mac16,9": return studio(122211, .desktop(front: .usb10, rear: .tb5))
        case "Mac15,14": return studio(122211, .uniform(.tb5))
        case "Mac17,14": return studio(128107, .desktop(front: .usb10, rear: .tb5))
        case "Mac17,15": return studio(128107, .uniform(.tb5))
        case "iMac21,1": return iMac(111895, 4, .mixedIMac)
        case "iMac21,2": return iMac(111895, 2, .uniform(.tb3USB4))
        case "Mac15,4": return iMac(117733, 2, .uniform(.tb3USB4))
        case "Mac15,5": return iMac(117734, 4, .mixedIMac)
        case "Mac16,2": return iMac(121556, 2, .uniform(.tb4))
        case "Mac16,3": return iMac(121557, 4, .uniform(.tb4))
        case "Mac18,3": return iMac(148298, 2, .uniform(.tb4))
        case "Mac18,4": return iMac(148299, 4, .uniform(.tb4))
        case "Mac14,8": return Self(family: "Mac Pro", count: 8, article: 111343, layout: .uniform(.tb4))
        default: return nil
        }
    }
}

public enum USBConnectionDiagnosis: Sendable, Equatable {
    case notDetected, awaitingPeer, fabricRateUnknown, fourLaneDPWithUSB2
    case unknownLink, unknownCableRating, linkAboveRating, portLimited
    case compareCable, linkBelowRating, matchesRating, usb10Limit, hostConflict
}

/// Compare reported limits against the primary negotiated link only. A USB 2
/// companion path, a power profile, and a display rate are never substitutes.
public func diagnoseUSBConnection(
    detected: Bool, awaitingPeer: Bool, fabric: Bool, usb3: Bool, usb2: Bool,
    usbMbps: Double?, display: Bool, lanes: Int?, megabitsPerSecond: Int?,
    host: MacPortSpecification.Technology?
) -> USBConnectionDiagnosis {
    guard detected else { return .notDetected }
    if awaitingPeer { return .awaitingPeer }
    if host == .usb2 && (usb3 || fabric) { return .hostConflict }
    if host == .usb10 && (fabric || (usb3 && usbMbps == 20_000)) { return .hostConflict }
    if fabric { return .fabricRateUnknown }
    guard usb3 || usb2 else { return .unknownLink }
    let rates: [Double] = usb3 ? [5_000, 10_000, 20_000] : [1.5, 12, 480]
    if let usbMbps, !rates.contains(usbMbps) { return .unknownLink }
    if display && lanes == 4 && usb2 && !usb3 { return .fourLaneDPWithUSB2 }
    guard let current = usbMbps else { return .unknownLink }
    if host == .usb2 && current == 480 { return .portLimited }
    let rated = megabitsPerSecond.flatMap { [480, 5_000, 10_000, 40_000, 80_000].contains($0) ? $0 : nil }
    if let rated, current > Double(rated) { return .linkAboveRating }
    if host == .usb10 && current == 10_000 { return .usb10Limit }
    guard let rated else { return .unknownCableRating }
    if current < Double(rated) { return .linkBelowRating }
    return rated == 480 ? .compareCable : .matchesRating
}
