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
        let notebook = CableHost(identifier: "Mac17,9")
        #expect(dock.positionLabel(in: ports, host: notebook) == L10n.text("Cable.leftFirst"))
        #expect(contact.positionLabel(in: ports, host: notebook) == L10n.text("Cable.leftSecond"))
        #expect(marked.positionLabel(in: ports, host: notebook) == L10n.text("Cable.rightOnly"))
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
            let phoneView = CableReport(port: phone, placement: phone.positionLabel(in: ports, host: notebook))
                .frame(width: 364).padding(18).background(Color(nsColor: .windowBackgroundColor))
            let phoneSize = NSHostingView(rootView: phoneView).fittingSize
            #expect(phoneSize.width <= 401 && phoneSize.height < 420)
            _ = try await NativeLayoutTests().draw(phoneView, as: dark ? "USB2Dark" : "USB2Light",
                                                    size: CGSize(width: 400, height: ceil(phoneSize.height)), dark: dark)
            let view = VStack(spacing: 12) {
                CableReport(port: dock, placement: dock.positionLabel(in: ports, host: notebook))
                CableReport(port: contact, placement: contact.positionLabel(in: ports, host: notebook))
                CableReport(port: marked, placement: marked.positionLabel(in: ports, host: notebook))
            }.frame(width: 364).padding(18).background(Color(nsColor: .windowBackgroundColor))
            let size = NSHostingView(rootView: view).fittingSize
            #expect(size.width <= 401 && size.height <= 680)
            _ = try await NativeLayoutTests().draw(view, as: dark ? "PortsDark" : "PortsLight",
                                                    size: CGSize(width: 400, height: ceil(size.height)), dark: dark)
        }
    }
}

extension CableNativeTests {
    private func inspectionPorts() -> [CablePort] {
        var dock = CablePort(id: 1, connected: true)
        dock.location = .leftBack
        dock.usb3 = true
        dock.usb2 = true
        dock.usbMbps = 10000
        dock.compatibilityMbps = 480
        var phone = CablePort(id: 2, connected: true)
        phone.location = .leftFront
        phone.usb2 = true
        phone.usbMbps = 480
        phone.identity = CableIdentity.decode(sopPrime: [0x18001111, 0, 0, 0x84040])
        var idle = CablePort(id: 3, connected: false)
        idle.location = .right
        return [dock, phone, idle]
    }

    @Test func inspectionKeepsTheThreeSourcesSeparate() throws {
        let ports = inspectionPorts()
        #expect(ports[0].linkDescription == "USB 3 · 10 Gb/s")
        #expect(ports[0].ratingText == L10n.text("Cable.unknown"))
        #expect(ports[1].linkDescription == "USB 2 · 480 Mb/s")
        #expect(ports[1].ratingText == "480 Mb/s · 100 W")
        #expect(ports[1].advice(host: .tb5) == L10n.text("Cable.compareCable"))
        #expect(ports[1].advice(host: .usb2) == L10n.text("Cable.tryPort"))
        #expect(ports[2].linkDescription == L10n.text("Cable.idle"))
        let notebook = CableHost(identifier: "Mac17,9")
        #expect(ports[2].positionLabel(in: [ports[2]], host: notebook) == L10n.text("Cable.position.right"))
        var partial = ports[0]
        partial.location = .left
        #expect(partial.positionLabel(in: [partial], host: notebook) == L10n.text("Cable.position.left"))
        #expect(partial.positionLabel(in: [partial], host: CableHost(identifier: nil)) == L10n.text("Cable.position.left"))
        #expect(ports[0].positionLabel(in: Array(ports.prefix(2)), host: notebook) == L10n.text("Cable.position.left-back"))
        var noRate = ports[1]
        noRate.usbMbps = nil
        #expect(noRate.linkDescription == L10n.text("Cable.usb2Limit"))
        #expect(noRate.advice(host: .tb5) == L10n.text("Cable.noRateHelp"))
        var phone = ports[1]
        phone.identity = CableIdentity.decode(sopPrime: [0x1c600000, 0, 0, 0xa2644])
        #expect(phone.advice(host: .tb5) == L10n.text("Cable.compareDevice"))
        #expect(phone.linkDescription == "USB 2 · 480 Mb/s")
        phone.fabric = true
        #expect(phone.linkDescription == L10n.text("Cable.fabricUnknown"))
        let host = CableHost(identifier: "Mac17,9")
        #expect(host.reference?.host == "support.apple.com")
        #expect(host.reference?.lastPathComponent == "126318")
        #expect(host.reference?.query == nil)
        let unknown = CableHost(identifier: "Unlisted/123?extra")
        #expect(unknown.reference?.lastPathComponent == "109523" && unknown.reference?.query == nil)
        let neo = CableHost(identifier: "Mac17,5")
        let duplicated = CableSpecifications(host: neo, ports: [ports[0], ports[0]])
        #expect(duplicated.technology(for: ports[0]) == nil)
        let desktop = CableHost(identifier: "Mac16,9")
        #expect(ports[0].positionLabel(in: ports, host: desktop) == L10n.text("Cable.position.left-back"))
        #expect(ports[1].positionLabel(in: ports, host: desktop) == L10n.text("Cable.position.left-front"))
        var fronts = ports
        for i in fronts.indices { fronts[i].location = .front }
        #expect(CableSpecifications(host: desktop, ports: fronts).technology(for: fronts[0]) == nil)
        #expect(CableSpecifications(host: desktop, ports: Array(fronts.prefix(2))).technology(for: fronts[0]) == .usb10)
    }

