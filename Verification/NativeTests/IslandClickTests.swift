import AppKit
import BarSpaceCore
import SwiftUI
import Testing

@Suite("收起灵动岛的读数点击", .serialized)
@MainActor struct IslandClickTests {
    private func configure(_ controller: IslandController, model: AppModel, inset: CGFloat) throws -> IslandPresentation {
        let panel = controller.preparePanel()
        let host = try #require(panel.contentView as? IslandTrackingView)
        let state = host.rootView.state
        state.left = model.prefs.islandReadings(\.leftReadings)
        state.right = model.prefs.islandReadings(\.rightReadings)
        let plan = IslandGeometry(screen: CGRect(x: -1200, y: 0, width: 1200, height: 800),
            topInset: inset, leading: CGRect(x: -1200, y: 768, width: 512, height: 32),
            trailing: CGRect(x: -512, y: 768, width: 512, height: 32),
            leftCount: state.left.count, rightCount: state.right.count, showMetrics: true)
        state.geometry = plan
        panel.setFrame(plan.trigger, display: false)
        host.present()
        return state
    }

    private func mouse(_ type: NSEvent.EventType, _ point: CGPoint, in window: NSWindow) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    @Test(arguments: [true, false]) func hostKeepsWingsWhenOpeningDetails(fromStatus: Bool) throws {
        _ = NSApplication.shared
        let host = AppDelegate()
        let (model, island, detail) = host.prepareDetailHost()
        defer { detail.onDismiss = nil; detail.close(); island.stop(); model.stop() }
        let screen = try #require(NSScreen.screens.first)
        let status = MenuAnchor(screen: screen, column: CGRect(x: screen.frame.midX, y: screen.visibleFrame.maxY,
                                                              width: 30, height: 22))
        model.change {
            $0.leftReadings = [.init(.network, field: .upload), .init(.network, field: .download)]
            $0.rightReadings = [.init(.memory), .init(.network, field: .download)]
        }
        var sample = Readings()
        sample.battery.present = true
        sample[.level] = 66
        sample[.batteryTemperature] = 31
        model.setBatteryPreview(sample, history: History())
        let state = try configure(island, model: model, inset: 32)
        let windows = island.prepareWings(at: .zero)
        try #require(windows.count == 3)
        let first = try #require(windows[1].contentView?.hitTest(.init(x: 15, y: 24)) as? IslandWingButton)
        if fromStatus { host.statusClick(.detail(.battery), at: status) }
        else { try #require(first.accessibilityPerformPress()) }
        #expect(model.panel == (fromStatus ? .detail(.battery) : .detail(.network)))
        #expect(!island.suppressed)
        #expect(state.geometry != nil && state.phase == .resting)
        #expect(island.prepareWings(at: .zero).count == 3)
        #expect(!detail.isVisible && !island.preparePanel().isVisible)
        try #require(!island.suppressed)
        #expect(!island.hoverEnabled)
        #expect(detail.origin?.column == (fromStatus ? status.column : windows[1].frame))

        func click(_ side: Int, _ y: CGFloat, expecting current: PanelRoute) throws {
            let window = windows[side]
            let point = CGPoint(x: 15, y: y)
            let button = try #require(window.contentView?.hitTest(point) as? IslandWingButton)
            detail.dismissIfOutside(at: window.convertPoint(toScreen: point))
            try #require(model.panel == current)
            button.mouseDown(with: try mouse(.leftMouseDown, point, in: window))
            button.mouseUp(with: try mouse(.leftMouseUp, point, in: window))
        }
        try click(1, 8, expecting: fromStatus ? .detail(.battery) : .detail(.network))
        #expect(model.panel == .detail(.network) && detail.origin?.column == windows[1].frame)
        try click(2, 8, expecting: .detail(.network))
        #expect(model.panel == .detail(.network) && detail.origin?.column == windows[2].frame)
        try click(2, 24, expecting: .detail(.network))
        try click(2, 24, expecting: .detail(.memory))
        #expect(model.panel == nil && island.hoverEnabled && detail.origin == nil)
        try #require(first.accessibilityPerformPress())
        #expect(model.panel == .detail(.network) && !island.hoverEnabled)
        detail.dismissIfOutside(at: .zero)
        #expect(model.panel == nil && island.hoverEnabled)
        #expect(island.prepareWings(at: .zero).last === windows[2])
        host.statusClick(.detail(.battery), at: status)
        model.change { $0.islandAvoidsMenu = true }
        let near = windows[1].convertPoint(toScreen: .init(x: 15, y: 24))
        #expect(island.prepareWings(at: near).isEmpty)
        #expect(!first.accessibilityPerformPress())
        #expect(model.panel == .detail(.battery) && !island.hoverEnabled)
        host.statusClick(.detail(.battery), at: status)
        #expect(model.panel == nil && island.hoverEnabled)
        model.change { $0.islandAvoidsMenu = false }
        #expect(island.prepareWings(at: near).count == 3)
        #expect(!detail.isVisible && !island.preparePanel().isVisible)
    }

    @Test func previewSwitchesBetweenRowsOfTheSamePlugin() throws {
        _ = NSApplication.shared
        let app = AppDelegate()
        let (model, island, panel) = app.prepareDetailHost()
        defer { panel.close(); island.stop(); model.stop() }
        let screen = try #require(NSScreen.screens.first)
        let column = CGRect(x: screen.frame.midX - 113, y: screen.frame.midY, width: 70, height: 32)
        let preview = NSWindow(contentRect: CGRect(origin: column.origin, size: CGSize(width: 270, height: 32)),
                               styleMask: .borderless, backing: .buffered, defer: false)
        preview.isReleasedWhenClosed = false
        defer { preview.close() }
        let left = PreviewReference(), right = PreviewReference()
        let content = try #require(preview.contentView)
        let first = NSView(frame: CGRect(x: 0, y: 0, width: 70, height: 32))
        let last = NSView(frame: CGRect(x: 200, y: 0, width: 70, height: 32))
        content.addSubview(first)
        content.addSubview(last)
        left.view = first
        right.view = last
        func press(_ side: IslandSide, _ row: Int) {
            let rect = side == .left ? column : column.offsetBy(dx: 200, dy: 0)
            let slot = IslandSlot(side: side, index: row)
            // The panel observes mouseDown before the preview button receives its press.
            let y = rect.minY + rect.height * (row == 0 ? 0.75 : 0.25)
            let prior = panel.origin?.column
            panel.dismissIfOutside(at: CGPoint(x: rect.midX, y: y))
            #expect(panel.origin?.column == prior)
            app.showPreview(.detail(.network), from: MenuAnchor(screen: screen, column: rect, previewSlot: slot,
                                                               otherPreview: side == .left ? right : left))
        }
        press(.left, 0)
        #expect(panel.origin?.previewSlot == IslandSlot(side: .left, index: 0))
        press(.left, 1)
        #expect(model.panel == .detail(.network) && panel.origin?.previewSlot == IslandSlot(side: .left, index: 1))
        press(.right, 0)
        #expect(panel.origin?.column == column.offsetBy(dx: 200, dy: 0))
        press(.right, 0)
        #expect(model.panel == nil && !island.detailPresented)
        press(.left, 0)
        let gap = CGPoint(x: column.maxX + 1, y: column.midY)
        print("Preview bounds", last.bounds, "visible", last.visibleRect, "gap", last.convert(preview.convertPoint(fromScreen: gap), from: nil))
        #expect(!left.contains(gap) && !right.contains(gap))
        #expect(!right.contains(CGPoint(x: column.minX + 199, y: column.midY)))
        #expect(right.contains(CGPoint(x: column.minX + 201, y: column.midY)))
        panel.dismissIfOutside(at: gap)
        #expect(model.panel == nil && panel.origin == nil)
        press(.right, 0)
        press(.left, 1)
        #expect(model.panel == .detail(.network) && panel.origin?.column == column)
        last.isHidden = true
        panel.dismissIfOutside(at: CGPoint(x: column.midX + 200, y: column.midY))
        #expect(model.panel == nil && panel.origin == nil)
        let menuOrigin = MenuAnchor(screen: screen, column: column)
        app.showPreview(.detail(.cpu), from: menuOrigin)
        panel.dismissIfOutside(at: CGPoint(x: column.midX, y: column.midY))
        #expect(panel.origin?.column == column)
        app.showPreview(.detail(.cpu), from: menuOrigin)
        #expect(model.panel == nil && panel.origin == nil)
    }

    @Test func previewHitTracksClippedSourceAndNeighbour() throws {
        _ = NSApplication.shared
        let app = AppDelegate()
        let (model, island, panel) = app.prepareDetailHost()
        defer { panel.close(); island.stop(); model.stop() }
        let screen = try #require(NSScreen.screens.first)
        let preview = NSWindow(contentRect: CGRect(x: screen.frame.midX - 134, y: screen.frame.midY, width: 268, height: 32),
                               styleMask: .borderless, backing: .buffered, defer: false)
        preview.isReleasedWhenClosed = false
        defer { preview.close() }
        let clip = NSClipView(frame: CGRect(x: 20, y: 0, width: 228, height: 32))
        clip.clipsToBounds = true
        let document = NSView(frame: CGRect(x: 0, y: 0, width: 268, height: 32))
        try #require(preview.contentView).addSubview(clip)
        clip.documentView = document
        clip.scroll(to: CGPoint(x: 20, y: 0))
        let left = PreviewReference(), right = PreviewReference()
        for (ref, x) in [(left, 0), (right, 198)] {
            let view = NSView(frame: CGRect(x: CGFloat(x), y: 0, width: 70, height: 32))
            document.addSubview(view)
            ref.view = view
        }
        func point(_ x: CGFloat) -> CGPoint {
            preview.convertPoint(toScreen: document.convert(CGPoint(x: x, y: 16), to: nil))
        }
        for (ref, other, side, edge) in [(left, right, IslandSide.left, 10), (right, left, .right, 258)] {
            var anchor = try #require(ref.anchor(x: 0, width: 70))
            anchor.previewSlot = IslandSlot(side: side, index: 0)
            anchor.otherPreview = other
            for x in [edge, 268 - edge] {
                app.showPreview(.detail(.network), from: anchor)
                panel.dismissIfOutside(at: point(40))
                panel.dismissIfOutside(at: point(228))
                #expect(model.panel == .detail(.network))
                try #require(!ref.contains(point(CGFloat(x))) && !other.contains(point(CGFloat(x))))
                panel.dismissIfOutside(at: point(CGFloat(x)))
                #expect(panel.origin == nil && model.panel == nil)
                panel.close()
            }
        }
        let menu = PreviewReference()
        menu.view = document
        let cell = try #require(menu.anchor(x: 0, width: 70))
        for x: CGFloat in [10, 71] {
            app.showPreview(.detail(.cpu), from: cell)
            panel.dismissIfOutside(at: point(35))
            #expect(model.panel == .detail(.cpu))
            panel.dismissIfOutside(at: point(x))
            #expect(panel.origin == nil && model.panel == nil)
            panel.close()
        }
    }

    @Test func centrePressClosesShelfBeforePinning() throws {
        _ = NSApplication.shared
        let host = AppDelegate()
        let (model, island, detail) = host.prepareDetailHost()
        defer { model.actions = nil; detail.close(); island.stop(); model.stop() }
        let screen = try #require(NSScreen.screens.first)
        model.change { $0.setEnabled(.shelf, true) }
        let state = try configure(island, model: model, inset: 32)
        let plan = try #require(state.geometry)
        host.statusClick(.detail(.shelf), at: MenuAnchor(screen: screen, column: plan.trigger))
        try #require(detail.staysForFileDrop && island.detailPresented)
        // A normal outside click deliberately keeps the drop target open.
        detail.dismissIfOutside(at: .zero)
        #expect(detail.origin != nil)
        model.actions = host
        state.trigger?()
        #expect(detail.origin == nil && model.panel == nil && !island.detailPresented)
        #expect(!island.preparePanel().isVisible && !detail.isVisible)
    }

    @Test func openDetailTracksLiveWidthAndSameRowClosesIt() throws {
        _ = NSApplication.shared
        let host = AppDelegate()
        let (model, island, detail) = host.prepareDetailHost()
        defer { detail.onDismiss = nil; detail.close(); island.stop(); model.stop() }
        model.change {
            $0.leftReadings = [.init(.network, field: .upload), .init(.network, field: .download)]
            $0.rightReadings = []
            $0.islandSizing.networkWidth = .fitted
        }
        var data = Readings()
        data.values = [.upload: 0, .download: 0]
        model.setBatteryPreview(data, history: History())
        let state = try configure(island, model: model, inset: 32)
        state.geometry = IslandPreview.geometry(for: model)
        let target = try #require(island.prepareWings(at: .zero).last)
        let button = try #require(target.contentView?.hitTest(CGPoint(x: 8, y: 4)) as? IslandWingButton)
        try #require(button.accessibilityPerformPress())
        let start = target.frame
        #expect(detail.origin?.column == start)
        data[.download] = 999_000_000
        model.setBatteryPreview(data, history: History())
        let resized = island.prepareWings(at: .zero)
        try #require(resized.last === target && target.frame.width > start.width)
        #expect(detail.origin?.column == target.frame)
        try #require(button.accessibilityPerformPress())
        #expect(model.panel == nil && detail.origin == nil && island.hoverEnabled)
    }

    @Test func rowEdgesAndSeamsHaveBackingBeforeHover() throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let rect = CGRect(x: 0, y: 0, width: 70, height: 17)
        let button = IslandWingButton(frame: rect, model: model, item: IslandContent(.cpu), open: { true })
        let pixels = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 70, pixelsHigh: 17,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: pixels))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        for hovering in [false, true] {
            if hovering {
                let event = try #require(NSEvent.mouseEvent(with: .mouseMoved, location: .zero,
                    modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    eventNumber: 0, clickCount: 0, pressure: 0))
                button.mouseEntered(with: event)
            }
            context.cgContext.clear(rect)
            button.draw(button.bounds)
            let uncovered = (0..<17).contains { y in
                (0..<70).contains { x in (pixels.colorAt(x: x, y: y)?.alphaComponent ?? 0) < 0.02 }
            }
            #expect(!uncovered)
            let highlighted = (pixels.colorAt(x: 35, y: 8)?.alphaComponent ?? 0) > 0.1
            #expect(highlighted == hovering)
        }
    }

    @Test func actualRowsJumpWithoutFocus() throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        let controller = IslandController(model)
        defer { controller.stop(); model.stop() }
        var data = Readings()
        data.values = [.cpuLoad: 42, .memoryLoad: 78, .level: 100, .download: 0]
        model.setBatteryPreview(data, history: History())
        let left = [IslandContent(.cpu), IslandContent(.memory)]
        let right = [IslandContent(.battery, mark: .rings, iconOnly: true), IslandContent(.network, field: .download)]
        for inset in [CGFloat(32), 0] {
            for (a, b) in [(2, 2), (1, 1), (2, 1), (1, 2), (0, 1), (2, 0), (0, 0)] {
                model.change {
                    $0.leftReadings = Array(left.prefix(a))
                    $0.rightReadings = Array(right.prefix(b))
                }
                let state = try configure(controller, model: model, inset: inset)
                let plan = try #require(state.geometry)
                var routes: [PanelRoute] = []
                var anchor: CGRect?
                state.jump = { [weak state] in routes.append($0); anchor = state?.wingAnchor }
                let windows = controller.prepareWings(at: CGPoint(x: plan.compact.minX + 8, y: plan.compact.midY))
                if a + b == 0 { #expect(windows.isEmpty); continue }
                let drawing = try #require(windows.first)
                #expect(drawing.ignoresMouseEvents && drawing.frame == plan.compactSurface)
                let targets = windows.filter { !$0.ignoresMouseEvents }
                #expect(targets.count == (a > 0 ? 1 : 0) + (b > 0 ? 1 : 0))
                for target in targets {
                    #expect(target.level.rawValue > drawing.level.rawValue)
                    #expect(!target.canBecomeKey && !target.canBecomeMain && target.styleMask.contains(.nonactivatingPanel))
                    #expect(plan.compact.contains(target.frame) && !plan.trigger.intersects(target.frame))
                    let isLeft = target.frame.maxX == plan.trigger.minX
                    let items = isLeft ? state.left : state.right
                    #expect(target.frame.width == (isLeft ? plan.left : plan.right))
                    try #require(!items.isEmpty)
                    let view = try #require(target.contentView)
                    for (i, item) in items.enumerated() {
                        let y = view.bounds.height * (1 - (CGFloat(i) + 0.5) / CGFloat(items.count))
                        let point = CGPoint(x: view.bounds.midX, y: y)
                        let button = try #require(view.hitTest(point) as? IslandWingButton)
                        for x in [view.bounds.width * 0.25, view.bounds.width * 0.75] {
                            #expect(view.hitTest(CGPoint(x: x, y: y)) === button)
                        }
                        let art = IslandWingArt(item, prefs: model.prefs, readings: data, history: History())
                        #expect((view.accessibilityChildren() ?? []).contains { $0 as AnyObject === button })
                        #expect(button.accessibilityRole() == .button)
                        #expect(button.accessibilityLabel() == art.accessibilityLabel)
                        #expect(button.accessibilityValue() as? String == art.accessibilityValue)
                        let down = try mouse(.leftMouseDown, point, in: target)
                        #expect(button.acceptsFirstMouse(for: down) && !button.acceptsFirstResponder)
                        button.mouseEntered(with: down)
                        #expect(button.hovered)
                        let before = routes.count
                        button.mouseDown(with: down)
                        button.mouseUp(with: try mouse(.leftMouseUp, point, in: target))
                        #expect(routes.count == before + 1 && routes.last == .detail(item.plugin))
                        #expect(anchor == target.frame && state.wingAnchor == nil)
                        button.mouseExited(with: down)
                        #expect(!button.hovered)
                        #expect(button.accessibilityPerformPress())
                        #expect(routes.count == before + 2 && routes.last == .detail(item.plugin))
                    }
                    #expect(!target.isKeyWindow && !target.isVisible)
                }
                #expect(state.phase == .resting && !controller.preparePanel().isVisible)
            }
        }
    }

    @Test func avoidanceAndLifecycleRetireHitTargets() throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        let controller = IslandController(model)
        defer { controller.stop(); model.stop() }
        model.change { $0.leftReadings = [.init(.network, field: .upload), .init(.network, field: .download)] }
        let state = try configure(controller, model: model, inset: 32)
        let plan = try #require(state.geometry)
        let near = CGPoint(x: plan.compact.minX + 12, y: plan.compact.midY)
        let centre = CGPoint(x: plan.trigger.midX, y: near.y)
        var calls = 0
        state.jump = { _ in calls += 1 }
        let windows = controller.prepareWings(at: near)
        let drawing = try #require(windows.first?.contentView as? NSHostingView<IslandWings>)
        #expect(drawing.rootView.hasNativeButtons)
        let target = try #require(windows.first { !$0.ignoresMouseEvents })
        #expect(controller.prepareWings(at: centre).last === target)
        let host = try #require(target.contentView)
        let top = CGPoint(x: 16, y: 24), bottom = CGPoint(x: 16, y: 8)
        let first = try #require(host.hitTest(top) as? IslandWingButton)
        let second = try #require(host.hitTest(bottom) as? IslandWingButton)
        #expect(first !== second && first.accessibilityLabel() != second.accessibilityLabel())
        first.mouseDown(with: try mouse(.leftMouseDown, top, in: target))
        first.mouseUp(with: try mouse(.leftMouseUp, bottom, in: target))
        #expect(calls == 0)
        model.change { $0.islandAvoidsMenu = true }
        #expect(controller.prepareWings(at: near).isEmpty)
        #expect(!first.accessibilityPerformPress())
        let passive = controller.prepareWings(at: centre)
        #expect(passive.count == 1 && passive.first?.ignoresMouseEvents == true)
        let readings = try #require(passive.first?.contentView as? NSHostingView<IslandWings>)
        #expect(!readings.rootView.hasNativeButtons)
        #expect(controller.prepareWings(at: CGPoint(x: plan.compactSurface.minX - 4, y: near.y)).isEmpty)
        model.change { $0.islandAvoidsMenu = false }
        #expect(controller.prepareWings(at: near).count == 2)
        #expect(!first.accessibilityPerformPress())
        for phase in [IslandPhase.open, .pinned, .screenshot] {
            state.phase = phase
            #expect(controller.prepareWings(at: near).isEmpty)
            state.phase = .resting
            #expect(controller.prepareWings(at: near).count == 2)
        }
        state.beginFileOffer()
        #expect(controller.prepareWings(at: near).isEmpty)
        state.dropActive = false
        model.change { $0.show(.network, at: .island, false) }
        _ = try configure(controller, model: model, inset: 32)
        #expect(controller.prepareWings(at: near).isEmpty)
        model.change { $0.show(.network, at: .island, true) }
        _ = try configure(controller, model: model, inset: 32)
        #expect(controller.prepareWings(at: near).count == 2)
        controller.suppressed = true
        #expect(controller.prepareWings(at: near).isEmpty && calls == 0)
    }
}
