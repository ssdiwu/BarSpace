import Testing
import BarSpaceCore

@Suite("Cable specifications")
struct CableSpecificationTests {
    @Test func macBookPortsFollowTheExactModel() throws {
        let pro = try #require(MacPortSpecification.lookup("Mac17,9"))
        #expect(pro.article == 126318 && pro.count == 3)
        #expect(pro.technology(at: nil) == .tb5)
        #expect(MacPortSpecification.lookup("Mac17,2")?.technology(at: nil) == .tb4)
        #expect(MacPortSpecification.lookup("MacBookAir10,1")?.technology(at: nil) == .tb3USB4)
        #expect(MacPortSpecification.lookup("Mac15,3")?.count == 2)
        #expect(MacPortSpecification.lookup("Mac17,90") == nil)
        #expect(MacPortSpecification.lookup("") == nil)
    }

    @Test func mixedPortsDoNotUseRegistryOrder() throws {
        let neo = try #require(MacPortSpecification.lookup("Mac17,5"))
        #expect(neo.technology(at: "left-back") == .usb10)
        #expect(neo.technology(at: "left-front") == .usb2)
        #expect(neo.technology(at: "left") == nil)
        #expect(neo.technology(at: nil) == nil)
        let mini = try #require(MacPortSpecification.lookup("Mac16,11", chip: "Apple M4 Pro"))
        #expect(mini.technology(at: "front") == .usb10)
        #expect(mini.technology(at: "back") == .tb5)
        #expect(mini.technology(at: nil) == nil)
        #expect(mini.technology(at: "rear-unknown") == nil)
        #expect(MacPortSpecification.lookup("Mac16,11", chip: "Apple M3")?.technology(at: "back") == nil)
    }

    @Test func desktopLayoutsAndFallbacks() {
        for model in ["Mac16,10", "Mac16,11"] {
            #expect(MacPortSpecification.lookup(model)?.technology(at: "front") == .usb10)
            #expect(MacPortSpecification.lookup(model)?.technology(at: "back") == nil)
            #expect(MacPortSpecification.lookup(model, chip: "Apple M4")?.technology(at: "back") == .tb4)
        }
        #expect(MacPortSpecification.lookup("Mac16,9")?.technology(at: "front") == .usb10)
        #expect(MacPortSpecification.lookup("Mac15,14")?.technology(at: "front") == .tb5)
        #expect(MacPortSpecification.lookup("Mac15,5")?.technology(at: "back") == nil)
        #expect(MacPortSpecification.lookup("Mac16,3")?.technology(at: "back") == .tb4)
        #expect(MacPortSpecification.lookup("Mac14,8")?.count == 8)
    }

    @Test func contactAndVacantPortsIgnoreStaleLinkInformation() {
        for attached in [false, true] {
            let diagnosis = diagnoseUSBConnection(detected: attached, awaitingPeer: true,
                fabric: true, usb3: true, usb2: true, usbMbps: 480, display: true,
                lanes: 4, megabitsPerSecond: 480, host: .usb2)
            #expect(diagnosis == (attached ? .awaitingPeer : .notDetected))
        }
    }

    @Test func phoneAndDockNeverUseTheHostsPeakAsCurrentSpeed() {
        func assess(_ current: Double?, _ rating: Int?, fast: Bool = false, fabric: Bool = false,
                    lanes: Int? = nil, host: MacPortSpecification.Technology? = .tb5) -> USBConnectionDiagnosis {
            diagnoseUSBConnection(detected: true, awaitingPeer: false, fabric: fabric,
                usb3: fast, usb2: true, usbMbps: current, display: lanes != nil, lanes: lanes,
                megabitsPerSecond: rating, host: host)
        }
        #expect(assess(480, 80000) == .linkBelowRating)
        #expect(assess(480, 480) == .compareCable)
        #expect(assess(480, 480, host: .usb2) == .portLimited)
        #expect(assess(480, 80000, lanes: 4) == .fourLaneDPWithUSB2)
        #expect(assess(10000, 10000, fast: true) == .matchesRating)
        #expect(assess(10000, 480, fast: true) == .linkAboveRating)
        #expect(assess(10000, nil, fast: true) == .unknownCableRating)
        #expect(assess(10000, 80000, fast: true, host: .usb10) == .usb10Limit)
        #expect(assess(10000, 480, fast: true, host: .usb10) == .linkAboveRating)
        #expect(assess(10000, 10000, fast: true, host: .usb2) == .hostConflict)
        #expect(assess(20000, 80000, fast: true, host: .usb10) == .hostConflict)
        #expect(assess(nil, 80000, fabric: true, host: .usb10) == .hostConflict)
        #expect(assess(480, 480, fast: true) == .unknownLink)
        #expect(assess(nil, 80000, fast: true) == .unknownLink)
        #expect(assess(nil, 80000, fabric: true) == .fabricRateUnknown)
        #expect(assess(120000, 80000, fabric: true) == .fabricRateUnknown)
    }
}