    @Test func canPressInspectionLabelAndCollapseIt() async throws {
        _ = NSApplication.shared
        let bounds = CGRect(x: 0, y: 0, width: 364, height: 720)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        var opened = false
        let state = Binding(get: { opened }, set: { opened = $0 })
        func testView(_ ports: [CablePort]) -> some View {
            CableInspector(ports: ports, expanded: state)
                .environment(\.accessibilityEnabled, true)
        }
        let view = NSHostingView(rootView: testView(inspectionPorts()))
        view.sizingOptions = []
        window.contentView = view
        view.frame = bounds
        func control() async throws -> AnyObject {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(90))
            view.layoutSubtreeIfNeeded()
            let nodes = (view.accessibilityChildren() ?? []).map { $0 as AnyObject }
            return try #require(nodes.first { $0.accessibilityIdentifier?() == CableInspector.anchor })
        }
        let show = try await control()
        #expect(show.accessibilityRole?() == .button)
        #expect(show.accessibilityLabel?() == L10n.text("Cable.showSpecs"))
        _ = show.accessibilityPerformPress?()
        #expect(opened)
        view.rootView = testView([])
        let hide = try await control()
        #expect(hide.accessibilityLabel?() == L10n.text("Cable.hideSpecs"))
        _ = hide.accessibilityPerformPress?()
        #expect(!opened)
    }

    @Test func portInspectionFitsThePanel() async throws {
        _ = NSApplication.shared
        let ports = inspectionPorts()
        var front = ports[1]
        front.location = .front
        var rear = ports[0]
        rear.location = .back
        for (name, host, items) in [
            ("Mac", CableHost(identifier: "Mac17,9"), ports),
            ("Mini", CableHost(identifier: "Mac16,11", chip: "Apple M4 Pro"), [front, rear]),
            ("Neo", CableHost(identifier: "Mac17,5"), Array(ports.prefix(2))),
            ("Unknown", CableHost(identifier: nil), [ports[2]])
        ] {
            for dark in [false, true] {
                let view = CableSpecifications(host: host, ports: items).frame(width: 364)
                    .padding(18).background(Color(nsColor: .windowBackgroundColor))
                let size = NSHostingView(rootView: view).fittingSize
                #expect(size.width <= 401 && size.height < 700 && size.height > 90)
                _ = try await NativeLayoutTests().draw(view, as: "Inspect" + name + (dark ? "Dark" : "Light"),
                    size: CGSize(width: 400, height: ceil(size.height)), dark: dark)
            }
        }
    }
}

