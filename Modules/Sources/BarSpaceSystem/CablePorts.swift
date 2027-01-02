import Foundation
import IOKit
import BarSpaceCore

/// Apple's UsbPowerSinkAllocation is an allowance on the 5 V USB bus.
/// It is independent of PD contracts, live measurements and cable ratings.
public struct USBPowerAllocation: Equatable, Sendable {
    public let milliamps: Int
    public var milliwatts: Int { milliamps * 5 }

    public init?(milliamps: Int) {
        guard (0...5000).contains(milliamps) else { return nil }
        self.milliamps = milliamps
    }

    private func units(_ milli: Int) -> String {
        (Decimal(milli) / 1000).formatted(.number.precision(.fractionLength(0...3)))
    }
    public var profile: String { "5 V × " + units(milliamps) + " A" }
    public var power: String { units(milliwatts) + " W" }
    public var summary: String { profile + " = " + power }
}

/// One *physical* connector. Do not combine a device's PD identity (SOP)
/// with either cable plug (SOP' / SOP'') or with another port's contract.
public struct CablePort: Equatable, Sendable, Identifiable {
    public enum Location: String, Sendable, Hashable {
        case left, right, front, back
        case leftBack = "left-back", leftFront = "left-front"
        case rightBack = "right-back", rightFront = "right-front"
    }
    public var location: Location?
    public let id: Int
    public let connected: Bool
    public var identity: CableIdentity?
    public var profiles: [AdapterContract] = []
    public var selected: AdapterContract?
    public var devicePower: USBPowerAllocation?
    /// The controller may publish SOP′ before there is a partner or data link.
    fileprivate var contact = false
    fileprivate var partner = false
    public var detected: Bool { connected || contact || identity != nil }
    public var awaitingPeer: Bool {
        detected && !partner && !usb2 && !usb3 && !fabric && !display && profiles.isEmpty && selected == nil
    }
    public var usbMbps: Double?
    public var compatibilityMbps: Double?
    public var usb2 = false
    public var usb3 = false
    public var fabric = false
    public var display = false
    public var lanes: Int?
    public var laneMbps: Int?
    public var displayMbps: Int? {
        guard display, let lanes, let laneMbps else { return nil }
        return lanes * laneMbps
    }

    public init(id: Int, connected: Bool) {
        self.id = id
        self.connected = connected
    }
}

public enum CablePorts {
    public enum Failure: Error { case unavailable }

    /// Transient duplicates may appear during renegotiation. A port has one
    /// near plug, one fixed source table and one DP link. Never pick by order.
    struct Sources {
        enum Kind { case marker, power, video, usb2, usb3 }
        var contact: Bool?
        var partner = false
        private var slowRate: Double?
        private var fastRate: Double?
        private var seen = Set<Kind>()
        private var repeated = Set<Kind>()

        mutating func record(_ kind: Kind) {
            if !seen.insert(kind).inserted { repeated.insert(kind) }
        }

        mutating func recordUSB(fast: Bool, description: String?) {
            record(fast ? .usb3 : .usb2)
            let speed = CablePorts.linkMbps(description, fast: fast)
            if fast { fastRate = speed } else { slowRate = speed }
        }

        func permitsDevice(for port: CablePort) -> Bool {
            port.connected && !port.fabric && (port.usb3 || port.usb2) &&
                !repeated.contains(port.usb3 ? .usb3 : .usb2)
        }

        func permitsFallback(for port: CablePort) -> Bool {
            permitsDevice(for: port) && port.usbMbps == nil
        }

