import AppKit
import SwiftUI
import Testing
import BarSpaceCore

@Suite("原生电池详情交互", .serialized)
@MainActor struct NativeBatteryTests {
    enum Input: CaseIterable, Sendable {
        case click, drag, interruptedDrag, arrows, escape, focusLoss, focusTransfer, dragFocusTransfer, accessibility, navigation
    }

    @MainActor private final class Navigation: AppActions {
        var routes: [PanelRoute] = []
        var closes = 0
        func showPanel(_ route: PanelRoute) { routes.append(route) }
        func hidePanel() { closes += 1 }
        func openSettings() { Issue.record("不应打开设置") }
        func showPermissionDrag(_ destination: String) { Issue.record("不应请求权限") }
        func startWipe(_ duration: WipeDuration) { Issue.record("不应启动擦拭") }
        func returnToPanel(_ route: PanelRoute) { Issue.record("不应从设置返回") }
        func showPreview(_ route: PanelRoute, from anchor: MenuAnchor) { Issue.record("不应打开预览") }
        func movePreview(_ route: PanelRoute, to anchor: MenuAnchor) {}
        func didSample() { Issue.record("不应启动采样") }
        func changedPreferences(from previous: Preferences) { Issue.record("不应更改偏好") }
        func notice(_ info: IslandNotice) {}
    }

    private func withPanel(_ body: (NSPanel, Navigation, () -> [[Int]]) throws -> Void) throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        let controller = PanelController(model)
        defer { controller.close(); model.stop() }
        let navigation = Navigation()
        model.actions = navigation
        var submissions: [[Int]] = []
        model.onChargeSubmission = { submissions.append([$0, $1]) }