extension CableNativeTests {
    @Test func expandFromConstrainedDetailPanel() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = AppModel(sharing: SharingService(testing: true),
                             verificationStorage: PreferencesRepository(directory: directory))
        try #require(model.testing)
        defer { model.stop() }
        let size = PanelSize()
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 175)
        size.maximum = bounds.height
        let panel = PanelView(model: model, size: size, route: .detail(.cables), resize: { size.height = $0 })
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let view = NSHostingView(rootView: panel.environment(\.accessibilityEnabled, true))
        view.sizingOptions = []
        window.contentView = view
        view.frame = bounds
        func settle() async throws {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(160))
            view.layoutSubtreeIfNeeded()
        }
        func scroll(in node: NSView) -> NSScrollView? {
            if let found = node as? NSScrollView { return found }
            for child in node.subviews {
                if let found = scroll(in: child) { return found }
            }
            return nil
        }
        try await settle()
        let scroller = try #require(scroll(in: view))
        let document = try #require(scroller.documentView)
        let before = size.height
        document.scrollToVisible(CGRect(x: 0, y: document.bounds.maxY - 2, width: 1, height: 2))
        try await settle()
        let previousOffset = scroller.contentView.bounds.minY
        // NSScrollView can expose only its scrollbar to the offscreen
        // children query. Probe the visible text column in this window.
        func activate(_ label: String) {
            for y in stride(from: 8, through: Int(bounds.height) - 8, by: 5) {
                let point = window.convertPoint(toScreen: NSPoint(x: 76, y: y))
                let hit = view.accessibilityHitTest(point) as AnyObject?
                if hit?.accessibilityIdentifier?() == CableInspector.anchor {
                    #expect(hit?.accessibilityLabel?() == label)
                    _ = hit?.accessibilityPerformPress?()
                    return
                }
            }
            Issue.record("Disclosure was not hittable")
        }
        activate(L10n.text("Cable.showSpecs"))
        try await settle()
        #expect(size.height > before)
        #expect(scroller.contentView.bounds.minY > previousOffset)
        activate(L10n.text("Cable.hideSpecs"))
        try await settle()
        #expect(abs(size.height - before) <= 1)
        #expect(abs(scroller.contentView.bounds.minY - previousOffset) <= 1)
    }
}