        func resolve(_ port: inout CablePort) {
            // A missing CC service is inconclusive. An explicitly inactive CC
            // on a disconnected port invalidates a lagging SOP′ after unplug.
            port.contact = contact == true
            if !port.connected && contact == false { port.identity = nil }
            port.partner = partner && port.connected
            if repeated.contains(.marker) { port.identity = nil }
            if repeated.contains(.power) { port.selected = nil; port.profiles = [] }
            if repeated.contains(.video) { port.lanes = nil; port.laneMbps = nil }
            guard port.connected else { return }
            port.usb3 = port.usb3 || seen.contains(.usb3)
            port.usb2 = port.usb2 || seen.contains(.usb2)
            guard !port.fabric else { return }
            // A dock can expose its USB 2 and USB 3 paths together. Neither
            // a duplicate nor the slow path can supply a missing fast rate.
            let slow = repeated.contains(.usb2) ? nil : slowRate
            port.usbMbps = port.usb3 ? (repeated.contains(.usb3) ? nil : fastRate) : slow
            port.compatibilityMbps = port.usb3 ? slow : nil
        }
    }

    // No device open, USB requests, shell, serial numbers, or retained registry trees.
    public static func read() throws -> [CablePort] {
        var result: [Int: CablePort] = [:]
        var ambiguous = Set<Int>()
        var seen = Set<UInt64>()
        var devices: [Int: (stamp: Attachment, match: HostMatch, path: String?)] = [:]
        for name in ["IOPort", "AppleHPMInterfaceType10", "AppleHPMInterfaceType11",
                     "AppleHPMInterfaceType12", "AppleHPMInterfaceType18",
                     "AppleTCControllerType10", "AppleTCControllerType11"] {
            try Task.checkCancellation()
            each(name) { service in
                guard property(service, "PortTypeDescription") as? String == "USB-C",
                      let id = number(property(service, "PortNumber")), (1...64).contains(id) else { return }
                let connected = property(service, "ConnectionActive") as? Bool == true
                var key: UInt64 = 0
                guard IORegistryEntryGetRegistryEntryID(service, &key) == KERN_SUCCESS,
                      seen.insert(key).inserted else { return }
                guard result[id] == nil else { ambiguous.insert(id); return }
                let stamp = Attachment(registryID: key, changes: number(property(service, "Plug Event Count")))
                var port = CablePort(id: id, connected: connected)
                port.location = physicalLocation(of: service, id: id)
                if connected {
                    let transports = (property(service, "TransportsActive") as? [String]) ?? []
                    port.usb2 = transports.contains("USB2")
                    port.usb3 = transports.contains("USB3")
                    port.fabric = transports.contains("CIO") || transports.contains("USB4")
                    port.display = transports.contains("DisplayPort")
                }
                var sources = Sources()
                var slowDevice: USBDevice?
                var fastDevice: USBDevice?
                var hostLinks = Set<Sources.Kind>()
                // Traverse even before ConnectionActive. The persistent CC
                // service by itself is not evidence of an inserted plug.
                children(service, port: id, depth: 3) { child in
                    if matches(child, "IOPortTransportComponentCCUSBPDSOPpp") { return }
                    if matches(child, "IOPortTransportComponentCCUSBPDSOPp") {
                        sources.record(.marker)
                        port.identity = identity(property(child, "Metadata"))
                        return
                    }
                    if matches(child, "IOPortTransportStateCC") {
                        if let active = property(child, "Active") as? Bool {
                            sources.contact = (sources.contact ?? true) && active
                        }
                        return
                    }
                    guard connected else { return }
                    if matches(child, "IOPortTransportComponentCCUSBPDSOP") {
                        sources.partner = true
                    } else if matches(child, "IOPortFeaturePowerSource"),
                              property(child, "PowerSourceName") as? String == "USB-PD" {
                        sources.record(.power)
                        let options = property(child, "PowerSourceOptions")
                        let winner = property(child, "WinningPowerSourceOption")
                        fillPower(&port, options: options, winner: winner)
                    } else if matches(child, "IOPortTransportStateDisplayPort"),
                              number(property(child, "SinkCount")).map({ $0 > 0 }) == true {
                        sources.record(.video)
                        port.display = true
                        let rate = property(child, "LinkRateDescription") as? String
                        let lanes = number(property(child, "LaneCount"))
                        fillVideo(&port, lanes: lanes, description: rate)
                    } else {
                        let fast = matches(child, "IOPortTransportStateUSB3")
                        guard fast || matches(child, "IOPortTransportStateUSB2"),
                              property(child, "Active") as? Bool == true else { return }
                        sources.recordUSB(fast: fast, description: property(child, "DataRateDescription") as? String)
                        if property(child, "DataRoleDescription") as? String == "Host" {
                            hostLinks.insert(fast ? .usb3 : .usb2)
                        }
                        if fast { fastDevice = USBDevice(child) } else { slowDevice = USBDevice(child) }
                    }
                }
                sources.resolve(&port)
                // A known data rate does not tell us the device's power allocation.
                if let match = HostMatch(port: port, sources: sources,
                    target: port.usb3 ? fastDevice : slowDevice,
                    isHost: hostLinks.contains(port.usb3 ? .usb3 : .usb2)) {
                    devices[id] = (stamp, match, nil)
                }
                result[id] = port
            }
        }
        guard !result.isEmpty, ambiguous.isEmpty else { throw Failure.unavailable }
        try Task.checkCancellation()
        if !devices.isEmpty {
            each("IOUSBHostDevice") { service in
                guard let device = USBDevice(service, host: true),
                      devices.values.contains(where: { $0.match.target == device }),
                      let path = directPortPath(of: service), let id = portNumber(path: path),
                      let expected = devices[id], expected.match.target == device else { return }
                devices[id]?.match.record(device, on: id,
                    speedCode: number(property(service, "Device Speed")),
                    deviceClass: number(property(service, "bDeviceClass")),
                    allocation: property(service, "UsbPowerSinkAllocation"),
                    capability: property(service, "UsbPowerSinkCapability"),
                    linkBits: number(property(service, "UsbLinkSpeed")))
                devices[id]?.path = path
            }
            // Recheck after *all* devices have been enumerated. Another
            // connector may have changed while reading a neighboring one.
            for (id, (stamp, match, path)) in devices {
                guard let path, var port = result[id],
                      stamp.isCurrent(at: path, port: id) else { continue }
                match.apply(to: &port)
                result[id] = port
            }
        }
        return result.values.sorted { $0.id < $1.id }
    }