        var sample = Readings()
        sample.battery.present = true
        sample.battery.state = .onBattery
        sample.battery.charge = .init(value: 95, supported: [80, 85, 90, 95, 100])
        model.setBatteryPreview(sample, history: History())
        let screen = try #require(NSScreen.screens.first)
        let area = screen.visibleFrame
        let anchor = MenuAnchor(screen: screen, column: .init(x: area.midX, y: area.maxY, width: 24, height: 1))
        let panel = controller.prepare(.detail(.battery), anchor: anchor)
        panel.contentView?.layoutSubtreeIfNeeded()
        try #require(!panel.isVisible && !panel.isKeyWindow && model.panel == .detail(.battery))
        try #require(submissions.isEmpty && model.readings.battery.charge.writable)
        try body(panel, navigation, { submissions })
        #expect(model.readings.battery == sample.battery)
        #expect(!model.busyCharging && model.chargeError == nil && model.readings.unavailable[.battery] == nil)
        #expect(!panel.isVisible && !panel.isKeyWindow)
    }

    @Test
    @available(macOS 26, *)
    func powerInputAccessibilityFollowsEachRefresh() throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let battery = NativeBatteryView(model: model)
        @MainActor func refresh(_ reading: Readings) throws -> [NSAccessibilityElement] {
            model.setBatteryPreview(reading, history: History())
            try #require(battery.refresh())
            return try #require(battery.accessibilityChildren() as? [NSAccessibilityElement])
        }
        var r = Readings()
        r.battery.present = true
        r.battery.plugged = true
        r.battery.state = .charging
        r.battery.charge = .init(value: 95, supported: [80, 85, 90, 95, 100])
        r.battery.inputWatts = 66.43
        r.battery.contract = AdapterContract(millivolts: 20000, milliamps: 3500)
        r[.watts] = 9.2
        let first = try #require(PowerInputDisplay(r.battery))
        let initial = try refresh(r)
        #expect(initial.contains { $0.accessibilityLabel() == first.spoken })
        r.battery.contract = nil
        r.battery.inputWatts = 0
        let zero = try #require(PowerInputDisplay(r.battery))
        let updated = try refresh(r)
        let node = try #require(updated.first { $0.accessibilityLabel() == zero.spoken })
        #expect(node.accessibilityValue() == nil)
        #expect(!updated.contains { $0.accessibilityLabel() == first.spoken })
        r.battery.state = .onBattery
        r.battery.plugged = false
        r.battery.inputWatts = nil
        let unplugged = try refresh(r)
        #expect(!unplugged.contains { $0.accessibilityLabel() == zero.spoken })
        #expect(unplugged.contains { $0.accessibilityLabel() == L10n.text("UI.battery.timeLeft") })
    }

    @Test
    @available(macOS 26, *)
    func fullPowerLabelsKeepTheActualNegativeReading() throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let view = NativeBatteryView(model: model)
        var trend = MenuChargeTrend()
        var sample = Readings()
        sample.battery.present = true
        sample.battery.plugged = true
        sample.battery.state = .drawingWhileConnected
        sample.battery.charge = .init(value: 100, supported: [80, 85, 90, 95, 100])
        sample.battery.inputWatts = 76.1
        sample.battery.loadWatts = 80.1
        sample.battery.contract = AdapterContract(millivolts: 20000, milliamps: 4500)
        sample[.watts] = -1.9
        let expected: [Supply] = [.charged, .powered, .drawingWhileConnected]
        for (i, level) in [100.0, 99, 98].enumerated() {
            sample[.level] = level
            trend.apply(to: &sample, charging: false, at: Double(i))
            model.setBatteryPreview(sample, history: History())
            try #require(view.refresh())
            let nodes = try #require(view.accessibilityChildren() as? [NSAccessibilityElement])
            let status = nodes.first { $0.accessibilityLabel() == L10n.text("UI.battery.supply") }
            let power = nodes.first { $0.accessibilityLabel() == L10n.text("UI.battery.power") }
            #expect(status?.accessibilityValue() as? String == expected[i].title)
            #expect(power?.accessibilityValue() as? String == sample.string(.watts))
            #expect(sample[.watts] == -1.9)
        }
    }

    @Test(.enabled("减少透明度时沿用原面板") {
        await MainActor.run { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    })
    @available(macOS 26, *)
    func reducedTransparencyFallback() throws {
        try withPanel { panel, _, submissions in
            #expect(panel.contentView is NSHostingView<PanelView>)
            #expect(submissions().isEmpty)
        }
    }

    @Test(.enabled("原生详情要求未开启减少透明度") {
        await MainActor.run { !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    }, arguments: Input.allCases)
    @available(macOS 26, *)
    func interaction(_ input: Input) throws {
        try withPanel { panel, navigation, submissions in
            let root = try #require(panel.contentView as? NativeBatteryRoot)
            let view: NativeBatteryView = root.battery
            try #require(view.window === panel)
            let elements = try #require(view.accessibilityChildren() as? [NSAccessibilityElement])
            let limits = elements.filter { $0.accessibilityIdentifier() == "BarSpace.ChargeLimit" }
            try #require(limits.count == 1)
            let slider = limits[0]
            try #require(slider.accessibilityRole() == .slider)
            #expect(slider.accessibilityLabel()?.isEmpty == false)
            #expect(slider.accessibilityValue() as? String == "95%")

            @MainActor func mouse(_ type: NSEvent.EventType, _ fraction: CGFloat) throws {
                let rect = panel.convertFromScreen(slider.accessibilityFrame())
                try #require(!rect.isEmpty)
                let point = CGPoint(x: rect.minX + fraction * rect.width, y: rect.midY)
                let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                switch type {
                case .leftMouseDown:
                    try #require(root.hitTest(point) === view)
                    view.mouseDown(with: event)
                case .leftMouseDragged: view.mouseDragged(with: event)
                case .leftMouseUp: view.mouseUp(with: event)
                default: Issue.record("非预期指针事件")
                }
            }

            @MainActor func key(_ type: NSEvent.EventType, _ code: UInt16, repeatKey: Bool = false) throws {
                try #require(panel.firstResponder === view)
                let text = code == 123 ? "\u{F702}" : code == 125 ? "\u{F701}" : "\u{1B}"
                let event = try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: repeatKey, keyCode: code))
                if type == .keyDown { view.keyDown(with: event) } else { view.keyUp(with: event) }
            }

            switch input {
            case .click:
                try mouse(.leftMouseDown, 0.7)
                try mouse(.leftMouseUp, 0.7)
                try mouse(.leftMouseDown, 0.5)
                #expect(submissions().isEmpty)
                try mouse(.leftMouseUp, 0.5)
                #expect(submissions() == [[90, 95]])
            case .drag, .interruptedDrag:
                try mouse(.leftMouseDown, 0.9)
                try mouse(.leftMouseDragged, 0.1)
                #expect(slider.accessibilityValue() as? String == "80%")
                #expect(submissions().isEmpty)
                if input == .interruptedDrag {
                    NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: panel)
                }
                try mouse(.leftMouseUp, 0.1)
                try mouse(.leftMouseUp, 0.1)
                #expect(submissions() == (input == .drag ? [[80, 95]] : []))
                #expect(slider.accessibilityValue() as? String == "95%")
            case .arrows, .escape:
                slider.setAccessibilityFocused(true)
                try key(.keyDown, 123)
                #expect(slider.accessibilityValue() as? String == "90%")
                if input == .escape {
                    try key(.keyDown, 53)
                    try key(.keyDown, 123, repeatKey: true)
                    try key(.keyUp, 123)
                    #expect(submissions().isEmpty && navigation.closes == 0)
                } else {
                    try key(.keyDown, 123, repeatKey: true)
                    try key(.keyDown, 125)
                    try key(.keyUp, 123)
                    #expect(submissions().isEmpty)
                    try key(.keyUp, 125)
                    #expect(submissions() == [[80, 95]])
                }
                #expect(slider.accessibilityValue() as? String == "95%")
            case .focusLoss, .focusTransfer, .dragFocusTransfer:
                let button = try #require(elements.first { $0.accessibilityRole() == .button })
                slider.setAccessibilityFocused(true)
                if input == .dragFocusTransfer {
                    try mouse(.leftMouseDown, 0.7)
                    try mouse(.leftMouseDragged, 0.5)
                } else {
                    try key(.keyDown, 123)
                }
                #expect(slider.accessibilityValue() as? String == "90%")
                if input == .focusLoss { slider.setAccessibilityFocused(false) }
                else { button.setAccessibilityFocused(true) }
                #expect(slider.accessibilityValue() as? String == "95%")
                if input == .dragFocusTransfer { try mouse(.leftMouseUp, 0.5) }
                else { try key(.keyUp, 123) }
                #expect(submissions().isEmpty)
                slider.setAccessibilityFocused(true)
                try key(.keyDown, 123)
                try key(.keyUp, 123)
                #expect(submissions() == [[90, 95]])
            case .accessibility:
                #expect(slider.accessibilityPerformIncrement())
                #expect(submissions() == [[100, 95]])
                #expect(slider.accessibilityPerformDecrement())
                #expect(submissions() == [[100, 95], [90, 95]])
            case .navigation:
                let buttons = elements.filter { $0.accessibilityRole() == .button }
                let back = try #require(buttons.first { $0.accessibilityLabel() == L10n.text("UI.panel.back") })
                let close = try #require(buttons.first { $0.accessibilityLabel() == L10n.text("UI.panel.close") })
                #expect(back.accessibilityPerformPress())
                #expect(navigation.routes == [.overview] && navigation.closes == 0)
                #expect(close.accessibilityPerformPress())
                #expect(navigation.closes == 1 && submissions().isEmpty)
            }
        }
    }

    @Test(.enabled("功率图例以完整单位显示并复用最近的图像") {
        await MainActor.run { !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    })
    @available(macOS 26, *)
    func powerLegend() throws {
        let model = AppModel()
        try #require(model.testing)
        let controller = PanelController(model)
        defer { controller.close(); model.stop() }
        let screen = try #require(NSScreen.screens.first)
        let area = screen.visibleFrame
        let anchor = MenuAnchor(screen: screen, column: .init(x: area.midX, y: area.maxY, width: 24, height: 1))
        var readings = Readings()
        readings.battery.present = true
        readings.battery.state = .onBattery
        readings.battery.charge = .init(value: 95, supported: [80, 85, 90, 95, 100])
        var history = History()
        for second in 0...60 {
            readings[.watts] = second == 30 ? 10 : 3
            history.add(readings, at: Double(second), enabled: [.battery])
        }
        model.setBatteryPreview(readings, history: history)
        let panel = controller.prepare(.detail(.battery), anchor: anchor)
        let root = try #require(panel.contentView as? NativeBatteryRoot)
        let view = root.battery
        @MainActor func select(_ x: CGFloat) throws -> CGImage {
            let event = try #require(NSEvent.mouseEvent(with: .mouseMoved,
                location: view.convert(NSPoint(x: x, y: 350), to: nil), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
            view.mouseMoved(with: event)
            view.updateLayer()
            let layers = try #require(view.layer?.sublayers)
            try #require(layers.count >= 6)
            let image = try #require(layers[3].contents)
            try #require(CFGetTypeID(image as CFTypeRef) == CGImage.typeID)
            return image as! CGImage
        }
        // The last 9 pt of the right-aligned label contain a full-height W.
        // A truncated line ends with low dots instead.
        func unitHeight(_ image: CGImage) throws -> CGFloat {
            let data = try #require(image.dataProvider?.data)
            let bytes = try #require(CFDataGetBytePtr(data))
            try #require(image.bitsPerPixel == 32 && image.bytesPerRow >= 4 * image.width)
            let scale = CGFloat(image.height) / 23
            let start = max(0, image.width - Int(9 * scale))
            let rows = (0..<image.height).filter { row in
                (start..<image.width).contains { bytes[row * image.bytesPerRow + $0 * 4 + 3] > 40 }
            }
            return CGFloat(rows.count) / scale
        }
        let latest = try select(10)
        let point = try select(223)
        #expect(PowerAxis.reading(10) == "+10.0 W")
        #expect(try unitHeight(point) >= 6)
        #expect(point !== latest)
        let back = try select(10)
        #expect(back === latest)
        let again = try select(223)
        #expect(again === point)
        view.invalidateAppearance()
        let renewed = try select(223)
        #expect(renewed !== point)
        #expect(try unitHeight(renewed) >= 6)

        let idle = try select(10)
        try #require(view.refresh())
        let stillIdle = try select(10)
        #expect(stillIdle === idle)
        let reentered = try select(223)
        #expect(reentered !== renewed)

        // Two adjacent timestamps share a wattage but must not share a time label.
        let earlier = try select(100)
        let later = try select(120)
        #expect(earlier !== later)
        @MainActor func replaceSelection(_ watts: Double?) throws -> CGImage {
            var series = History()
            for second in 0...60 {
                readings[.watts] = second == 30 ? watts : 3
                series.add(readings, at: Double(second), enabled: [.battery])
            }
            model.setBatteryPreview(readings, history: series)
            try #require(view.refresh())
            return try select(223)
        }
        let negative = try replaceSelection(-13.091)
        #expect(try unitHeight(negative) >= 6)
        let rounded = try replaceSelection(-13.1)
        #expect(rounded === negative)
        let zero = try replaceSelection(0)
        #expect(try unitHeight(zero) >= 6)
        #expect(zero !== negative)
        let subprecision = try replaceSelection(-0.01)
        #expect(subprecision === zero)
        let layers = try #require(view.layer?.sublayers)
        try #require(layers.count >= 6)
        #expect(!layers[5].isHidden)
        let missing = try replaceSelection(nil)
        #expect(missing !== zero)
        #expect(!layers[4].isHidden && layers[5].isHidden)
        let restored = try replaceSelection(0)
        #expect(restored === zero && !layers[5].isHidden)
    }

    @MainActor private final class HoverWindow: NSPanel {
        var simulatedPoint = NSPoint.zero
        override var mouseLocationOutsideOfEventStream: NSPoint { simulatedPoint }
    }

    @available(macOS 26, *)
    @Test func hoverAfterReflow() throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let panel = HoverWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 600),
                                styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        defer { panel.close() }
        let view = NativeBatteryView(model: model)
        panel.contentView?.addSubview(view)
        var r = Readings()
        r.battery.present = true
        r.battery.state = .onBattery
        r.battery.charge = .init(value: 95, supported: [80, 90, 95, 100])
        model.setBatteryPreview(r, history: History())
        try #require(view.refresh())
        view.updateLayer()
        let layers = try #require(view.layer?.sublayers)
        try #require(layers.count >= 6)
        let entry = view.convert(NSPoint(x: 250, y: 484), to: nil)
        let e = try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: entry, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        view.mouseEntered(with: e)
        #expect(!layers[2].isHidden)
        // The user moved inside the button. No further movement events
        // arrive there. Its old lower edge will overlap the new upper edge.
        panel.simulatedPoint = view.convert(NSPoint(x: 250, y: 470), to: nil)
        r.battery.state = .unknown
        model.setBatteryPreview(r, history: History())
        try #require(view.refresh())
        view.updateLayer()
        #expect(layers[2].isHidden)
        #expect(!panel.isVisible)
    }

    @Test(.enabled("自适应尺寸与绘制需要原生玻璃") {
        await MainActor.run { !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    })
    @available(macOS 26, *)
    func liveUpdatesAndGeometry() async throws {
        let model = AppModel()
        try #require(model.testing)
        let controller = PanelController(model)
        defer { controller.close(); model.stop() }
        let screen = try #require(NSScreen.screens.first)
        let area = screen.visibleFrame
        let anchor = MenuAnchor(screen: screen, column: CGRect(x: area.midX, y: area.maxY, width: 24, height: 1))
        var r = Readings()
        r.battery.present = true
        r.battery.state = .onBattery
        r.battery.charge = .init(value: 95, supported: [80,85,90,95,100])
        var history = History()
        for i in 0...60 {
            r[.watts] = Double(i % 5) + 1
            history.add(r, at: Double(i), enabled: [.battery])
        }
        model.setBatteryPreview(r, history: history)
        let window = controller.prepare(.detail(.battery), anchor: anchor)
        let root = try #require(window.contentView as? NativeBatteryRoot)
        let battery = root.battery
        let start = window.frame
        let nodes = try #require(battery.accessibilityChildren() as? [NSAccessibilityElement])
        let slider = try #require(nodes.first { $0.accessibilityRole() == .slider })
        let actual = try #require(battery.layer)
        let thumb = NSPoint(x: 220,y: 360)
        @MainActor func move(_ point: NSPoint) throws {
            let event = try #require(NSEvent.mouseEvent(with: .mouseMoved,
                 location: battery.convert(point, to: nil), modifierFlags: [],
                 timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                 context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
            battery.mouseMoved(with: event)
            battery.updateLayer()
        }
        @MainActor func images() throws -> (AnyObject, AnyObject, AnyObject) {
            battery.updateLayer()
            let layers = try #require(actual.sublayers)
            try #require(layers.count >= 4)
            return (try #require(actual.contents) as AnyObject, try #require(layers[1].contents) as AnyObject,
                    try #require(layers[3].contents) as AnyObject)
        }
        @MainActor func checkAreas(_ offset: CGFloat) throws -> [NSTrackingArea] {
            battery.updateTrackingAreas()
            let owned = battery.trackingAreas.filter { $0.owner === battery }
            let moves = owned.filter { $0.options.contains(.mouseMoved) }
            try #require(moves.count == 1)
            let chart = moves[0]
            #expect(!chart.options.contains(.inVisibleRect))
            #expect(chart.rect == NSRect(x: 67.5, y: 303 + offset, width: 311, height: 123))
            for x: CGFloat in [68, 378] {
                for y: CGFloat in [303.5, 425.5] {
                    #expect(chart.rect.contains(NSPoint(x: x, y: y + offset)))
                }
            }
            #expect(chart.options.contains([.mouseEnteredAndExited, .activeAlways, .enabledDuringMouseDrag]))
            for p in [NSPoint(x: 25, y: 24), NSPoint(x: 345, y: 24), NSPoint(x: 377, y: 24),
                      NSPoint(x: 220, y: 470 + offset), NSPoint(x: 361, y: 516 + offset)] {
                let buttons = owned.filter { $0.rect.contains(p) && $0.options.contains(.mouseEnteredAndExited) }
                #expect(buttons.count == 1)
                #expect(buttons.allSatisfy { !$0.options.contains(.mouseMoved) })
            }
            for p in [NSPoint(x: 22, y: 99), NSPoint(x: 125, y: 221), NSPoint(x: 43, y: 350 + offset)] {
                #expect(!owned.contains { $0.rect.contains(p) })
            }
            return owned
        }
        let originalAreas = try checkAreas(0)
        battery.updateLayer()
        let parts = try #require(actual.sublayers)
        try #require(parts.count >= 6)
        // The first two stores meet in the gap at y=172. The lower one
        // must sit behind the live curve and its pointer feedback.
        #expect(actual.contentsGravity == .bottom)
        #expect(parts[0].frame == NSRect(x: 0, y: 172, width: 400, height: 366))
        let originalSpace = window.colorSpace
        for destination in [NSColorSpace.displayP3, .sRGB] {
            window.colorSpace = destination
            // A profile-only change can arrive without a backing notification.
            // Inspect before requesting a draw or waiting for another sample.
            for part in [actual, parts[0], parts[1], parts[3]] {
                let stored = try #require(part.contents)
                try #require(CFGetTypeID(stored as CFTypeRef) == CGImage.typeID)
                let bitmap = stored as! CGImage
                #expect(bitmap.colorSpace == destination.cgColorSpace)
                #expect(CGFloat(bitmap.width) == part.bounds.width * window.backingScaleFactor)
                let h = part === actual ? 172 : part.bounds.height
                #expect(CGFloat(bitmap.height) == h * window.backingScaleFactor)
            }
            let saved = try #require(parts[0].contents) as AnyObject
            window.colorSpace = destination
            #expect(parts[0].contents as AnyObject? === saved)
        }
        window.colorSpace = originalSpace
        @MainActor func edge(_ type: NSEvent.EventType, _ point: NSPoint) throws {
            let e = try #require(NSEvent.enterExitEvent(with: type, location: battery.convert(point, to: nil),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
            if type == .mouseEntered { battery.mouseEntered(with: e) } else { battery.mouseExited(with: e) }
            battery.updateLayer()
        }
        try edge(.mouseEntered, NSPoint(x: 377, y: 24))
        #expect(!parts[2].isHidden)
        try edge(.mouseExited, NSPoint(x: 377, y: 49))
        #expect(parts[2].isHidden)
        try edge(.mouseEntered, NSPoint(x: 378, y: 350))
        #expect(!parts[4].isHidden && !parts[5].isHidden)
        try edge(.mouseExited, NSPoint(x: 381, y: 350))
        #expect(parts[4].isHidden && parts[5].isHidden)
        let initial = try images()
        let initialLower = try #require(parts[0].contents) as AnyObject
        try move(thumb)
        let selected = try images()
        #expect(initial.0 === selected.0 && initial.1 === selected.1 && initial.2 !== selected.2)
        try move(NSPoint(x: 220.1,y: 360))
        let nearby = try images()
        #expect(nearby.2 === selected.2)
        for i in 0..<30 { try move(NSPoint(x: 75 + i * 9, y: 355)) }
        try move(NSPoint(x: 375, y: 24))
        let after = try images()
        #expect(after.0 === initial.0 && after.1 === initial.1)
        #expect(parts[0].contents as AnyObject? === initialLower)
        r[.watts] = 3.6
        history.add(r, at: 61, enabled: [.battery])
        model.setBatteryPreview(r, history: history)
        try await Task.sleep(for: .milliseconds(100))
        // Observation must update the trace before the test asks for images.
        let observed = try #require(actual.sublayers?[1].contents) as AnyObject
        #expect(observed !== after.1)
        let steadyAreas = try checkAreas(0)
        #expect(originalAreas.count == steadyAreas.count && originalAreas.allSatisfy { steadyAreas.contains($0) })
        let renewed = try images()
        #expect(renewed.1 === observed)
        #expect(renewed.0 === after.0 && renewed.1 !== after.1)
        try move(thumb)
        let hovered = try images()
        battery.needsDisplay = false
        r[.watts] = 4.1
        history.add(r, at: 62, enabled: [.battery])
        model.setBatteryPreview(r, history: history)
        // Check synchronously, before AppKit can service a redundant display request.
        try #require(battery.refresh())
        #expect(!battery.needsDisplay)
        let trace = try #require(actual.sublayers?[1].contents) as AnyObject
        let legend = try #require(actual.sublayers?[3].contents) as AnyObject
        #expect(trace !== hovered.1 && legend !== hovered.2)
        try move(NSPoint(x: 375, y: 24))
        r.battery.state = .unknown
        model.setBatteryPreview(r, history: history)
        try await Task.sleep(for: .milliseconds(100))
        #expect(window.frame.height > start.height)
        _ = try checkAreas(27)
        #expect(parts[0].frame == NSRect(x: 0, y: 172, width: 400, height: 393))
        #expect(window.frame.maxY == start.maxY)
        #expect(window.contentView === root)
        let updated = try #require(battery.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(updated.contains { $0 === slider })
        slider.setAccessibilityFocused(true)
        model.setBatteryPreview(r, history: history, busy: true)
        try await Task.sleep(for: .milliseconds(100))
        #expect(window.contentView === root)
        #expect(!slider.isAccessibilityEnabled())
        #expect(!slider.accessibilityPerformDecrement())
        #expect(battery.subviews.contains { $0 is NSProgressIndicator })
        r.battery.charge = .init(value: 85, supported: [80,85,90,95,100])
        r.battery.state = .onBattery
        model.setBatteryPreview(r, history: history)
        try await Task.sleep(for: .milliseconds(100))
        #expect(window.frame == start)
        _ = try checkAreas(0)
        #expect(slider.isAccessibilityEnabled())
        #expect(slider.accessibilityValue() as? String == "85%")
        #expect(!battery.subviews.contains { $0 is NSProgressIndicator })
        let moved = MenuAnchor(screen: screen, column: CGRect(x: area.minX + 21, y: area.maxY, width: 24, height: 1))
        controller.reposition(moved)
        #expect(abs((root.tip ?? -1) + window.frame.minX - moved.column.midX) <= 1)
        r.battery.charge = .init(value: nil, error: "Unavailable")
        model.setBatteryPreview(r, history: history)
        try await Task.sleep(for: .milliseconds(100))
        #expect(window.contentView is NSHostingView<PanelView>)
        #expect(!window.isVisible)
    }

    @Test(.enabled("原生面板的透明度、错误与短屏降级") {
        await MainActor.run { !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    })
    @available(macOS 26, *)
    func opacityAndFallbacks() async throws {
        let model = AppModel()
        try #require(model.testing)
        let controller = PanelController(model)
        defer { controller.close(); model.stop() }
        let screen = try #require(NSScreen.screens.first)
        let area = screen.visibleFrame
        let anchor = MenuAnchor(screen: screen, column: .init(x: area.midX, y: area.maxY, width: 24, height: 1))
        var sample = Readings()
        sample.battery.present = true
        sample.battery.state = .onBattery
        sample.battery.charge = .init(value: 95, supported: [80, 90, 95, 100])
        model.setBatteryPreview(sample, history: History())
        let panel = controller.prepare(.detail(.battery), anchor: anchor)
        let root = try #require(panel.contentView as? NativeBatteryRoot)
        let glass = try #require(root.subviews.first { $0 is NSGlassEffectView })
        #expect(!root.subviews.contains { $0 is WindowFrost })
        model.change { $0.panelOpacity = 0; $0.panelFrost = 100 }
        try await Task.sleep(for: .milliseconds(110))
        root.layoutSubtreeIfNeeded()
        let frost = try #require(root.subviews.compactMap { $0 as? WindowFrost }.first)
        #expect(frost.alphaValue == 1 && glass.alphaValue == 0 && root.battery.alphaValue == 1)
        #expect(frost.frame == root.bounds && frost.maskImage?.size == root.bounds.size)
        #expect(frost.blendingMode == .behindWindow && frost.hitTest(.zero) == nil)
        #expect(root.subviews.first === frost && root.subviews.last === root.battery)
        model.change { $0.islandFrost = 22; $0.islandOpacity = 30; $0.panelFrost = 75 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(root.subviews.first === frost && frost.alphaValue == 0.75 && glass.alphaValue == 0)
        model.change { $0.panelFrost = 0; $0.panelOpacity = 30 }
        let deadline = ContinuousClock.now + .seconds(2)
        while abs(glass.alphaValue - 0.30) >= 0.001, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(panel.contentView === root)
        #expect(abs(glass.alphaValue - 0.30) < 0.001)
        #expect(frost.superview == nil)
        #expect(root.battery.alphaValue == 1)
        model.change { $0.panelOpacity = 70 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(abs(glass.alphaValue - 0.70) < 0.001)
        #expect(root.battery.alphaValue == 1)
        model.setBatteryPreview(sample, history: History(), busy: true)
        try await Task.sleep(for: .milliseconds(100))
        #expect(panel.contentView === root)
        let message = String(repeating: "Charge failed. ", count: 10)
        model.setBatteryPreview(sample, history: History(), error: message)
        try await Task.sleep(for: .milliseconds(150))
        let fallback = try #require(panel.contentView as? NSHostingView<PanelView>)
        #expect(fallback.rootView.model.chargeError == message)
        #expect(fallback.rootView.route == .detail(.battery))
        #expect(abs(panel.frame.maxY - anchor.column.minY + 3) <= 1)
        model.setBatteryPreview(sample, history: History())
        controller.close()
        let reopened = controller.prepare(.detail(.battery), anchor: anchor)
        let nextRoot = try #require(reopened.contentView as? NativeBatteryRoot)
        let nextGlass = try #require(nextRoot.subviews.compactMap { $0 as? NSGlassEffectView }.first)
        #expect(abs(nextGlass.alphaValue - 0.70) < 0.001)
        #expect(nextRoot.battery.alphaValue == 1)
        let low = MenuAnchor(screen: screen, column: .init(x: area.midX, y: area.minY + 350, width: 24, height: 1))
        controller.reposition(low)
        try await Task.sleep(for: .milliseconds(100))
        let short = try #require(reopened.contentView as? NSHostingView<PanelView>)
        #expect(short.rootView.size.height > short.rootView.size.maximum)
        #expect(reopened.frame.minY >= area.minY + 5)
        #expect(!reopened.isVisible)
        controller.close()
        let initiallyShort = controller.prepare(.detail(.battery), anchor: low)
        #expect(initiallyShort.contentView is NSHostingView<PanelView>)
        controller.close()

        sample.battery.charge = ChargeLimitState()
        model.setBatteryPreview(sample, history: History())
        let unsupported = NativeBatteryRoot(model: model, fits: { _ in
            Issue.record("只读状态不应继续准备原生外框")
            return true
        })
        #expect(unsupported == nil)
        let readOnly = controller.prepare(.detail(.battery), anchor: anchor)
        let standard = try #require(readOnly.contentView as? NSHostingView<PanelView>)
        #expect(standard.rootView.route == .detail(.battery))
        #expect(!standard.rootView.model.readings.battery.charge.writable)
    }

    @Test(.enabled("原生玻璃面板资源回收") {
        await MainActor.run { !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    })
    @available(macOS 26, *)
    func nativeReleaseAndRouteChange() async throws {
        weak var original: NativeBatteryRoot?
        weak var contents: NativeBatteryView?
        let model = AppModel()
        try #require(model.testing)
        let controller = PanelController(model)
        defer { controller.close(); model.stop() }
        let screen = try #require(NSScreen.screens.first)
        let area = screen.visibleFrame
        let anchor = MenuAnchor(screen: screen, column: .init(x:area.midX,y:area.maxY,width:24,height:1))
        var r = Readings()
        r.battery.present = true
        r.battery.state = .charging
        r[.watts] = 2
        r.battery.charge = .init(value: 95, supported: [80,85,90,95,100])
        model.setBatteryPreview(r, history: History())
        try autoreleasepool {
            let panel = controller.prepare(.detail(.battery), anchor: anchor)
            let root = try #require(panel.contentView as? NativeBatteryRoot)
            original = root
            contents = root.battery
            _ = root.battery.accessibilityChildren()
            r.battery.charge = .init(value: nil)
            model.setBatteryPreview(r, history: History())
            let same = controller.prepare(.detail(.cpu), anchor: anchor)
            #expect(same === panel && same.contentView !== root)
        }
        try await Task.sleep(for: .milliseconds(250))
        #expect(original == nil && contents == nil)
        #expect(model.panel == .detail(.cpu))
        controller.close()
    }
}
