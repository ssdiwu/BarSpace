import AppKit
import SwiftUI
import os
import Testing
import BarSpaceCore
import BarSpaceSystem

@Suite("USB-C native", .serialized)
@MainActor struct CableNativeTests {
    @Test func cancelClearsStateAndRejectsLateRead() async throws {
        let monitor = CableMonitor(observe: false) {
            [CablePort(id: 1, connected: true)]
        }
        var alerts = [IslandNotice]()
        monitor.configure(active: true) { alerts.append($0) }
        for _ in 0..<100 where monitor.loading { try await Task.sleep(for: .milliseconds(10)) }
        #expect(monitor.ports.map(\.id) == [1])
        #expect(alerts.isEmpty)
        monitor.refresh(settling: true)
        monitor.configure(active: false, notify: nil)
        try await Task.sleep(for: .milliseconds(450))
        #expect(!monitor.loading && !monitor.enabled && monitor.ports.isEmpty)
        #expect(alerts.isEmpty)
    }

    private func settle(_ monitor: CableMonitor) async throws {
        for _ in 0..<200 where monitor.loading { try await Task.sleep(for: .milliseconds(10)) }
        try #require(!monitor.loading)
    }

    @Test func subscriptionAndReopeningRefreshWithoutSpuriousAlerts() async throws {
        let source = OSAllocatedUnfairLock(initialState: [CablePort(id: 1, connected: true)])
        let monitor = CableMonitor(observe: false) {
            let rows = source.withLock { $0 }
            guard !rows.isEmpty else { throw CablePorts.Failure.unavailable }
            return rows
        }
        defer { monitor.configure(active: false, notify: nil) }
        var alerts = [IslandNotice]()
        let receive: (IslandNotice) -> Void = { alerts.append($0) }
        monitor.configure(active: true, notify: nil)
        try await settle(monitor)
        monitor.configure(active: true, notify: receive)
        try await settle(monitor)
        #expect(alerts.isEmpty)
        source.withLock { $0.append(CablePort(id: 2, connected: true)) }
        monitor.refresh()
        try await settle(monitor)
        #expect(alerts == [.cable(2)])
        source.withLock { $0[0].selected = AdapterContract(millivolts: 20000, milliamps: 5000) }
        monitor.configure(active: true, notify: receive, opening: true)
        try await settle(monitor)
        #expect(monitor.ports.first?.selected?.watts == 100)
        #expect(monitor.ports.last?.selected == nil)
        source.withLock { $0[1].selected = $0[0].selected }
        monitor.refresh()
        try await settle(monitor)
        #expect(monitor.ports.compactMap { $0.selected?.watts } == [100, 100])
        source.withLock { $0[0].selected = nil }
        monitor.refresh()
        try await settle(monitor)
        #expect(monitor.ports.first?.selected == nil && monitor.ports.last?.selected?.watts == 100)
        #expect(alerts == [.cable(2)])
        source.withLock { $0 = [] }
        monitor.refresh()
        try await settle(monitor)
        #expect(monitor.failed && monitor.ports.isEmpty)
    }

