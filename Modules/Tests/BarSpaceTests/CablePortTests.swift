import Foundation
import Testing
@testable import BarSpaceCore
@testable import BarSpaceSystem

@Suite("USB-C")
struct CablePortTests {
    @Test func upgradeAndLocations() throws {
        var p = try PreferencesFile.decode(Data(#"{"version":1,"preferences":{"gap":5}}"#.utf8))
        #expect(!p.isEnabled(.cables))
        #expect(p.action(.cables, at: .contextMenu) == nil)
        p.setEnabled(.cables, true)
        #expect(p.action(.cables, at: .shortcuts) == .details)
        #expect(p.action(.cables, at: .contextMenu) == .details)
        #expect(p.action(.cables, at: .island) == .details)
        #expect(!IslandNotice.cable(1).allowed(in: p))
        p.cableNotices = true
        #expect(IslandNotice.cable(1).allowed(in: p))
        p.show(.cables, at: .menu, true)
        p.show(.cables, at: .island, false)
        #expect(!IslandNotice.cable(1).allowed(in: p))
        #expect(p.menuColumns.contains(.single(.cables)))
        let bytes = try PreferencesFile(p).data()
        let file = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let payload = try #require(file["preferences"] as? [String: Any])
        let legacy = try #require(payload["plugins"] as? [Any])
        #expect(!legacy.contains { ($0 as? String) == "cables" })
        let restored = try PreferencesFile.decode(bytes)
        #expect(restored.gap == 5 && restored.cableNotices)
        #expect(restored.plugins[.cables] == p.plugins[.cables])
        p.setEnabled(.cables, false)
        #expect(p.action(.cables, at: .menu) == nil)
        #expect(!p.menuColumns.contains(.single(.cables)))
        #expect(p.action(.cables, at: .shortcuts) == nil)
        #expect(!p.activeMetrics.contains(.cables))
    }
}

extension CablePortTests {
    private func option(_ v: Int, _ a: Int) -> [String: Any] {
        ["Class": "IOPortFeaturePowerSourceOptionFixed", "Voltage (mV)": v,
         "Max Current (mA)": a, "Max Power (mW)": v * a / 1000]
    }

    @Test func displayWithPowerAndUSB2DoesNotRateTheCable() throws {
        var p = CablePort(id: 1, connected: true)
        let selected = option(20000, 4500)
        let profiles = [option(12000, 3000), selected, option(5000, 3000), option(15000, 3000), option(9000, 3000)]
        CablePorts.fillPower(&p, options: NSSet(array: profiles), winner: selected)
        p.usb2 = true
        p.usbMbps = CablePorts.usbSpeed(code: 2, usb2: p.usb2, usb3: false)
        p.display = true
        CablePorts.fillVideo(&p, lanes: 4, description: "8.1 Gbps (HBR3)")
        #expect(p.profiles.map(\.watts) == [15, 27, 36, 45, 90])
        #expect(p.selected?.watts == 90 && p.usbMbps == 480)
        #expect(p.displayMbps == 32400 && p.identity == nil)
        CablePorts.fillPower(&p, options: profiles, winner: option(20000, 5000))
        #expect(p.selected == nil && p.profiles.count == 5)
    }

    @Test func rejectMalformedProfilesAndUnknownLinks() {
        var inconsistent = option(20000, 3000)
        inconsistent["Max Power (mW)"] = 100000
        #expect(CablePorts.fixedProfile(inconsistent) == nil)
        inconsistent["Max Current (mA)"] = true
        #expect(CablePorts.fixedProfile(inconsistent) == nil)
        #expect(CablePorts.usbSpeed(code: 1, usb2: true, usb3: false) == 12)
        #expect(CablePorts.usbSpeed(code: 2, usb2: true, usb3: true) == nil)
        #expect(CablePorts.usbSpeed(code: 3, usb2: true, usb3: true) == 5000)
        #expect(CablePorts.usbSpeed(code: 4, usb2: false, usb3: true) == nil)
        #expect(CablePorts.usbSpeed(code: 0, usb2: true, usb3: false) == nil)
        #expect(CablePorts.identity(["VDOs": Array(repeating: Data([0, 0]), count: 4)]) == nil)
        #expect(CablePorts.identity(["VDOs": Array(repeating: Data(count: 4), count: 4), "VDO Count": 3]) == nil)
        var p = CablePort(id: 1, connected: true)
        p.display = true
        CablePorts.fillVideo(&p, lanes: 3, description: "8.1 Gbps (HBR3)")
        #expect(p.displayMbps == nil)
        CablePorts.fillVideo(&p, lanes: 4, description: "No Link")
        #expect(p.displayMbps == nil)
    }
}

extension CablePortTests {
    @Test func passiveIdentityAndDeviceAreDifferent() throws {
        let plug: UInt32 = 3 << 27 | 0x1111
        func decode(_ vdo: UInt32) -> CableIdentity? {
            CableIdentity.decode(sopPrime: [plug, 1, 2, 0x82000 | vdo])
        }
        #expect(CableIdentity.decode(sopPrime: []) == nil)
        #expect(CableIdentity.decode(sopPrime: [plug, 1, 2]) == nil)
        #expect(CableIdentity.decode(sopPrime: [0x6c001111, 1, 2, 0x19]) == nil)
        #expect(CableIdentity.decode(sopPrime: [4 << 27, 1, 2, 0x82042]) == nil)
        #expect(decode(0x20)?.milliwatts == 60000)
        #expect(decode(0x42)?.milliwatts == 100000)
        #expect(decode(0x20640)?.milliwatts == 240000)
        #expect(decode(0x20640)?.megabitsPerSecond == 480)
        #expect(decode(0x20643)?.megabitsPerSecond == 40000)
        #expect(decode(0x20040)?.milliwatts == nil)
        #expect(decode(0x20620)?.milliwatts == nil)
        #expect(decode(0x47)?.megabitsPerSecond == nil)
        #expect(decode(0x67) == nil)
        let bytes = [plug, 1, 2, 0xa2643].map { value in
            withUnsafeBytes(of: value.littleEndian) { Data($0) }
        }
        #expect(CablePorts.identity(["VDOs": bytes])?.milliwatts == 240000)
    }
}

extension CablePortTests {
    @Test func matchPhysicalPortBeforeSpeedAndNeverCarryVideoAcrossConnections() {
        var p = CablePort(id: 1, connected: true)
        p.usb2 = true
        #expect(CablePorts.portNumber(path: "IOService:/node/Port-USB-C@1") == 1)
        #expect(CablePorts.portNumber(path: "IOService:/node/Port-USB-C@11") == 11)
        #expect(CablePorts.portNumber(path: "IOService:/node/Port-HDMI@1") == nil)
        #expect(CablePorts.associatedSpeed(for: p, on: 2, codes: [2]) == nil)
        #expect(CablePorts.associatedSpeed(for: p, on: nil, codes: [2]) == nil)
        #expect(CablePorts.associatedSpeed(for: p, on: 1, codes: [2, 2]) == nil)
        #expect(CablePorts.associatedSpeed(for: p, on: 1, codes: [2]) == 480)
        p.display = true
        CablePorts.fillVideo(&p, lanes: 4, description: "8.1 Gbps (HBR3)")
        CablePorts.fillVideo(&p, lanes: 2, description: "No Link")
        #expect(p.displayMbps == nil)
    }
}

extension CablePortTests {
    @Test func partialOrContradictoryMarkerDoesNotManufactureRatings() {
        let plug: UInt32 = 3 << 27 | 0x1111
        #expect(CableIdentity.decode(sopPrime: [plug, 0, 0, 0x40]) == nil)
        #expect(CableIdentity.decode(sopPrime: [plug, 0, 0, 0x80040]) == nil)
        #expect(CableIdentity.decode(sopPrime: [plug, 0, 0, 0x92040]) == nil)
        #expect(CableIdentity.decode(sopPrime: [plug, 0, 0, 0x84040])?.milliwatts == 100000)
        #expect(CableIdentity.decode(sopPrime: [plug, 0, 0, 0x84040])?.megabitsPerSecond == 480)
        let records = [plug, 0, 0, 0x84040].map { n in withUnsafeBytes(of: n.littleEndian) { Data($0) } }
        #expect(CablePorts.identity(["VDOs": records, "Product Type": 4]) == nil)
        #expect(CablePorts.identity(["VDOs": records, "Product Type": 3, "VDO Count": 4])?.milliwatts == 100000)
    }
}

extension CablePortTests {
    @Test func noLastWriterWinsWhenPortReportsTwoPlugsOrPowerSources() {
        for order in [[3000, 4500], [4500, 3000]] {
            var p = CablePort(id: 1, connected: true)
            p.display = true
            var sources = CablePorts.Sources()
            for value in order {
                sources.record(.power)
                let profile = option(20000, value)
                CablePorts.fillPower(&p, options: [profile], winner: profile)
                sources.record(.video)
                CablePorts.fillVideo(&p, lanes: value == 3000 ? 2 : 4, description: "8.1 Gbps (HBR3)")
                sources.record(.marker)
                let vdo: UInt32 = value == 3000 ? 0x84020 : 0x84040
                p.identity = CableIdentity.decode(sopPrime: [0x18001111, 0, 0, vdo])
            }
            #expect(p.selected != nil && p.displayMbps != nil && p.identity != nil)
            sources.resolve(&p)
            #expect(p.selected == nil && p.profiles.isEmpty)
            #expect(p.identity == nil && p.displayMbps == nil && p.lanes == nil)
        }
        var p = CablePort(id: 2, connected: true)
        let options = [option(20000, 3000), option(20000, 5000)]
        CablePorts.fillPower(&p, options: options, winner: options[1])
        #expect(p.selected == nil && p.profiles.isEmpty)
    }
}

extension CablePortTests {
    @Test func requireMatchingAncestryForEntirePortBranch() {
        #expect(CablePorts.belongsToPort(1, parent: 1, type: "USB-C", builtIn: 1))
        #expect(CablePorts.belongsToPort(1, parent: 1, type: nil, builtIn: nil))
        #expect(!CablePorts.belongsToPort(1, parent: 2, type: "USB-C", builtIn: 1))
        #expect(!CablePorts.belongsToPort(1, parent: 1, type: "HDMI", builtIn: 1))
        #expect(!CablePorts.belongsToPort(1, parent: 1, type: "USB-C", builtIn: 2))
        #expect(!CablePorts.belongsToPort(1, parent: true, type: "USB-C", builtIn: nil))
        #expect(!CablePorts.belongsToPort(1, parent: nil, type: "USB-C", builtIn: nil))
    }
}

extension CablePortTests {
    @Test func singlePlugIsVisibleWithoutAnActiveDevice() {
        var port = CablePort(id: 2, connected: false)
        #expect(!port.detected)
        var sample = CablePorts.Sources()
        sample.contact = true
        sample.resolve(&port)
        #expect(port.detected && port.awaitingPeer)
        #expect(port.identity == nil && port.selected == nil && port.usbMbps == nil)
        var marked = CablePort(id: 3, connected: false)
        marked.identity = CableIdentity.decode(sopPrime: [0x18001111, 0, 0, 0x84040])
        #expect(marked.detected && marked.awaitingPeer)
        #expect(marked.identity?.milliwatts == 100000 && marked.identity?.megabitsPerSecond == 480)
        #expect(marked.selected == nil && marked.usbMbps == nil)
        var peer = CablePort(id: 2, connected: true)
        sample.partner = true
        sample.resolve(&peer)
        #expect(peer.detected && !peer.awaitingPeer)
        #expect(!CablePort(id: 2, connected: false).detected)
    }

    @Test func parallelUSBLanesKeepBothRatesInEitherOrder() {
        for fastFirst in [true, false] {
            var port = CablePort(id: 1, connected: true)
            var sample = CablePorts.Sources()
            for fast in [fastFirst, !fastFirst] {
                sample.recordUSB(fast: fast, description: fast ? "10 Gbps" : "480 Mbps (High Speed)")
            }
            sample.resolve(&port)
            #expect(port.usbMbps == 10000 && port.compatibilityMbps == 480)
            #expect(!port.awaitingPeer && port.identity == nil)
            #expect(!sample.permitsFallback(for: port))
        }
    }

    @Test func noDowngradeOrManufacturedLink() {
        var port = CablePort(id: 1, connected: true)
        var sample = CablePorts.Sources()
        sample.recordUSB(fast: false, description: "480 Mbps (High Speed)")
        sample.recordUSB(fast: true, description: "Unknown")
        sample.resolve(&port)
        #expect(port.usbMbps == nil && port.compatibilityMbps == 480)
        sample.recordUSB(fast: true, description: "10 Gbps")
        sample.resolve(&port)
        #expect(port.usbMbps == nil && !sample.permitsFallback(for: port))
        var detached = CablePort(id: 1, connected: false)
        sample.resolve(&detached)
        #expect(detached.usbMbps == nil && detached.compatibilityMbps == nil)
    }

    @Test func onlyRecognizedUSBLinkDescriptionsProduceNumbers() {
        for (text, speed) in [("5 Gbps", 5000), ("10 Gb/s", 10000), ("20 Gbps", 20000)] {
            #expect(CablePorts.linkMbps(text, fast: true) == Double(speed))
        }
        #expect(CablePorts.linkMbps("12 Mbps (Full Speed)", fast: false) == 12)
        #expect(CablePorts.linkMbps("1.5 Mbps (Low Speed)", fast: false) == 1.5)
        for invalid in ["10 GB/s", "Up to 10 Gbps", "10 Gbps max", "10.5 Gbps", "480 Mbps",
                        "0 Gbps", "30 Gbps", "10", "No Link", "5 Gbps (10 Gbps)"] {
            #expect(CablePorts.linkMbps(invalid, fast: true) == nil)
        }
        #expect(CablePorts.linkMbps("10 Gbps", fast: false) == nil)
    }
}

extension CablePortTests {
    @Test func staleMarkerAfterUnplugAndReconnect() throws {
        let old = try #require(CableIdentity.decode(sopPrime: [0x18001111, 0, 0, 0x84040]))
        var plug = CablePort(id: 2, connected: false)
        plug.identity = old
        var sources = CablePorts.Sources()
        sources.contact = true
        sources.resolve(&plug)
        #expect(plug.detected && plug.identity == old)
        sources.contact = false
        sources.resolve(&plug)
        #expect(!plug.detected && plug.identity == nil)
        sources.contact = true
        sources.resolve(&plug)
        #expect(plug.detected && plug.awaitingPeer && plug.identity == nil)
        plug.identity = CableIdentity.decode(sopPrime: [0x18001111, 0, 0, 0x84021])
        sources.resolve(&plug)
        #expect(plug.identity?.milliwatts == 60000 && plug.identity?.megabitsPerSecond == 5000)
    }
    @Test func conflictingRateLabelsAreNotEvidence() {
        #expect(CablePorts.linkMbps("480 Mbps (Low Speed)", fast: false) == nil)
        #expect(CablePorts.linkMbps("12 Mbps (High Speed)", fast: false) == nil)
        #expect(CablePorts.linkMbps("5 Gbps (SuperSpeedPlus)", fast: true) == nil)
        #expect(CablePorts.linkMbps("10 Gbps (SuperSpeed)", fast: true) == nil)
    }
}

extension CablePortTests {
    @Test func portLocationRequiresMatchingNativeTypeAndNumber() {
        let usb = Data([2,0,0,0])
        let one = Data([1,0,0,0])
        let two = Data([2,0,0,0])
        let magSafe = Data([17,0,0,0])
        let back = Data("left-back\0".utf8)
        #expect(CablePorts.location(for: 1, number: one, type: usb, value: back) == .leftBack)
        #expect(CablePorts.location(for: 2, number: two, type: usb, value: Data("left-front".utf8)) == .leftFront)
        #expect(CablePorts.location(for: 3, number: 3, type: 2, value: "right") == .right)
        #expect(CablePorts.location(for: 1, number: two, type: usb, value: back) == nil)
        #expect(CablePorts.location(for: 1, number: one, type: magSafe, value: back) == nil)
        #expect(CablePorts.location(for: 1, number: one, type: usb, value: "left\0right") == nil)
        #expect(CablePorts.location(for: 1, number: Data([1]), type: usb, value: back) == nil)
        #expect(CablePorts.location(for: 1, number: one, type: usb, value: "unknown") == nil)
    }
}

extension CablePortTests {
    @Test func validPassiveMarkerWithoutVendorIsNotAnActiveLink() throws {
        let words: [UInt32] = [0x1c600000, 0, 0, 0x000a2644]
        let bytes = words.map { value in withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        let marker = try #require(CablePorts.identity(["VDOs": bytes, "Product Type": 3, "Vendor ID": 0, "VDO Count": 4]))
        #expect(marker.milliwatts == 240000 && marker.megabitsPerSecond == 80000)
        #expect(CablePorts.identity(["VDOs": bytes, "Vendor ID": 10]) == nil)
        #expect(CableIdentity.decode(sopPrime: [0x1c600000, 0, 0, 0x40]) == nil)
        #expect(CableIdentity.decode(sopPrime: [0x1c600000, 0, 0, 0x82644]) == nil)
        #expect(CableIdentity.decode(sopPrime: [0x1c600000, 0, 0, 0xa2647]) == nil)
        var p = CablePort(id: 3, connected: true)
        p.identity = marker
        var sources = CablePorts.Sources()
        sources.recordUSB(fast: false, description: "480 Mbps (High Speed)")
        sources.resolve(&p)
        #expect(p.usbMbps == 480 && p.compatibilityMbps == nil)
        #expect(p.identity?.megabitsPerSecond == 80000 && p.selected == nil)
    }
}

extension CablePortTests {
    @Test func powerBudgetValidatesMilliampFields() throws {
        let device = try #require(CablePorts.USBDevice(vendor: 7, product: 9))
        func power(_ value: Any?, cap: Any? = nil) throws -> USBPowerAllocation? {
            var port = CablePort(id: 3, connected: true)
            port.usb2 = true
            port.usbMbps = 480
            var host = try #require(CablePorts.HostMatch(port: port, sources: .init(), target: device, isHost: true))
            host.record(device, on: 3, speedCode: 2, deviceClass: 0, allocation: value, capability: cap)
            host.apply(to: &port)
            return port.devicePower
        }
        for (mA, mW, label) in [(0, 0, "5 V × 0 A = 0 W"), (1, 5, "5 V × 0.001 A = 0.005 W"),
                               (900, 4500, "5 V × 0.9 A = 4.5 W"), (2400, 12000, "5 V × 2.4 A = 12 W"),
                               (5000, 25000, "5 V × 5 A = 25 W")] {
            let result = try #require(try power(mA, cap: mA))
            #expect(result.milliwatts == mW && result.summary == label)
        }
        #expect(try power(2400)?.milliamps == 2400)
        #expect(try power(nil, cap: 2400) == nil)
        #expect(try power(2400, cap: 900) == nil)
        let invalid: [Any] = [false, true, -1, 5001, Int.max, 1.25, Double.infinity, Double.nan,
                              "2400", NSNull(), NSDecimalNumber(string: "2400.000000000000000001")]
        for raw in invalid {
            #expect(try power(raw) == nil)
            #expect(try power(0, cap: raw) == nil)
        }
    }

    @Test func deviceBudgetRequiresOneDirectMatchOnTheActivePort() throws {
        let phone = try #require(CablePorts.USBDevice(vendor: 7, product: 9))
        let other = try #require(CablePorts.USBDevice(vendor: 7, product: 10))
        var p = CablePort(id: 3, connected: true)
        var sources = CablePorts.Sources()
        sources.recordUSB(fast: false, description: "480 Mbps (High Speed)")
        sources.resolve(&p)
        #expect(!sources.permitsFallback(for: p))
        p.identity = CableIdentity.decode(sopPrime: [0x18001111, 0, 0, 0x84040])
        p.selected = AdapterContract(millivolts: 20000, milliamps: 4500)
        var host = try #require(CablePorts.HostMatch(port: p, sources: sources, target: phone, isHost: true))
        host.record(phone, on: 2, speedCode: 2, deviceClass: 0, allocation: 900, capability: nil)
        host.record(other, on: 3, speedCode: 2, deviceClass: 0, allocation: 1000, capability: nil)
        host.apply(to: &p)
        #expect(p.devicePower == nil)
        host.record(phone, on: 3, speedCode: 2, deviceClass: 0, allocation: 2400, capability: 3000)
        host.apply(to: &p)
        #expect(p.devicePower?.milliwatts == 12000 && p.usbMbps == 480)
        #expect(p.selected?.watts == 90 && p.identity?.milliwatts == 100000)
        var unplugged = CablePort(id: 3, connected: false)
        host.apply(to: &unplugged)
        #expect(unplugged.devicePower == nil)
        host.record(phone, on: 3, speedCode: 2, deviceClass: 0, allocation: nil, capability: nil)
        host.apply(to: &p)
        #expect(p.devicePower == nil && p.usbMbps == 480)
        for kind: Int? in [nil, 9, -1, 256] {
            var hub = try #require(CablePorts.HostMatch(port: p, sources: sources, target: phone, isHost: true))
            hub.record(phone, on: 3, speedCode: 2, deviceClass: kind, allocation: 900, capability: nil)
            hub.apply(to: &p)
            #expect(p.devicePower == nil)
        }
        #expect(CablePorts.HostMatch(port: p, sources: sources, target: phone, isHost: false) == nil)
        #expect(CablePorts.HostMatch(port: p, sources: sources, target: nil, isHost: true) == nil)
        sources.contact = false
        #expect(CablePorts.HostMatch(port: p, sources: sources, target: phone, isHost: true) == nil)
        sources.contact = true
        sources.recordUSB(fast: false, description: "480 Mbps")
        #expect(CablePorts.HostMatch(port: p, sources: sources, target: phone, isHost: true) == nil)
    }

    @Test func deviceBudgetPreservesIndependentSpeedFallback() throws {
        var port = CablePort(id: 1, connected: true)
        var sources = CablePorts.Sources()
        let primary = try #require(CablePorts.USBDevice(vendor: 7, product: 9))
        let slow = try #require(CablePorts.USBDevice(vendor: 7, product: 11))
        sources.recordUSB(fast: true, description: nil)
        sources.recordUSB(fast: false, description: "480 Mbps")
        sources.resolve(&port)
        var host = try #require(CablePorts.HostMatch(port: port, sources: sources, target: primary, isHost: true))
        host.record(slow, on: 1, speedCode: 2, deviceClass: 0, allocation: 2400, capability: nil)
        host.record(primary, on: 1, speedCode: 3, deviceClass: 0, allocation: 900, capability: nil)
        host.apply(to: &port)
        #expect(port.usbMbps == 5000 && port.compatibilityMbps == 480)
        #expect(port.devicePower?.milliwatts == 4500)
        port.fabric = true
        #expect(CablePorts.HostMatch(port: port, sources: sources, target: primary, isHost: true) == nil)
    }
}

extension CablePortTests {
    @Test func conflictingDeviceSpeedCannotSupplyABudget() throws {
        let target = try #require(CablePorts.USBDevice(vendor: 7, product: 9))
        for (fast, rate, code, accepted): (Bool, Double, Int?, Bool) in [
            (false, 480, 3, false), (false, 480, 1, false), (false, 480, 2, true),
            (false, 480, nil, true), (true, 10000, 2, false), (true, 10000, 3, false),
            (true, 10000, 4, true), (true, 20000, 4, true), (true, 5000, 4, false)
        ] {
            var port = CablePort(id: 3, connected: true)
            port.usb2 = true
            port.usb3 = fast
            port.usbMbps = rate
            var host = try #require(CablePorts.HostMatch(port: port, sources: .init(), target: target, isHost: true))
            host.record(target, on: 3, speedCode: code, deviceClass: 0, allocation: 2400, capability: 2400)
            host.apply(to: &port)
            #expect((port.devicePower != nil) == accepted)
            #expect(port.usbMbps == rate)
        }
    }
}

extension CablePortTests {
    @Test func simultaneousPhonesKeepTheirOwnBudget() throws {
        let device = try #require(CablePorts.USBDevice(vendor: 7, product: 9))
        for reversed in [true, false] {
            for id in [2, 3] {
                var p = CablePort(id: id, connected: true)
                p.usb2 = true
                p.usbMbps = 480
                var host = try #require(CablePorts.HostMatch(port: p, sources: .init(), target: device, isHost: true))
                for source in (reversed ? [2, 3] : [3, 2]) {
                    host.record(device, on: source, speedCode: 2, deviceClass: 0, allocation: source == 2 ? 900 : 2400,
                                capability: nil, linkBits: 480_000_000)
                }
                host.apply(to: &p)
                #expect(p.devicePower?.milliamps == (id == 2 ? 900 : 2400))
                var mismatch = try #require(CablePorts.HostMatch(port: p, sources: .init(), target: device, isHost: true))
                mismatch.record(device, on: id, speedCode: nil, deviceClass: 0, allocation: 900, capability: nil, linkBits: 5_000_000_000)
                mismatch.apply(to: &p)
                #expect(p.devicePower == nil && p.usbMbps == 480)
            }
        }
        let stamp = CablePorts.Attachment(registryID: 42, changes: 15)
        #expect(stamp != CablePorts.Attachment(registryID: 20, changes: 15))
        #expect(stamp != CablePorts.Attachment(registryID: 42, changes: 16))
    }
}

extension CablePortTests {
    @Test func inconsistentHostFieldsCannotFillAnUnknownRateOrPower() throws {
        let device = try #require(CablePorts.USBDevice(vendor: 7, product: 9))
        for (code, bits) in [(3, 480_000_000), (4, 5_000_000_000), (3, 10_000_000_000)] {
            var port = CablePort(id: 2, connected: true)
            port.usb3 = true
            var host = try #require(CablePorts.HostMatch(port: port, sources: .init(), target: device, isHost: true))
            host.record(device, on: 2, speedCode: code, deviceClass: 0, allocation: 2400, capability: 2400, linkBits: bits)
            host.apply(to: &port)
            #expect(port.usbMbps == nil && port.devicePower == nil)
        }
    }
}