extension CableNativeTests {
    @Test func resizableMenuPanelStaysUnderTheMenuOnRepeatedToggles() async throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.screens.first)
        let model = AppModel()
        try #require(model.testing)
        let controller = PanelController(model)
        defer { controller.close(); model.stop() }
        var sample = Readings()
        sample.battery.present = true
        sample.battery.plugged = true
        sample.battery.inputWatts = 24.5
        sample.battery.contract = AdapterContract(millivolts: 20000, milliamps: 5000)
        model.setBatteryPreview(sample, history: History())
        var ports = inspectionPorts()
        ports[0].selected = sample.battery.contract
        ports[0].profiles = [try #require(sample.battery.contract)]
        ports[1] = CablePort(id: 2, connected: false)
        ports[1].location = .leftFront
        model.cables.setPreview(ports)
        let origin = MenuAnchor(screen: screen, column: .init(x: screen.visibleFrame.midX,
            y: screen.visibleFrame.maxY + 2, width: 35, height: 22))
        let window = controller.prepare(.detail(.cables), anchor: origin)
        let standard = try #require(window.contentView as? NSHostingView<PanelView>)
        let view = NSHostingView(rootView: standard.rootView
            .environment(\.accessibilityEnabled, true)
            .background(Color(nsColor: .windowBackgroundColor)))
        view.sizingOptions = []
        view.frame = standard.frame
        window.contentView = view
        func settle() async throws {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(200))
            view.layoutSubtreeIfNeeded()
        }
        func scroll(in node: NSView) -> NSScrollView? {
            if let found = node as? NSScrollView { return found }
            for child in node.subviews {
                if let found = scroll(in: child) { return found }
            }
            return nil
        }
        try await settle()
        let scroller = try #require(scroll(in: view))
        let document = try #require(scroller.documentView)
        let before = window.frame
        let chrome = before.height - scroller.contentView.bounds.height
        #expect(chrome >= 90 && chrome <= 92)
        func check(_ stage: String, collapsed: Bool) throws {
            let viewport = scroller.contentView.bounds
            let height = document.frame.height
            print("PORT-PANEL", stage, "height", window.frame.height, "top", window.frame.maxY,
                  "clip", viewport.minY, viewport.height, "document", height, "host",view.frame)
            #expect(!window.isVisible)
            #expect(abs(window.frame.maxY - before.maxY) < 1.1)
            #expect(abs(view.frame.height - window.frame.height) < 1.1)
            #expect(abs(viewport.height + chrome - window.frame.height) < 1.1)
            #expect(viewport.minY >= -1 && viewport.minY <= max(0, height - viewport.height) + 1)
            #expect(abs(viewport.height - height) < 1.1 || height > viewport.height)
            let frame = scroller.convert(scroller.bounds, to: nil)
            #expect(frame.minY >= 38 && frame.minY <= 41)
            #expect(abs(window.frame.height - frame.maxY - 51) <= 1.1)
            if collapsed {
                #expect(abs(window.frame.height - before.height) <= 1)
                #expect(abs(viewport.minY) <= 1)
            }
            guard ["initial", "open1", "closed1", "closed5"].contains(stage) else { return }
            let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent(".build/NativeViews")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let bytes = try #require(image.representation(using: .png, properties: [:]))
            #expect(bytes.count > 1_000)
            try bytes.write(to: dir.appendingPathComponent("CablePanel-\(stage).png"), options: .atomic)
        }
        func press(_ label: String) throws {
            for y in stride(from: 10, through: Int(window.frame.height) - 5, by: 5) {
                let point = window.convertPoint(toScreen: NSPoint(x: 74, y: y))
                let hit = view.accessibilityHitTest(point) as AnyObject?
                if hit?.accessibilityIdentifier?() == CableInspector.anchor {
                    #expect(hit?.accessibilityLabel?() == label)
                    _ = hit?.accessibilityPerformPress?()
                    return
                }
            }
            Issue.record("Could not reach the disclosure from the visible menu panel.")
        }
        try check("initial", collapsed: true)
        for i in 1...5 {
            try press(L10n.text("Cable.showSpecs"))
            try await settle()
            try check("open\(i)", collapsed: false)
            #expect(window.frame.height <= 560)
            if i == 2 {
                // A fresh snapshot must not return the scroll position to the button.
                var next = ports
                next[0].usbMbps = 5000
                let savedY = scroller.contentView.bounds.minY
                model.cables.setPreview(next)
                try await settle()
                #expect(abs(scroller.contentView.bounds.minY - savedY) <= 1)
                model.cables.setPreview(ports)
                try await settle()
            }
            try press(L10n.text("Cable.hideSpecs"))
            try await settle()
            try check("closed\(i)", collapsed: true)
        }
    }
}

extension CableNativeTests {
    @Test func aLiveNeighborDoesNotHideSingleEndHelp() {
        let fixture = inspectionPorts()
        let signal = fixture[0], silent = fixture[2]
        var marked = silent
        marked.identity = CableIdentity.decode(sopPrime: [0x18001111, 0, 0, 0x84040])
        #expect(!silent.detected && silent.linkDescription == L10n.text("Cable.idle"))
        #expect(marked.detected && marked.awaitingPeer)
        for open in [false, true] {
            let state = Binding.constant(open)
            #expect(CableInspector(ports: [signal, silent], expanded: state).showsContactHint)
            let pair = CableHost(identifier: "MacBookAir10,1")
            #expect(!CableInspector(ports: [signal, marked], expanded: state, host: pair).showsContactHint)
            #expect(CableInspector(ports: [signal], expanded: state, host: pair).showsContactHint)
            #expect(!CableInspector(ports: [], expanded: state).showsContactHint)
            #expect(CableInspector(ports: [silent], expanded: state).showsContactHint == open)
        }
    }
}