    @Test func oldReadCannotReplaceNewSession() async throws {
        let count = OSAllocatedUnfairLock(initialState: 0)
        let gate = DispatchSemaphore(value: 0)
        let monitor = CableMonitor(observe: false) {
            let n = count.withLock { $0 += 1; return $0 }
            if n == 1 { _ = gate.wait(timeout: .now() + 3) }
            return [CablePort(id: n, connected: true)]
        }
        defer { gate.signal(); monitor.configure(active: false, notify: nil) }
        monitor.configure(active: true, notify: nil)
        for _ in 0..<100 where count.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(10)) }
        try #require(count.withLock { $0 } == 1)
        monitor.configure(active: false, notify: nil)
        monitor.configure(active: true, notify: nil)
        try await settle(monitor)
        gate.signal()
        try await Task.sleep(for: .milliseconds(50))
        #expect(monitor.ports.map(\.id) == [2])
    }

    @Test func offscreenPortDetails() async throws {
        _ = NSApplication.shared
        var port = CablePort(id: 1, connected: true)
        port.selected = AdapterContract(millivolts: 20_000, milliamps: 4500)
        port.profiles = [try #require(port.selected)]
        port.usbMbps = 480
        port.usb2 = true
        port.display = true
        port.laneMbps = 8100
        port.lanes = 4
        for dark in [false, true] {
            let view = CableReport(port: port)
                .frame(width: 364).padding(18).background(Color(nsColor: .windowBackgroundColor))
            let host = NSHostingView(rootView: view)
            #expect(host.fittingSize.width <= 401 && host.fittingSize.height <= 400)
            _ = try await NativeLayoutTests().draw(view, as: dark ? "CableDark" : "CableLight",
                                                    size: CGSize(width: 400, height: 400), dark: dark)
        }
    }
}

extension CableNativeTests {
    @Test func singlePlugThenPartnerDoesNotNotifyTwice() async throws {
        let source = OSAllocatedUnfairLock(initialState: CablePort(id: 1, connected: false))
        let monitor = CableMonitor(observe: false) { [source.withLock { $0 }] }
        var alerts = [IslandNotice]()
        monitor.configure(active: true) { alerts.append($0) }
        defer { monitor.configure(active: false, notify: nil) }
        try await settle(monitor)
        #expect(alerts.isEmpty)
        let marker = try #require(CableIdentity.decode(sopPrime: [0x18001111, 0, 0, 0x84040]))
        source.withLock { $0.identity = marker }
        monitor.refreshIfIdle()
        try await settle(monitor)
        for _ in 0..<100 where monitor.ports.first?.identity == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(monitor.ports.first?.awaitingPeer == true)
        #expect(alerts == [.cable(1)])
        source.withLock {
            $0 = CablePort(id: 1, connected: true)
            $0.usb3 = true
            $0.usbMbps = 10000
        }
        monitor.refresh()
        try await settle(monitor)
        #expect(monitor.ports.first?.awaitingPeer == false)
        #expect(monitor.ports.first?.identity == nil && monitor.ports.first?.usbMbps == 10000)
        #expect(alerts == [.cable(1)])
        source.withLock { $0 = CablePort(id: 1, connected: false) }
        monitor.refresh()
        try await settle(monitor)
        let remaining = monitor.ports.filter(\.detected)
        #expect(remaining.isEmpty)
        monitor.configure(active: false, notify: nil)
        monitor.refreshIfIdle()
        #expect(monitor.ports.isEmpty && !monitor.loading)
    }

    @Test func phoneLinkAndCableRatingHaveIndependentLifetimes() async throws {
        let source = OSAllocatedUnfairLock(initialState: CablePort(id: 3, connected: false))
        let monitor = CableMonitor(observe: false) { [source.withLock { $0 }] }
        monitor.configure(active: true, notify: nil)
        defer { monitor.configure(active: false, notify: nil) }
        try await settle(monitor)
        let marker = try #require(CableIdentity.decode(sopPrime: [0x1c600000, 0, 0, 0xa2644]))
        source.withLock {
            $0 = CablePort(id: 3, connected: true)
            $0.identity = marker
            $0.usb2 = true
            $0.usbMbps = 480
        }
        monitor.refresh()
        try await settle(monitor)
        let connected = try #require(monitor.ports.first)
        #expect(connected.usbMbps == 480 && connected.selected == nil)
        let rating = CableReport(port: connected).capability
        #expect(rating == "USB4 Gen 4 · 80 Gb/s · 240 W")
        source.withLock {
            $0 = CablePort(id: 3, connected: false)
            $0.identity = marker
        }
        monitor.refresh()
        try await settle(monitor)
        let plug = try #require(monitor.ports.first)
        #expect(plug.awaitingPeer && plug.usbMbps == nil)
        #expect(CableReport(port: plug).capability == rating)
        source.withLock { $0 = CablePort(id: 3, connected: false) }
        monitor.refresh()
        try await settle(monitor)
        let vacant = try #require(monitor.ports.first)
        #expect(!vacant.detected && vacant.usbMbps == nil && vacant.identity == nil)
        #expect(CableReport(port: vacant).capability == L10n.text("Cable.unknown"))
    }