    /// The HPM device in the port's own IOService ancestry carries the
    /// hardware coordinates. Port numbers restart for MagSafe and HDMI.
    static func location(for id: Int, number rawNumber: Any?, type: Any?, value: Any?) -> CablePort.Location? {
        func field(_ raw: Any?) -> Int? {
            guard let bytes = raw as? Data else { return number(raw) }
            guard bytes.count == 4 else { return nil }
            return bytes.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
        }
        guard field(type) == 2, field(rawNumber) == id else { return nil }
        if var bytes = value as? Data, bytes.count <= 32 {
            while bytes.last == 0 { bytes.removeLast() }
            return String(data: bytes, encoding: .utf8).flatMap(CablePort.Location.init(rawValue:))
        }
        return (value as? String).flatMap(CablePort.Location.init(rawValue:))
    }

    private static func physicalLocation(of service: io_service_t, id: Int) -> CablePort.Location? {
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(parent) }
        for _ in 0..<4 {
            let portNumber = property(parent, "port-number")
            if portNumber != nil || property(parent, "port-location") != nil {
                return location(for: id, number: portNumber, type: property(parent, "port-type"),
                                value: property(parent, "port-location"))
            }
            var next: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(parent, kIOServicePlane, &next) == KERN_SUCCESS else { return nil }
            IOObjectRelease(parent)
            parent = next
        }
        return nil
    }

    // Resolve the full IOService path, not just the number at the end.
    // A reconnect can reuse the same registry port, VID and PID.
    struct Attachment: Equatable {
        let registryID: UInt64
        let changes: Int?

        func isCurrent(at path: String, port: Int) -> Bool {
            let node = IORegistryEntryFromPath(kIOMainPortDefault, path)
            guard node != 0 else { return false }
            defer { IOObjectRelease(node) }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(node, &id) == KERN_SUCCESS,
                  number(property(node, "PortNumber")) == port,
                  property(node, "ConnectionActive") as? Bool == true else { return false }
            return self == Attachment(registryID: id, changes: number(property(node, "Plug Event Count")))
        }
    }

    // A downstream hub port can also publish UsbIOPort. Do not accept a
    // candidate path until the ancestors rule out an intervening USB device.
    private static func directPortPath(of device: io_service_t) -> String? {
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(device, kIOServicePlane, &parent) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(parent) }
        var path: String?
        for _ in 0..<16 {
            guard !matches(parent, "IOUSBHostDevice") else { return nil }
            if let value = property(parent, "UsbIOPort") as? String {
                guard path == nil || path == value else { return nil }
                path = value
            }
            // A failed parent lookup can hide a hub. Only a positively
            // identified host controller completes the direct path.
            if matches(parent, "AppleUSBHostController") || matches(parent, "IOUSBHostController") {
                return path
            }
            var next: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(parent, kIOServicePlane, &next) == KERN_SUCCESS else { return nil }
            IOObjectRelease(parent)
            parent = next
        }
        return nil
    }

    static func portNumber(path: String) -> Int? {
        guard let leaf = path.split(separator: "/").last, leaf.hasPrefix("Port-USB-C@"),
              let id = Int(leaf.dropFirst("Port-USB-C@".count)), (1...64).contains(id) else { return nil }
        return id
    }

    /// USB 2 and USB 3 use different numeric DataRate codes. Only
    /// interpret explicit link descriptions, never port capabilities.
    static func linkMbps(_ description: String?, fast: Bool) -> Double? {
        guard let description, description.utf8.count <= 80 else { return nil }
        let tokens = description.split(whereSeparator: { $0.isWhitespace })
        guard tokens.count >= 2 else { return nil }
        let suffix = tokens.dropFirst(2).joined(separator: " ")
        guard let amount = Double(tokens[0]),
              tokens[0].allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        let rate: Double
        switch tokens[1] {
        case "Gbps", "Gb/s", "Gbit/s": rate = amount * 1000
        case "Mbps", "Mb/s", "Mbit/s": rate = amount
        default: return nil
        }
        switch (fast, rate) {
        case (false, 1.5): return suffix.isEmpty || suffix == "(Low Speed)" ? rate : nil
        case (false, 12): return suffix.isEmpty || suffix == "(Full Speed)" ? rate : nil
        case (false, 480): return suffix.isEmpty || suffix == "(High Speed)" ? rate : nil
        case (true, 5000): return suffix.isEmpty || suffix == "(SuperSpeed)" ? rate : nil
        case (true, 10000), (true, 20000):
            return ["", "(SuperSpeedPlus)", "(SuperSpeed Plus)"].contains(suffix) ? rate : nil
        default: return nil
        }
    }

    static func associatedSpeed(for port: CablePort, on hostPort: Int?, codes: [Int]) -> Double? {
        guard port.connected, hostPort == port.id, codes.count == 1 else { return nil }
        return usbSpeed(code: codes[0], usb2: port.usb2, usb3: port.usb3)
    }

    static func usbSpeed(code: Int, usb2: Bool, usb3: Bool) -> Double? {
        switch code {
        case 1 where usb2 && !usb3: 12
        case 2 where usb2 && !usb3: 480
        case 3 where usb3: 5_000
        // A SuperSpeedPlus speed code alone cannot tell 10 from 20 Gb/s.
        default: nil
        }
    }

    static func identity(_ raw: Any?) -> CableIdentity? {
        guard let metadata = raw as? [String: Any], let data = metadata["VDOs"] as? [Data],
              (4...7).contains(data.count), data.allSatisfy({ $0.count == 4 }) else { return nil }
        if let count = metadata["VDO Count"], number(count) != data.count { return nil }
        let words = data.map { bytes in
            bytes.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self)) }
        }
        if let kind = metadata["Product Type"], number(kind) != 3 { return nil }
        if let vendor = metadata["Vendor ID"], number(vendor) != Int(words[0] & 0xffff) { return nil }
        return CableIdentity.decode(sopPrime: words)
    }

    static func fillPower(_ port: inout CablePort, options: Any?, winner: Any?) {
        let raw = (options as? NSSet)?.allObjects ?? (options as? [Any]) ?? []
        let list = raw.count <= 32 ? raw.compactMap(fixedProfile) : []
        // More than one fixed entry for the same voltage is ambiguous.
        guard Set(list.map(\.millivolts)).count == list.count else {
            port.profiles = []
            port.selected = nil
            return
        }
        port.profiles = list.sorted { $0.millivolts < $1.millivolts }
        port.selected = fixedProfile(winner).flatMap { list.contains($0) ? $0 : nil }
    }

    static func fixedProfile(_ value: Any?) -> AdapterContract? {
        guard let fields = value as? [String: Any],
              fields["Class"] as? String == "IOPortFeaturePowerSourceOptionFixed",
              let v = number(fields["Voltage (mV)"]), let a = number(fields["Max Current (mA)"]),
              (5000...48000).contains(v), (1...5000).contains(a),
              let profile = AdapterContract(millivolts: v, milliamps: a) else { return nil }
        if let raw = fields["Max Power (mW)"] {
            guard let power = number(raw), abs(Double(power) - profile.watts * 1000) <= 1 else { return nil }
        }
        return profile
    }

    static func fillVideo(_ port: inout CablePort, lanes: Int?, description: String?) {
        port.lanes = nil
        port.laneMbps = nil
        guard let lanes, [1, 2, 4].contains(lanes) else { return }
        port.lanes = lanes
        let rates = ["1.62": 1620, "2.7": 2700, "5.4": 5400, "8.1": 8100,
                     "10": 10000, "13.5": 13500, "20": 20000]
        if let label = description?.split(separator: " "), label.count >= 2, label[1] == "Gbps" {
            port.laneMbps = rates[String(label[0])]
        }
    }

    struct USBDevice: Equatable {
        let vendor: Int
        let product: Int

        init?(vendor: Int, product: Int) {
            guard (1...65535).contains(vendor), (0...65535).contains(product) else { return nil }
            self.vendor = vendor
            self.product = product
        }

        init?(_ entry: io_registry_entry_t, host: Bool = false) {
            guard let vid = number(property(entry, host ? "idVendor" : "Vendor ID")),
                  let pid = number(property(entry, host ? "idProduct" : "Product ID")) else { return nil }
            self.init(vendor: vid, product: pid)
        }
    }

    // Exists only during one read. Physical path and primary link identity
    // must both match. Two matches invalidate the sample in either order.
    struct HostMatch {
        let target: USBDevice
        private let portID: Int
        private let needsSpeed: Bool
        private let allowsPower: Bool
        private var count = 0
        private var speed: Int?
        private var linkBits: Int?
        private var power: USBPowerAllocation?

        init?(port: CablePort, sources: Sources, target: USBDevice?, isHost: Bool) {
            guard let target, sources.permitsDevice(for: port) else { return nil }
            needsSpeed = sources.permitsFallback(for: port)
            allowsPower = isHost && sources.contact != false
            guard needsSpeed || allowsPower else { return nil }
            self.target = target
            portID = port.id
        }

        mutating func record(_ device: USBDevice, on id: Int, speedCode: Int?, deviceClass: Int?,
                             allocation: Any?, capability: Any?, linkBits: Int? = nil) {
            guard id == portID, device == target else { return }
            count += 1
            guard count == 1 else { return }
            speed = speedCode
            self.linkBits = linkBits
            // The hub's budget cannot be assigned to its downstream devices.
            guard allowsPower, let deviceClass, (0...255).contains(deviceClass), deviceClass != 9,
                  let value = CablePorts.current(allocation) else { return }
            if let capability {
                guard let limit = CablePorts.current(capability), value <= limit else { return }
            }
            power = USBPowerAllocation(milliamps: value)
        }

        func apply(to port: inout CablePort) {
            guard port.id == portID else { return }
            port.devicePower = nil
            guard count == 1, port.connected, !port.fabric, port.usb2 || port.usb3 else { return }
            // Reject contradictory device evidence before using either field.
            // A rate already reported by the port remains authoritative.
            guard compatible(with: port) else { return }
            if needsSpeed, port.usbMbps == nil, let speed {
                port.usbMbps = associatedSpeed(for: port, on: portID, codes: [speed])
            }
            port.devicePower = power
        }

        private func compatible(with port: CablePort) -> Bool {
            var rate = port.usbMbps
            if let linkBits, linkBits > 0 {
                let hostRate = Double(linkBits) / 1_000_000
                guard (hostRate > 480) == port.usb3 else { return false }
                if let rate, rate != hostRate { return false }
                rate = hostRate
            }
            // Device Speed is a class code, not USBSpeed or bits per second.
            // SuperSpeedPlus alone cannot distinguish 10 from 20 Gb/s.
            guard let speed, (0...5).contains(speed) else { return true }
            guard (speed >= 3) == port.usb3 else { return false }
            guard let mbps = rate else { return true }
            switch speed {
            case 0: return mbps == 1.5
            case 1: return mbps == 12
            case 2: return mbps == 480
            case 3: return mbps == 5000
            case 4: return mbps == 10000 || mbps == 20000
            default: return mbps == 20000
            }
        }
    }

    private static func current(_ raw: Any?) -> Int? {
        guard !(raw is NSDecimalNumber), let value = number(raw),
              (0...5000).contains(value) else { return nil }
        return value
    }

    private static func number(_ value: Any?) -> Int? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return Int(exactly: n)
    }

    private static func matches(_ service: io_object_t, _ name: String) -> Bool {
        IOObjectConformsTo(service, name) != 0
    }

    private static func property(_ entry: io_registry_entry_t, _ name: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func each(_ name: String, _ block: (io_service_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &iterator) == KERN_SUCCESS else { return }
        drain(iterator, block)
    }

    static func belongsToPort(_ id: Int, parent: Any?, type: Any?, builtIn: Any?) -> Bool {
        guard number(parent) == id else { return false }
        if let type, type as? String != "USB-C" { return false }
        if let builtIn, number(builtIn) != id { return false }
        return true
    }

    private static func children(_ service: io_registry_entry_t, port: Int, depth: Int, _ block: (io_registry_entry_t) -> Void) {
        guard depth > 0 else { return }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &iterator) == KERN_SUCCESS else { return }
        drain(iterator) { child in
            // Prune the entire branch, including descendants that might claim
            // the correct port under a mismatched intermediate node.
            guard belongsToPort(port, parent: property(child, "ParentPortNumber"),
                                type: property(child, "ParentPortTypeDescription"),
                                builtIn: property(child, "ParentBuiltInPortNumber")) else { return }
            block(child)
            children(child, port: port, depth: depth - 1, block)
        }
    }

    private static func drain(_ iterator: io_iterator_t, _ block: (io_object_t) -> Void) {
        defer { IOObjectRelease(iterator) }
        while !Task.isCancelled {
            let entry = IOIteratorNext(iterator)
            guard entry != 0 else { break }
            block(entry)
            IOObjectRelease(entry)
        }
    }
}

/// Loaded once when a cable view needs physical placement or specifications. Never read a serial number, enumerate
/// models from the network or run a subprocess when the device list changes.
public struct CableHost: Sendable {
    public let identifier: String?
    public let specification: MacPortSpecification?

    public init(identifier: String?, chip: String? = nil) {
        self.identifier = identifier
        specification = identifier.flatMap { MacPortSpecification.lookup($0, chip: chip) }
    }

    public static let current: Self = {
        func read(_ key: String) -> String? {
            var bytes = [UInt8](repeating: 0, count: 256)
            var length = bytes.count
            guard sysctlbyname(key, &bytes, &length, nil, 0) == 0,
                  (2...bytes.count).contains(length), bytes[length - 1] == 0 else { return nil }
            return String(bytes: bytes.prefix(length - 1), encoding: .ascii)
        }
        let model = read("hw.model")
        let needsChip = model == "Mac16,10" || model == "Mac16,11"
        return Self(identifier: model, chip: needsChip ? read("machdep.cpu.brand_string") : nil)
    }()
}