extension CableNativeTests {
    /// Use the controller's actual hosting view, without forcing layout
    /// between the press and the subsequent frame/viewport observations.
    @Test func longCablePanelResizesOnDisconnectAndRestoresScroll() async throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        let screen = try #require(NSScreen.screens.first)
        let controller = PanelController(model)
        defer { controller.close(); model.stop() }
        var ports = inspectionPorts()
        ports[2] = CablePort(id: 3, connected: true)
        ports[2].location = .right
        ports[2].usb2 = true
        ports[2].usbMbps = 480
        ports[2].identity = CableIdentity.decode(sopPrime: [0x1c600000, 0, 0, 0xa2644])
        model.cables.setPreview(ports)
        let anchor = MenuAnchor(screen: screen, column: CGRect(x: screen.visibleFrame.midX,
            y: screen.visibleFrame.maxY + 2, width: 28, height: 22))
        let window = controller.prepare(.detail(.cables), anchor: anchor)
        let host = try #require(window.contentView as? NSHostingView<PanelView>)
        try await Task.sleep(for: .milliseconds(160))
        func scroll(_ view: NSView) -> NSScrollView? {
            if let target = view as? NSScrollView { return target }
            for child in view.subviews {
                if let target = scroll(child) { return target }
            }
            return nil
        }
        let scroller = try #require(scroll(host))
        let clip = scroller.contentView
        let doc = try #require(scroller.documentView)
        let top = window.frame.maxY
        func check(_ stage: String) {
            print("PORT-HOST", stage, "panel",window.frame.height,"top",window.frame.maxY,
                  "content",doc.frame.height, "viewport",clip.bounds.minY,clip.bounds.height)
            #expect(!window.isVisible && window.contentView === host)
            #expect(abs(window.frame.maxY - top) < 1.1 && window.frame.height <= 560)
            #expect(clip.bounds.minY >= -1 && clip.bounds.maxY <= doc.frame.height + 1)
            #expect(abs(clip.bounds.height + 91 - window.frame.height) <= 1.1)
        }
        func press() throws {
            let rect = scroller.convert(scroller.bounds, to: nil)
            for y in stride(from: Int(rect.minY) + 1, to: Int(rect.maxY), by: 4) {
                let point = window.convertPoint(toScreen: NSPoint(x: 76, y: y))
                let hit = host.accessibilityHitTest(point) as AnyObject?
                guard hit?.accessibilityIdentifier?() == CableInspector.anchor else { continue }
                print("PORT-PRESS", y, hit?.accessibilityLabel?() ?? "-")
                try #require(hit?.accessibilityPerformPress?() == true)
                return
            }
            Issue.record("No reachable disclosure in the original panel")
        }
        func bottom() {
            doc.scrollToVisible(CGRect(x: 0, y: doc.bounds.maxY - 2, width: 1, height: 2))
        }
        bottom()
        try await Task.sleep(for: .milliseconds(100))
        check("before")
        let saved = clip.bounds.minY
        #expect(saved > 0)
        try press()
        try await Task.sleep(for: .milliseconds(130))
        check("expanded")
        #expect(clip.bounds.minY > saved)
        try press()
        try await Task.sleep(for: .milliseconds(130))
        check("restored")
        #expect(abs(clip.bounds.minY - saved) <= 1)
        try press()
        try await Task.sleep(for: .milliseconds(130))
        bottom()
        var empty = CablePort(id: 2, connected: false)
        empty.location = .leftFront
        model.cables.setPreview([ports[0],empty])
        try await Task.sleep(for: .milliseconds(180))
        check("disconnected")
        bottom()
        try await Task.sleep(for: .milliseconds(80))
        try press()
        try await Task.sleep(for: .milliseconds(150))
        check("short")
        let legalOffset = min(saved, max(0, doc.frame.height - clip.bounds.height))
        #expect(abs(clip.bounds.minY - legalOffset) <= 1 && window.frame.height < 560)
        try press()
        _ = controller.prepare(.detail(.cpu), anchor: anchor)
        try await Task.sleep(for: .milliseconds(120))
        #expect(model.panel == .detail(.cpu))
        #expect(window.contentView !== host)
        _ = controller.prepare(.detail(.cables), anchor: anchor)
        try await Task.sleep(for: .milliseconds(140))
        let reopened = window.frame
        let replacement = try #require(window.contentView as? NSHostingView<PanelView>)
        #expect(replacement !== host)
        // Replay a measurement that arrived from the retired cable host
        // after the same route has been installed again.
        host.rootView.resize(119)
        try await Task.sleep(for: .milliseconds(100))
        #expect(window.frame == reopened)
        #expect(window.contentView === replacement)
    }
}