    @Test func offscreenDockAndSingleEndedCables() async throws {
        _ = NSApplication.shared
        var dock = CablePort(id: 1, connected: true)
        dock.selected = AdapterContract(millivolts: 20000, milliamps: 5000)
        dock.profiles = [try #require(dock.selected)]
        dock.usb3 = true
        dock.usb2 = true
        dock.usbMbps = 10000
        dock.compatibilityMbps = 480
        var contact = CablePort(id: 2, connected: true)
        var marked = CablePort(id: 3, connected: false)
        marked.identity = CableIdentity.decode(sopPrime: [0x18001111, 0, 0, 0x84040])
        dock.location = .leftBack
        contact.location = .leftFront
        marked.location = .right
        let ports = [marked, dock, contact]
        #expect(dock.positionLabel(in: ports) == L10n.text("Cable.leftFirst"))
        #expect(contact.positionLabel(in: ports) == L10n.text("Cable.leftSecond"))
        #expect(marked.positionLabel(in: ports) == L10n.text("Cable.rightOnly"))
        var duplicate = CablePort(id: 4, connected: true)
        duplicate.location = .leftBack
        #expect(dock.positionLabel(in: [dock, dock]) == nil)
        #expect(dock.positionLabel(in: ports + [duplicate]) == nil)
        #expect(dock.positionLabel(in: ports + [duplicate], compact: true) == nil)
        #expect(dock.positionLabel(in: ports, compact: true) == L10n.text("Cable.position.left-back"))
        let unlocated = CablePort(id: 5, connected: false)
        #expect(marked.positionLabel(in: ports + [unlocated]) == L10n.text("Cable.position.right"))
        #expect(marked.detected && marked.awaitingPeer && contact.awaitingPeer && !dock.awaitingPeer)
        var phone = CablePort(id: 3, connected: true)
        phone.location = .right
        phone.usb2 = true
        phone.usbMbps = 480
        phone.identity = CableIdentity.decode(sopPrime: [0x1c600000, 0, 0, 0xa2644])
        #expect(phone.identity?.vendorReported == false && phone.identity?.megabitsPerSecond == 80000)
        for dark in [false, true] {
            let phoneView = CableReport(port: phone, placement: phone.positionLabel(in: ports))
                .frame(width: 364).padding(18).background(Color(nsColor: .windowBackgroundColor))
            let phoneSize = NSHostingView(rootView: phoneView).fittingSize
            #expect(phoneSize.width <= 401 && phoneSize.height < 420)
            _ = try await NativeLayoutTests().draw(phoneView, as: dark ? "USB2Dark" : "USB2Light",
                                                    size: CGSize(width: 400, height: ceil(phoneSize.height)), dark: dark)
            let view = VStack(spacing: 12) {
                CableReport(port: dock, placement: dock.positionLabel(in: ports))
                CableReport(port: contact, placement: contact.positionLabel(in: ports))
                CableReport(port: marked, placement: marked.positionLabel(in: ports))
            }.frame(width: 364).padding(18).background(Color(nsColor: .windowBackgroundColor))
            let size = NSHostingView(rootView: view).fittingSize
            #expect(size.width <= 401 && size.height <= 680)
            _ = try await NativeLayoutTests().draw(view, as: dark ? "PortsDark" : "PortsLight",
                                                    size: CGSize(width: 400, height: ceil(size.height)), dark: dark)
        }
    }
}
