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