extension CableNativeTests {
    @Test func delayedDocumentAndViewportUpdatesCannotLeaveBlankSpace() async throws {
        final class Document: NSView { override var isFlipped: Bool { true } }
        _ = NSApplication.shared
        let rect = NSRect(x: 0, y: 0, width: 400, height: 484)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let scroll = NSScrollView(frame: rect)
        let document = Document(frame: rect)
        scroll.documentView = document
        window.contentView = scroll
        let marker = CableDisclosurePosition.Marker(frame: CGRect(x: 18, y: 410, width: 364, height: 28))
        document.addSubview(marker)
        marker.update(false)
        func settle() async throws { try await Task.sleep(for: .milliseconds(70)) }
        try await settle()
        let clip = scroll.contentView
        marker.update(true)
        try await settle()
        #expect(clip.bounds.minY == 0)
        document.setFrameSize(.init(width: 400, height: 824))
        try await settle()
        #expect(abs(clip.bounds.minY - 340) <= 1)
        window.setContentSize(.init(width: 400, height: 553))
        try await settle()
        #expect(clip.bounds.height == 553)
        #expect(abs(clip.bounds.minY - 271) <= 1)
        marker.update(false)
        // Collapse while the window still has the expanded height.
        document.setFrameSize(rect.size)
        try await settle()
        window.setContentSize(rect.size)
        try await settle()
        #expect(abs(clip.bounds.minY) <= 1)
        marker.update(true)
        marker.update(false)
        document.setFrameSize(.init(width: 400, height: 824))
        try await settle()
        #expect(abs(clip.bounds.minY) <= 1)
        // Both state changes can land before the next document layout.
        // A later device refresh must not resurrect the old reading position.
        clip.scroll(to: .init(x: 0, y: 171))
        scroll.reflectScrolledClipView(clip)
        #expect(clip.bounds.minY == 171)
        marker.update(true)
        marker.update(false)
        try await settle()
        clip.scroll(to: .init(x: 0, y: 40))
        scroll.reflectScrolledClipView(clip)
        document.setFrameSize(.init(width: 400, height: 900))
        try await settle()
        #expect(abs(clip.bounds.minY - 40) <= 1)

        // Viewport first, followed by a delayed change in document size.
        marker.update(true)
        window.setContentSize(.init(width: 400, height: 553))
        try await settle()
        #expect(abs(clip.bounds.minY - 40) <= 1)
        document.setFrameSize(.init(width: 400, height: 1190))
        try await settle()
        #expect(abs(clip.bounds.minY - 410) <= 1)
        marker.update(false)
        marker.update(true)
        try await settle()
        document.setFrameSize(.init(width: 400, height: 1140))
        try await settle()
        #expect(abs(clip.bounds.minY - 410) <= 1)
        marker.update(false)
        document.setFrameSize(.init(width: 400, height: 900))
        try await settle()
        #expect(abs(clip.bounds.minY - 40) <= 1)
        marker.removeFromSuperview()
        for early in [false, true] {
            let small = NSSize(width: 400, height: 300)
            window.setContentSize(small)
            document.setFrameSize(small)
            clip.scroll(to: .zero)
            let fresh = CableDisclosurePosition.Marker(frame: CGRect(x: 18, y: 260, width: 364, height: 28))
            document.addSubview(fresh)
            fresh.update(false)
            if !early { try await settle() }
            fresh.update(true)
            try await settle()
            window.setContentSize(.init(width: 400, height: 460))
            if !early { document.setFrameSize(.init(width: 400, height: 460)) }
            try await settle()
            #expect(clip.bounds.minY == 0)
            document.setFrameSize(.init(width: 400, height: 1000))
            try await settle()
            print("PORT-STAGED early", early, "offset", clip.bounds.minY)
            #expect(abs(clip.bounds.minY - 260) <= 1)
            fresh.update(false)
            document.setFrameSize(small)
            try await settle()
            fresh.update(true)
            document.setFrameSize(.init(width: 400, height: 460))
            try await settle()
            fresh.update(true, ports: [CablePort(id: 2, connected: true)])
            document.setFrameSize(.init(width: 400, height: 1000))
            try await settle()
            #expect(clip.bounds.minY == 0)
            fresh.removeFromSuperview()
        }
        #expect(!window.isVisible)
        print("PORT-DELAYED frame sequence complete", clip.bounds)
    }
}

