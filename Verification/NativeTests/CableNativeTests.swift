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