extension CableNativeTests {
    @Test func allocationDoesNotFollowCableOrPreviousDevice() async throws {
        var connected = inspectionPorts()[1]
        let allowance: USBPowerAllocation = try #require(USBPowerAllocation(milliamps: 2400))
        connected.devicePower = allowance
        let source = OSAllocatedUnfairLock(initialState: connected)
        let monitor = CableMonitor(observe: false) { [source.withLock { $0 }] }
        monitor.configure(active: true, notify: nil)
        defer { monitor.configure(active: false, notify: nil) }
        try await settle(monitor)
        let original = try #require(monitor.ports.first)
        #expect(original.devicePower?.summary == "5 V × 2.4 A = 12 W")
        #expect(original.ratingText == "480 Mb/s · 100 W" && original.selected == nil)
        source.withLock { $0.devicePower = nil }
        monitor.refresh()
        try await settle(monitor)
        let refreshed = try #require(monitor.ports.first)
        #expect(refreshed.devicePower == nil && refreshed.ratingText == original.ratingText)
        source.withLock {
            $0 = CablePort(id: 3, connected: true)
            $0.usb2 = true
            $0.usbMbps = 480
            $0.devicePower = USBPowerAllocation(milliamps: 2400)
        }
        monitor.refresh()
        try await settle(monitor)
        let moved = try #require(monitor.ports.first)
        #expect(moved.id == 3 && moved.ratingText == L10n.text("Cable.unknown"))
        #expect(moved.devicePower?.milliwatts == 12000 && moved.usbMbps == 480)
        source.withLock { $0 = CablePort(id: 3, connected: false) }
        monitor.refresh()
        try await settle(monitor)
        #expect(monitor.ports.first?.devicePower == nil)
        monitor.configure(active: false, notify: nil)
        #expect(monitor.ports.isEmpty)
    }

    @Test func allocationAndRatingAreSeparateInCardAndSpecifications() async throws {
        _ = NSApplication.shared
        var marked = inspectionPorts()[1]
        let allowance: USBPowerAllocation = try #require(USBPowerAllocation(milliamps: 2400))
        marked.devicePower = allowance
        var phone = CablePort(id: 3, connected: true)
        phone.location = .right
        phone.usb2 = true
        phone.usbMbps = 480
        phone.devicePower = marked.devicePower
        var both = marked
        let contract: AdapterContract = try #require(AdapterContract(millivolts: 20000, milliamps: 4500))
        both.selected = contract
        let notebook = CableHost(identifier: "Mac17,9")
        for (name, port) in [("Rated", marked), ("Unknown", phone), ("Both", both)] {
            let card = CableReport(port: port, placement: port.positionLabel(in: [port], compact: true))
            let report = CableSpecifications(host: notebook, ports: [port])
            for (suffix, body) in [("Card", AnyView(card)), ("Detail", AnyView(report))] {
                let view = body.frame(width: 364).padding(18)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.accessibilityEnabled, true)
                let host = NSHostingView(rootView: view)
                let size = host.fittingSize
                #expect(size.width <= 401 && size.height < 540 && size.height > 100)
                let bounds = CGRect(x: 0, y: 0, width: 400, height: ceil(size.height))
                let window = NSWindow(contentRect: bounds, styleMask: .borderless,
                                      backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                defer { window.contentView = nil; window.close() }
                host.sizingOptions = []
                window.contentView = host
                host.frame = bounds
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(60))
                func nodes(_ node: AnyObject, depth: Int = 0) -> [AnyObject] {
                    guard depth < 12 else { return [] }
                    return [node] + (node.accessibilityChildren?() ?? [])
                        .flatMap { nodes($0 as AnyObject, depth: depth + 1) }
                }
                let label = L10n.text("Cable.allocation") + " 5 V × 2.4 A = 12 W"
                let rows = nodes(host).filter { $0.accessibilityLabel?() == label }
                #expect(rows.count == 1)
                #expect(!window.isVisible)
                for dark in [false, true] {
                    _ = try await NativeLayoutTests().draw(view, as: "Allocation" + name + suffix + (dark ? "Dark" : "Light"),
                                                            size: bounds.size, dark: dark)
                }
            }
        }
    }
}
