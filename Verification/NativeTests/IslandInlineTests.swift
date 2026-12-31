import AppKit
import SwiftUI
import BarSpaceCore
import Testing

@Suite("灵动岛同页存放栏", .serialized)
@MainActor struct IslandInlineTests {
    private func wingModel() throws -> AppModel {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        var sample = Readings()
        sample.values = [.cpuLoad: 37, .memoryLoad: 68, .upload: 0, .download: 999_000_000,
                         .watts: -102.3, .level: 100]
        sample.battery.present = true
        sample.battery.state = .reportedCharging
        model.setBatteryPreview(sample, history: History())
        model.change {
            $0.leftReadings = [.init(.cpu), .init(.memory), .init(.battery, field: .level)]
            $0.rightReadings = [.init(.network, field: .download), .init(.network, field: .upload),
                                       .init(.battery, field: .watts)]
        }
        return model
    }

    @Test func compactWingLayouts() async throws {
        let model = try wingModel()
        defer { model.stop() }
        let left = model.prefs.islandReadings(\.leftReadings)
        let right = model.prefs.islandReadings(\.rightReadings)
        try #require(left.count == 2 && right.count == 2)
        for inset in [CGFloat(32), 0] {
            for (a, b) in [(1, 1), (2, 2), (0, 2), (2, 0), (2, 1), (1, 2), (0, 1), (1, 0)] {
                let plan = IslandGeometry(screen: CGRect(x: 0, y: 0, width: 1200, height: 800),
                    topInset: inset, leading: CGRect(x: 0, y: 768, width: 512, height: 32),
                    trailing: CGRect(x: 688, y: 768, width: 512, height: 32),
                    leftCount: a, rightCount: b, showMetrics: true)
                let view = IslandWings(model: model, left: Array(left.prefix(a)), right: Array(right.prefix(b)),
                                       geometry: plan)
                let host = NSHostingView(rootView: view.frame(height: plan.compact.height))
                let reach: CGFloat = plan.notched ? 9 : 0
                let surface = plan.compact.insetBy(dx: -reach, dy: 0)
                #expect(plan.compactSurface == surface)
                #expect(plan.trigger.minX == plan.exclusion.minX && plan.trigger.width == plan.exclusion.width)
                #expect(host.fittingSize.width == surface.width)
                let name = "Compact-\(Int(inset))-\(a)-\(b)"
                let bitmap = try await NativeLayoutTests().draw(view, as: name, size: surface.size)
                if plan.notched && a == 2 && b == 2 {
                    let preview = view.frame(width: surface.width, height: surface.height)
                        .padding(.horizontal, 20).padding(.bottom, 16)
                        .background(Color(red: 0.47, green: 0.64, blue: 0.85))
                    try await NativeLayoutTests().draw(preview, as: "CompactCorners",
                        size: CGSize(width: surface.width + 40, height: surface.height + 16))
                }
                let scale = CGFloat(bitmap.pixelsWide) / surface.width
                func alpha(_ x: CGFloat, _ y: CGFloat) throws -> CGFloat {
                    let color = try #require(bitmap.colorAt(x: Int(x * scale), y: Int(y * scale)))
                    return color.alphaComponent
                }
                for x in [CGFloat(6), surface.width - 6] {
                    #expect(try alpha(x, 1) > 0.9)
                    if plan.notched {
                        #expect(try alpha(x, 11) < 0.1)
                    } else {
                        #expect(try alpha(x, 11) > 0.9)
                    }
                }
                for x in [reach + 1, surface.width - reach - 1] {
                    #expect(try alpha(x, 11) > 0.9)
                    #expect(try alpha(x, surface.height - 1) < 0.1)
                }
            }
        }
    }

    @Test func compactCornersRespectBothScreenEdges() {
        for space in [CGFloat(0), 4, 9, 28] {
            let screen = CGRect(x: -600, y: 0, width: 600, height: 800)
            for left in [70 + space, 600 - (70 + space) - 176] {
                let plan = IslandGeometry(screen: screen, topInset: 32,
                    leading: CGRect(x: screen.minX, y: 768, width: left, height: 32),
                    trailing: CGRect(x: screen.minX + left + 176, y: 768, width: 600 - left - 176, height: 32),
                    leftCount: 2, rightCount: 2, showMetrics: true)
                #expect(plan.compactReach == min(space, 9))
                #expect(plan.compactSurface.midX == plan.compact.midX)
                #expect(screen.contains(plan.compactSurface))
                #expect(plan.compactSurface.insetBy(dx: plan.compactReach, dy: 0) == plan.compact)
            }
        }
    }

    @Test func compactWingSettings() async throws {
        let model = try wingModel()
        defer { model.stop() }
        model.page = .island
        model.islandInfo = L10n.text("UI.island.notched")
        try await NativeLayoutTests().draw(SettingsRoot(model: model), as: "CompactSettings",
                                           size: CGSize(width: 768, height: 600))
        let original = model.prefs
        model.change {
            $0.leftReadings = [.init(.network, field: .upload), .init(.cpu)]
            $0.rightReadings = [.init(.battery, mark: .rings, iconOnly: true)]
        }
        try await NativeLayoutTests().draw(SettingsRoot(model: model), as: "IslandBatterySettings",
                                           size: CGSize(width: 914, height: 706))
        model.change { $0 = original }
        let saved = model.prefs.rightReadings
        model.change { $0.leftReadings = []; $0.rightReadings = [] }
        try await NativeLayoutTests().draw(SettingsRoot(model: model), as: "CompactEmpty",
                                           size: CGSize(width: 768, height: 600))
        model.islandHasNotch = false
        model.islandInfo = L10n.text("UI.island.overlay")
        model.change {
            $0.island.allowWithoutNotch = true
            $0.leftReadings = [.init(.battery, field: .supply)]
            $0.rightReadings = saved
            $0.show(.network, at: .island, false)
        }
        #expect(model.prefs.islandReadings(\.rightReadings).isEmpty)
        try await NativeLayoutTests().draw(SettingsRoot(model: model), as: "CompactSettingsHidden",
                                           size: CGSize(width: 914, height: 706), dark: false)

        let bounds = CGRect(x: 0, y: 0, width: 544, height: 1500)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let navigation = SettingsNavigation()
        navigation.islandEditor = .pairs
        let host = NSHostingView(rootView: VStack { IslandSettings(model: model, navigation: navigation) }
            .environment(\.accessibilityEnabled, true))
        host.sizingOptions = []
        window.contentView = host
        host.frame = bounds
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(90))
        let name = L10n.format("Settings.island.add", L10n.text("Settings.island.left"))
        let nodes = (host.accessibilityChildren() ?? []).map { $0 as AnyObject }
        let left = L10n.text("Settings.island.left")
        for title in ["Settings.itemAt", "Settings.markAt", "Settings.readingAt"] {
            let label = L10n.format(title, left)
            #expect(nodes.contains { $0.accessibilityLabel?() == label })
        }
        let unit = L10n.format("Settings.unitAt", L10n.text("Settings.island.right") + " 1")
        #expect(nodes.contains { $0.accessibilityLabel?() == unit })
        let add = try #require(nodes.first { $0.accessibilityLabel?() == name })
        #expect(add.accessibilityRole?() == .button)
        let right = model.prefs.rightReadings
        _ = add.accessibilityPerformPress?()
        try await Task.sleep(for: .milliseconds(90))
        #expect(model.prefs.leftReadings.count == 2)
        let updated = (host.accessibilityChildren() ?? []).map { $0 as AnyObject }
        #expect(!updated.contains { $0.accessibilityLabel?() == name })
        #expect(!updated.contains {
            $0.accessibilityLabel?() == L10n.format("Settings.island.add", L10n.text("Settings.island.right"))
        })
        #expect(model.prefs.rightReadings == right)
        #expect(!window.isVisible)
    }

    @Test func centeredExpansionRestoresNormalSizingOnFinishAndInterruption() throws {
        guard #available(macOS 26, *) else { return }
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let state = IslandPresentation()
        let plan = IslandGeometry(screen: CGRect(x: 0, y: 0, width: 1440, height: 900), topInset: 32,
            leading: CGRect(x: 0, y: 868, width: 620, height: 32),
            trailing: CGRect(x: 820, y: 868, width: 620, height: 32),
            showLeft: false, showRight: false, showMetrics: true)
        state.geometry = plan
        let window = NSPanel(contentRect: plan.trigger, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let view = IslandTrackingView(rootView: IslandView(model: model, state: state))
        window.contentView = view
        view.present()
        state.phase = .pinned
        view.present()
        let host = try #require(view.subviews.first as? NSHostingView<IslandView>)
        let target = try #require(state.panelFrame(for: model)).size
        func resize(_ size: CGSize) {
            window.setContentSize(size)
            view.layoutSubtreeIfNeeded()
        }
        view.prepareResize(to: target, animated: true)
        resize(CGSize(width: 350, height: 123))
        if window.backingScaleFactor == 2 {
            #expect(host.frame.size == CGSize(width: target.width, height: 164))
            #expect(host.frame.midX == view.bounds.midX)
            #expect(host.frame.midY == view.bounds.midY)
        } else { #expect(host.frame == view.bounds) }
        state.phase = .resting
        view.prepareResize(to: plan.trigger.size, animated: true)
        #expect(host.frame == view.bounds)
        resize(plan.trigger.size)
        #expect(host.frame == view.bounds)
        state.phase = .open
        view.prepareResize(to: target, animated: true)
        resize(target)
        #expect(host.frame == view.bounds)
        let taller = CGSize(width: target.width, height: target.height + 58)
        resize(taller)
        #expect(host.frame == view.bounds)
        resize(plan.trigger.size)
        view.prepareResize(to: target, animated: false)
        #expect(host.frame == view.bounds)
        state.beginFileOffer()
        view.prepareResize(to: target, animated: true)
        #expect(host.frame == view.bounds)
        #expect(!window.isVisible)
    }

    @Test func preparedPanelKeepsOneTrackingAreaBeforePresentation() throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        let controller = IslandController(model)
        defer { controller.stop(); model.stop() }
        let panel = controller.preparePanel()
        let view = try #require(panel.contentView as? IslandTrackingView)
        let initial = view.trackingAreas.filter { $0.owner === view }
        try #require(initial.count == 1)
        let tracking = initial[0]
        #expect(view.window === panel)
        #expect(controller.preparePanel() === panel)
        let compact = NSSize(width: 200, height: 34)
        for size in [compact, NSSize(width: 432, height: 169), compact] {
            panel.setContentSize(size)
            view.layoutSubtreeIfNeeded()
            let owned = view.trackingAreas.filter { $0.owner === view }
            #expect(owned.count == 1 && owned.first === tracking)
        }
        #expect(view.subviews.isEmpty)
        #expect(!panel.isVisible && !panel.isKeyWindow)
    }

    @Test func compactTriggerKeepsTrackingAndActivatesOnce() throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let state = IslandPresentation()
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let plan = IslandGeometry(screen: screen, topInset: 32,
            leading: CGRect(x: 0, y: 868, width: 620, height: 32),
            trailing: CGRect(x: 820, y: 868, width: 620, height: 32),
            showLeft: false, showRight: false, showMetrics: true)
        state.geometry = plan
        let content = IslandView(model: model, state: state)
        let view = IslandTrackingView(rootView: content)
        let tracking = try #require(view.trackingAreas.first { $0.owner === view })
        #expect(tracking.options.contains([.mouseEnteredAndExited, .activeAlways, .inVisibleRect]))
        #expect(!tracking.options.contains(.mouseMoved))
        #expect(view.subviews.isEmpty)
        view.frame = CGRect(origin: .zero, size: plan.trigger.size)
        view.present()
        view.present()
        try #require(view.subviews.count == 1)
        let button = try #require(view.subviews.first as? NSButton)
        #expect(button.accessibilityLabel() == L10n.format("UI.island.expand", L10n.text("App.name")))
        #expect(button.frame == view.bounds)
        var presses = 0
        state.trigger = { presses += 1 }
        #expect(button.accessibilityPerformPress())
        #expect(presses == 1)
        state.phase = .open
        view.present()
        view.frame.size = plan.expanded.size
        view.updateTrackingAreas()
        let host = try #require(view.subviews.first as? NSHostingView<IslandView>)
        #expect(button.superview == nil)
        #expect(host.frame == view.bounds)
        #expect(host.rootView.state === state)
        #expect(view.trackingAreas.contains { $0 === tracking })
        #expect(view.trackingAreas.filter { $0.owner === view }.count == 1)
        state.phase = .resting
        view.present()
        #expect(view.subviews.first === host)

        let drop = IslandTrackingView(rootView: content)
        drop.present()
        state.beginFileOffer()
        drop.present()
        #expect(drop.subviews.first is NSHostingView<IslandView>)
        state.dropActive = false
        state.geometry = IslandGeometry(screen: screen, topInset: 0, leading: nil, trailing: nil,
            showLeft: false, showRight: false, showMetrics: true)
        let floating = IslandTrackingView(rootView: content)
        floating.present()
        #expect(floating.subviews.first is NSHostingView<IslandView>)
    }

    @Test func localizedIslandTitlesStayOutsideCameraMask() throws {
        for width: CGFloat in [185, 200, 240] {
            let edge = (1512 - width) / 2
            let plan = IslandGeometry(screen: CGRect(x: 0, y: 0, width: 1512, height: 982), topInset: 32,
                leading: CGRect(x: 0, y: 950, width: edge, height: 32),
                trailing: CGRect(x: 1512 - edge, y: 950, width: edge, height: 32),
                showLeft: false, showRight: false, showMetrics: true)
            for name in ["BarSpace", "栏间"] {
                let title = IslandHeaderTitle(name: name, geometry: plan)
                    .padding(.leading, IslandHeaderTitle.inset)
                    .frame(width: plan.expanded.width, height: plan.headerHeight, alignment: .leading)
                    .background(Color.black)
                let renderer = ImageRenderer(content: title)
                renderer.scale = 2
                let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
                let start = Int((plan.exclusion.minX - plan.expanded.minX - CameraShade.overscan) * 2)
                var rightmost = 0
                for y in 0..<image.pixelsHigh {
                    for x in 0..<min(image.pixelsWide, start + 80) {
                        if (image.colorAt(x: x, y: y)?.redComponent ?? 0) > 0.1 { rightmost = max(rightmost, x) }
                    }
                }
                #expect(rightmost > 50 && rightmost < start)
            }
        }
    }

    @Test func cameraShadeTracksCardEdgeDuringEntry() throws {
        for (height, offset) in [(32, 0), (34, 0), (38, 0), (32, -5), (32, -2)] {
            var previous: CGFloat = 0
            for depth in 3...6 {
                let shade = CameraShade(width: 200, height: CGFloat(height), depth: depth, contentOffset: CGFloat(offset))
                    .frame(width: 450, height: CGFloat(height + 32), alignment: .top)
                let renderer = ImageRenderer(content: shade)
                renderer.scale = 2
                let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
                #expect(image.pixelsWide == 900 && image.pixelsHigh == 2 * (height + 32))
                let card = 2 * (height + 9 + offset)
                for x in [242, 450, 657] {
                    #expect(image.colorAt(x: x, y: 2 * height - 1)?.alphaComponent == 1)
                    let fade = try #require(image.colorAt(x: x, y: 2 * height + 3)?.alphaComponent)
                    #expect(fade > 0 && fade < 1)
                }
                for x in [16, 882] {
                    let top = try #require(image.colorAt(x: x, y: 2)?.alphaComponent)
                    let title = try #require(image.colorAt(x: x, y: 40)?.alphaComponent)
                    #expect(top > title && title < 0.5)
                }
                let edge = try #require(image.colorAt(x: 450, y: card)?.alphaComponent)
                #expect(edge > previous && edge < 0.4)
                // First pixel center sits 0.25 pt below the edge at 2x.
                // These are the reviewed prototype endpoints with quantization tolerance.
                if depth == 3 { #expect(abs(edge - 0.067) < 0.012) }
                if depth == 6 { #expect(abs(edge - 0.227) < 0.012) }
                previous = edge
                // Every column must be clear beyond the selected overlap,
                // including the entire icon, title, value and meter area.
                var shaded = 0
                for y in (card + 2 * depth)..<image.pixelsHigh {
                    for x in 0..<image.pixelsWide {
                        if image.colorAt(x: x, y: y)?.alphaComponent != 0 { shaded += 1 }
                    }
                }
                #expect(shaded == 0)
            }
        }
    }

    @Test func islandFadePickerPersistsOnlyOnSupportedDisplays() async throws {
        guard #available(macOS 26.0, *) else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = PreferencesRepository(directory: folder)
        let model = AppModel(sharing: SharingService(testing: true), verificationStorage: store)
        defer { model.stop() }
        model.islandHasNotch = true
        let frame = NSRect(x: 0, y: 0, width: 520, height: 1200)
        let panel = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        defer { panel.contentView = nil; panel.close() }
        let view = NSHostingView(rootView: VStack { IslandSettings(model: model) }.frame(width: frame.width))
        view.sizingOptions = []
        panel.contentView = view
        func picker(_ v: NSView) -> NSSegmentedControl? {
            // The font-weight picker also has four segments.
            if let control = v as? NSSegmentedControl, control.segmentCount == 4,
               control.label(forSegment: 0) == L10n.format("Settings.island.fadeValue", 3) { return control }
            return v.subviews.lazy.compactMap { picker($0) }.first
        }
        func settle() async throws {
            try await Task.sleep(for: .milliseconds(80))
            view.layoutSubtreeIfNeeded()
        }
        try await settle()
        let initial = try #require(picker(view))
        #expect(initial.selectedSegment == 0)
        for depth in [6, 3, 4, 5] {
            let control = try #require(picker(view))
            let index = depth - 3
            #expect(control.label(forSegment: index) == L10n.format("Settings.island.fadeValue", depth))
            control.selectedSegment = index
            #expect(control.sendAction(control.action, to: control.target))
            try await settle()
            #expect(model.prefs.islandFadeDepth == depth)
            #expect(picker(view)?.selectedSegment == index)
            model.flush()
            #expect(try store.load().islandFadeDepth == depth)
        }
        model.islandHasNotch = false
        try await settle()
        #expect(picker(view) == nil)
        model.islandHasNotch = true
        try await settle()
        #expect(picker(view)?.selectedSegment == 2)
        let reopened = AppModel(sharing: SharingService(testing: true), verificationStorage: store)
        defer { reopened.stop() }
        #expect(reopened.prefs.islandFadeDepth == 5 && !reopened.recoveryRequired)
        #expect(reopened.prefs.islandAppearance == .island)
        #expect(!panel.isVisible)
    }

    @Test func shoulderGeometryAndShelfKeepTheOriginalBody() throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let state = IslandPresentation()
        let plan = IslandGeometry(screen: CGRect(x: -1440, y: 0, width: 1440, height: 900), topInset: 34,
            leading: CGRect(x: -1440, y: 866, width: 620, height: 34),
            trailing: CGRect(x: -620, y: 866, width: 620, height: 34),
            showLeft: false, showRight: true, showMetrics: true)
        try #require(plan.notched && plan.exclusion.width == 200)
        state.geometry = plan
        #expect(state.panelFrame(for: model) == plan.trigger)
        state.phase = .notice(.copied)
        #expect(state.panelFrame(for: model) == plan.message)
        state.beginFileOffer()
        let drop = try #require(state.panelFrame(for: model))
        #expect(drop.width == plan.expanded.width && drop.height == 94 && drop.maxY == 900)
        state.dropActive = false
        state.phase = .open
        let open = try #require(state.panelFrame(for: model))
        #expect(plan.interactionFrame(in: open) == plan.expanded)
        #expect(plan.interactionFrame(in: plan.trigger) == plan.trigger)
        if #available(macOS 26.0, *) {
            #expect(open == plan.expanded.insetBy(dx: -9, dy: 0))
            let path = IslandOutline(reach: plan.shoulderReach).path(in: CGRect(origin: .zero, size: open.size))
            for x in [CGFloat(6), open.width - 6] {
                #expect(path.contains(CGPoint(x: x, y: 1)))
                #expect(!path.contains(CGPoint(x: x, y: 10)))
            }
        } else {
            #expect(open == plan.expanded)
        }
        state.phase = .pinned
        #expect(state.panelFrame(for: model) == open)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        try #require(board.setString("Synthetic row", forType: .string))
        try #require(model.shelf.capture(from: board))
        let filled = try #require(state.panelFrame(for: model))
        #expect(filled.minX == open.minX && filled.width == open.width)
        #expect(filled.maxY == open.maxY && filled.height > open.height)
        #expect(plan.interactionFrame(in: filled).width == plan.expanded.width)
        state.phase = .resting
        #expect(state.panelFrame(for: model) == plan.trigger)
    }

    @Test func fileOfferCanCrossBothShouldersWithoutExiting() throws {
        guard #available(macOS 26.0, *) else { return }
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let state = IslandPresentation()
        state.phase = .pinned
        let plan = IslandGeometry(screen: CGRect(x: 0, y: 0, width: 1440, height: 900), topInset: 32,
            leading: CGRect(x: 0, y: 868, width: 620, height: 32),
            trailing: CGRect(x: 820, y: 868, width: 620, height: 32),
            showLeft: true, showRight: true, showMetrics: true)
        state.geometry = plan
        let view = IslandTrackingView(rootView: IslandView(model: model, state: state))
        view.present()
        let bounds = CGRect(origin: .zero, size: plan.expandedSurface.size)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.frame = bounds
        let drag = ShoulderDrag()
        defer { window.contentView = nil; window.close(); drag.draggingPasteboard.releaseGlobally() }
        try #require(drag.draggingPasteboard.setString("file:///BarSpace-test.txt", forType: .fileURL))
        var offers = 0, receives = 0
        view.offerShelf = { offers += 1; state.beginFileOffer(); return true }
        view.endOffer = { state.dropActive = false }
        view.receiveFiles = { _ in receives += 1; state.dropActive = false; return true }
        let left = CGPoint(x: 3, y: 30), right = CGPoint(x: bounds.width - 3, y: 30)
        let body = CGPoint(x: bounds.midX, y: 30)
        #expect(view.hitTest(left) == nil && view.hitTest(right) == nil)
        drag.draggingLocation = left
        #expect(view.draggingEntered(drag).isEmpty && !state.dropActive)
        drag.draggingLocation = body
        #expect(view.draggingUpdated(drag) == .copy && state.dropActive)
        #expect(view.draggingUpdated(drag) == .copy && offers == 1)
        drag.draggingLocation = right
        #expect(view.draggingUpdated(drag).isEmpty && !state.dropActive)
        #expect(!view.prepareForDragOperation(drag) && !view.performDragOperation(drag))
        drag.draggingLocation = body
        #expect(view.draggingUpdated(drag) == .copy && offers == 2)
        #expect(view.prepareForDragOperation(drag) && view.performDragOperation(drag))
        #expect(receives == 1 && !state.dropActive)
        #expect(view.draggingEntered(drag) == .copy)
        drag.draggingSourceOperationMask = .move
        #expect(view.draggingUpdated(drag).isEmpty && !state.dropActive)
        drag.draggingSourceOperationMask = .copy
        #expect(view.draggingUpdated(drag) == .copy)
        view.draggingExited(drag)
        #expect(!state.dropActive && !window.isVisible)
    }

    @Test func accessibleNetworkValueIncludesBothDirections() {
        var data = Readings()
        data.values[.upload] = 640_000
        data.values[.download] = 1_400_000
        let spoken = PluginID.network.islandReading(data)
        for key in [Field.download, .upload] {
            #expect(spoken.contains(key.title) && spoken.contains(data.string(key)))
        }
    }

    @Test func glassKeepsIslandActionsAccessibleWhenOpacityChanges() async throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let state = IslandPresentation()
        let geometry = IslandGeometry(screen: .init(x: 0, y: 0, width: 1440, height: 900), topInset: 32,
                                      leading: .init(x: 0, y: 868, width: 620, height: 32),
                                      trailing: .init(x: 820, y: 868, width: 620, height: 32),
                                      showLeft: true, showRight: true, showMetrics: true)
        state.geometry = geometry
        state.visible = true
        state.phase = .open
        state.trigger = { [weak state] in state?.phase = .pinned }
        state.dismiss = { [weak state] in state?.phase = .resting }
        var route: PanelRoute?
        state.jump = { route = $0 }
        let bounds = CGRect(origin: .zero, size: geometry.expandedFrame(shelf: IslandShelfLayout(model)).size)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let view = NSHostingView(rootView: IslandView(model: model, state: state).environment(\.accessibilityEnabled, true))
        view.sizingOptions = []
        window.contentView = view
        view.frame = bounds
        view.layoutSubtreeIfNeeded()

        func button(_ title: String, in view: NSView) -> AnyObject? {
            let elements = (view.accessibilityChildren() ?? []).map { $0 as AnyObject }
            return elements.first {
                $0.accessibilityRole?() == .button &&
                ($0.accessibilityLabel?() == title || $0.accessibilityTitle?() == title)
            }
        }
        @available(macOS 26, *)
        func frost(_ root: NSView) -> WindowFrost? {
            if let effect = root as? WindowFrost { return effect }
            for child in root.subviews { if let effect = frost(child) { return effect } }
            return nil
        }
        for value in [100, 70, 30, 0] {
            if state.phase == .resting { state.phase = .open }
            model.change { $0.islandOpacity = value; $0.islandFrost = 100 - value; $0.panelFrost = 17 }
            #expect(model.prefs.islandOpacity == value && model.prefs.panelOpacity == 100)
            try await Task.sleep(for: .milliseconds(100))
            view.layoutSubtreeIfNeeded()
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: bounds))
            view.cacheDisplay(in: bounds, to: image)
            if #available(macOS 26, *) {
                if value < 100 && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
                    let effect = try #require(frost(view))
                    #expect(effect.outline == .island(reach: geometry.shoulderReach))
                    #expect(abs(effect.alphaValue - CGFloat(100 - value) / 100) < 0.001)
                    #expect(effect.maskImage?.size == effect.bounds.size && effect.hitTest(.zero) == nil)
                } else { #expect(frost(view) == nil) }
            }
            let detail = try #require(button(L10n.format("UI.island.details", PluginID.network.title), in: view))
            route = nil
            _ = detail.accessibilityPerformPress?()
            #expect(route == .detail(.network))
            let control = try #require(button(L10n.text(value == 100 ? "UI.island.pin" : "UI.island.collapse"), in: view))
            _ = control.accessibilityPerformPress?()
            #expect(state.phase == (value == 100 ? .pinned : .resting))
            #expect(view.frame == bounds && !window.isVisible)
        }
    }

    @available(macOS 26, *)
    @Test func frostOnlyInExpandedIslandWithoutNotch() async throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        model.change { $0.islandOpacity = 0; $0.islandFrost = 100 }
        let state = IslandPresentation()
        let geometry = IslandGeometry(screen: .init(x: 0, y: 0, width: 1440, height: 900),
            topInset: 0, leading: nil, trailing: nil, showLeft: false, showRight: false,
            showMetrics: true, menuBarBottom: 874)
        #expect(!geometry.notched)
        state.geometry = geometry
        state.visible = true
        let bounds = CGRect(origin: .zero, size: geometry.expandedFrame(shelf: IslandShelfLayout(model)).size)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let view = NSHostingView(rootView: IslandView(model: model, state: state))
        view.sizingOptions = []
        window.contentView = view
        view.frame = bounds
        func find(_ root: NSView) -> [WindowFrost] {
            if let effect = root as? WindowFrost { return [effect] }
            return root.subviews.flatMap { find($0) }
        }
        for phase in [IslandPhase.open, .pinned, .resting] {
            state.phase = phase
            try await Task.sleep(for: .milliseconds(130))
            view.layoutSubtreeIfNeeded()
            let effects = find(view)
            #expect(!window.isVisible)
            let expected = phase.isOpen && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            #expect(effects.count == (expected ? 1 : 0))
            if let layer = effects.first {
                #expect(layer.outline == .island(reach: 0) && layer.alphaValue == 1)
                #expect(layer.maskImage?.size == layer.bounds.size)
            }
        }
    }

    @Test func verticalRowsGrowToThreeAndRespectVisibility() throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        model.change { prefs in
            for id in PluginID.metrics { prefs.show(id, at: .island, false) }
        }
        try #require(model.prefs.islandItems.isEmpty)
        let geometry = IslandGeometry(screen: .init(x: 0, y: 0, width: 1280, height: 800),
                                      topInset: 0, leading: nil, trailing: nil, showLeft: false,
                                      showRight: false, showMetrics: false, menuBarBottom: 774)
        @MainActor func frame() -> CGRect { geometry.expandedFrame(shelf: IslandShelfLayout(model)) }
        let empty = frame()
        #expect(model.shelf.countLabel == expectedLabel("0 项", "0 items"))
        #expect(empty == geometry.expanded && empty.maxY == 774)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        var previous = empty
        for index in 1...5 {
            board.clearContents()
            try #require(board.setString("Fixture \(index)", forType: .string))
            try #require(model.shelf.capture(from: board))
            if index == 1 { #expect(model.shelf.countLabel == expectedLabel("1 项", "1 item")) }
            if index == 2 { #expect(model.shelf.countLabel == expectedLabel("2 项", "2 items")) }
            let next = frame()
            #expect(next.maxY == empty.maxY && next.width == empty.width)
            if index <= 3 { #expect(next.height == empty.height + 40 + CGFloat(index) * 58) }
            else { #expect(next == previous) }
            previous = next
        }
        let ids = model.shelf.items.map(\.id)
        try #require(ids.count == 5)
        model.shown(.shelf, .island).wrappedValue = false
        #expect(frame() == empty && model.shelf.items.map(\.id) == ids)
        model.shown(.shelf, .island).wrappedValue = true
        #expect(frame() == previous)
        model.shelf.remove(ids[0])
        #expect(frame() == previous)
        model.shelf.remove(ids[1])
        #expect(frame() == previous)
        model.shelf.remove(ids[2])
        #expect(frame().height == empty.height + 40 + 2 * 58)
        model.shelf.remove(ids[3])
        #expect(frame().height == empty.height + 40 + 58)
        model.shelf.remove(ids[4])
        #expect(frame() == empty)
        try #require(model.shelf.capture(from: board))
        model.enabled(.shelf).wrappedValue = false
        #expect(frame() == empty && model.shelf.items.isEmpty)
    }

    @Test func wheelOverTextAndButtonsScrollsTheSameList() async throws {
        let model = AppModel()
        let board = NSPasteboard.withUniqueName()
        defer { model.stop(); board.releaseGlobally() }
        try #require(model.testing)
        for index in 1...8 {
            board.clearContents()
            if index == 7 {
                let thumb = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 8, bitsPerPixel: 32))
                let data = try #require(thumb.representation(using: .png, properties: [:]))
                try #require(board.setData(data, forType: .png))
            } else {
                try #require(board.setString("Line \(index) · a longer clipboard preview", forType: .string))
            }
            try #require(model.shelf.capture(from: board))
        }
        let state = IslandPresentation()
        state.visible = true
        state.phase = .pinned
        let geometry = IslandGeometry(screen: .init(x: 0, y: 0, width: 1280, height: 800),
                                      topInset: 0, leading: nil, trailing: nil, showLeft: false,
                                      showRight: false, showMetrics: !model.prefs.islandItems.isEmpty, menuBarBottom: 774)
        state.geometry = geometry
        let bounds = CGRect(origin: .zero, size: geometry.expandedFrame(shelf: IslandShelfLayout(model)).size)
        let window = NSWindow(contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let view = NSHostingView(rootView: IslandView(model: model, state: state))
        view.sizingOptions = []
        window.contentView = view
        view.frame = bounds
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(120))
        func scroller(_ root: NSView) -> NSScrollView? {
            if let scroll = root as? NSScrollView { return scroll }
            for child in root.subviews { if let found = scroller(child) { return found } }
            return nil
        }
        let scroll = try #require(scroller(view))
        let document = try #require(scroll.documentView)
        try #require(document.bounds.height > scroll.contentSize.height)
        let frame = scroll.convert(scroll.bounds, to: nil)
        let base = scroll.contentView.bounds.origin.y
        let thumbnail = try #require(view.hitTest(CGPoint(x: frame.minX + 25, y: frame.midY)))
        let title = try #require(view.hitTest(CGPoint(x: frame.minX + 85, y: frame.midY)))
        let buttons = try #require(view.hitTest(CGPoint(x: frame.maxX - 48, y: frame.midY)))
        #expect(thumbnail === title && thumbnail is any NSDraggingSource)
        #expect(buttons !== thumbnail)
        func wheel(x: CGFloat, delta: Int32) throws {
            let point = CGPoint(x: x, y: frame.midY)
            let hit = try #require(view.hitTest(point))
            // Local responder delivery only. Never post input to the desktop.
            let raw = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                           wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0))
            let event = try #require(NSEvent(cgEvent: raw))
            hit.scrollWheel(with: event)
        }
        try wheel(x: frame.minX + 65, delta: -158)
        try await Task.sleep(for: .milliseconds(200))
        let down = scroll.contentView.bounds.origin.y
        #expect(down > base + 58)
        try wheel(x: frame.maxX - 48, delta: 158)
        try await Task.sleep(for: .milliseconds(200))
        #expect(scroll.contentView.bounds.origin.y < down - 58)
        #expect(!window.isVisible && model.shelf.items.count == 8)
    }

    @Test func wheelFollowsLiveShelfMembershipAndFallback() async throws {
        let model = AppModel()
        try #require(model.testing)
        let board = NSPasteboard.withUniqueName()
        defer { model.stop(); board.releaseGlobally() }

        @MainActor func check(_ selection: ShelfGroup?, _ expected: ShelfGroup?) {
            let layout = IslandShelfLayout(model, selection: selection)
            let visible: ShelfGroup? = layout.entries.isEmpty ? nil : layout.group
            #expect(visible == expected)
            let markers: [ShelfGroup?] = [nil, .history, .saved]
            for rows in markers {
                let accepts = IslandShelfLayout.acceptsWheel(model, selection: selection, rows: rows)
                #expect(accepts == (expected != nil && rows == expected))
            }
        }

        check(nil, nil)
        board.clearContents()
        try #require(board.setString("Wheel group fixture", forType: .string))
        try #require(await model.shelf.record(from: board))
        let id = try #require(model.shelf.items.first?.id)
        check(.saved, .history)
        model.shelf.togglePin(id)
        check(.saved, .saved)
        check(.history, .history)
        check(nil, .saved)
        model.shelf.configure(true, active: false)
        check(nil, .history)
        model.shown(.shelf, .island).wrappedValue = false
        check(.history, nil)
        model.shown(.shelf, .island).wrappedValue = true
        check(.history, .history)
        model.shelf.remove(id, from: .history)
        check(.history, .saved)
        model.shelf.remove(id, from: .saved)
        check(.saved, nil)
        try #require(model.shelf.capture(from: board))
        check(.history, .saved)
        model.enabled(.shelf).wrappedValue = false
        check(.saved, nil)
        model.enabled(.shelf).wrappedValue = true
        check(.saved, nil)
    }

    @Test func panelRoutesWheelOnlyToTheVisibleShelf() async throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        let board = NSPasteboard.withUniqueName()
        let controller = IslandController(model)
        defer { controller.stop(); model.stop(); board.releaseGlobally() }
        for i in 1...14 {
            board.clearContents()
            if i == 7 {
                let image = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 8, bitsPerPixel: 32))
                let pixels = try #require(image.bitmapData)
                for i in 0..<16 { pixels[i] = UInt8(i * 17) }
                let png = try #require(image.representation(using: .png, properties: [:]))
                try #require(board.setData(png, forType: .png))
            } else {
                try #require(board.setString("Wheel fixture \(i)", forType: .string))
            }
            if i <= 8 { try #require(await model.shelf.record(from: board)) }
            else { try #require(model.shelf.capture(from: board)) }
        }

        let plan = IslandGeometry(screen: .init(x: 0, y: 0, width: 1440, height: 900), topInset: 32,
            leading: .init(x: 0, y: 868, width: 620, height: 32),
            trailing: .init(x: 820, y: 868, width: 620, height: 32),
            showLeft: false, showRight: false, showMetrics: !model.prefs.islandItems.isEmpty)
        let panel = controller.preparePanel()
        try #require(panel.styleMask.contains(.nonactivatingPanel) && !panel.isKeyWindow)
        panel.setFrame(plan.trigger, display: false)
        let view = try #require(panel.contentView as? IslandTrackingView)
        let state = view.rootView.state
        state.geometry = plan
        view.present()
        try #require(view.subviews.first is NSButton)
        let other = NSWindow(contentRect: plan.expanded, styleMask: .borderless, backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        defer { other.close() }

        // No WindowServer delivery in an offscreen test. Pass the local address
        // alongside an unposted wheel to the same handler used by IslandPanel.
        @MainActor func wheel(_ delta: Int32, units: CGScrollEventUnit = .pixel) throws -> NSEvent {
            let raw = try #require(CGEvent(scrollWheelEvent2Source: nil, units: units,
                wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0))
            return try #require(NSEvent(cgEvent: raw))
        }
        @MainActor func settle() async throws {
            panel.setFrame(try #require(state.panelFrame(for: model)), display: false)
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            view.layoutSubtreeIfNeeded()
        }
        @MainActor func scroller(in root: NSView) -> NSScrollView? {
            if let list = root as? NSScrollView, !list.isHiddenOrHasHiddenAncestor { return list }
            for child in root.subviews { if let list = scroller(in: child) { return list } }
            return nil
        }

        let probe = try wheel(-40)
        var previous: NSScrollView?
        var lastTitle = CGPoint.zero
        for group in [ShelfGroup.history, .saved] {
            state.shelfGroup = group
            state.phase = group == .history ? .open : .pinned
            state.visible = true
            if previous != nil {
                // The old document is still attached until SwiftUI updates.
                #expect(!view.handleShelfWheel(probe, from: panel, at: lastTitle))
            }
            view.present()
            try await settle()
            let layout = IslandShelfLayout(model, selection: state.shelfGroup)
            try #require(layout.group == group && layout.entries.count == (group == .history ? 8 : 6))
            let list = try #require(scroller(in: view))
            let document = try #require(list.documentView)
            try #require(document.bounds.height > list.contentSize.height)
            let rows = list.convert(list.bounds, to: nil)
            let title = CGPoint(x: rows.minX + 85, y: rows.midY)
            let thumbnail = CGPoint(x: rows.minX + 25, y: rows.midY)
            let button = CGPoint(x: rows.maxX - 48, y: rows.midY)
            let divider = CGPoint(x: rows.midX, y: rows.minY + IslandShelfLayout.rowHeight)
            let header = CGPoint(x: rows.minX + 60, y: rows.maxY + layout.headerHeight / 2)
            let drag = try #require(view.hitTest(thumbnail))
            let control = try #require(view.hitTest(button))
            #expect(view.hitTest(title) === drag && drag is any NSDraggingSource)
            #expect(drag.enclosingScrollView === list && control !== drag)
            let first = panel.firstResponder
            let unit: CGScrollEventUnit = group == .history ? .pixel : .line
            let step: Int32 = group == .history ? 80 : 3
            @MainActor func scroll(_ point: CGPoint, _ delta: Int32) async throws -> CGFloat {
                let event = try wheel(delta, units: unit)
                try #require(view.handleShelfWheel(event, from: panel, at: point))
                try await Task.sleep(for: .milliseconds(200))
                return list.contentView.bounds.origin.y
            }

            let oldOffset = previous?.contentView.bounds.origin
            let top = list.contentView.bounds.origin.y
            if previous != nil {
                // A fresh local address must not reassign old momentum to this group.
                let tail = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                    wheelCount: 1, wheel1: -10, wheel2: 0, wheel3: 0))
                tail.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)
                let sample = try #require(NSEvent(cgEvent: tail))
                #expect(!view.handleShelfWheel(sample, from: panel, at: title))
                #expect(list.contentView.bounds.minY == top)
            }
            // Reproduce a change of event.window mid-gesture without showing
            // a panel or posting an event. Test actual displacement both ways.
            let plate = try #require(view.testShelfBacking)
            #expect(!plate.isVisible && !plate.canBecomeKey && !plate.canBecomeMain)
            #expect(plate.isOpaque && abs(plate.alphaValue - 0.12) < 0.001 && !panel.isOpaque)
            #expect(plate.frame == panel.convertToScreen(rows))
            let local = plate.convertPoint(fromScreen: panel.convertPoint(toScreen: title))
            @MainActor func precise(_ delta: Int32, _ phase: CGScrollPhase) throws -> NSEvent {
                let raw = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                    wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0))
                raw.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
                return try #require(NSEvent(cgEvent: raw))
            }
            for delta: Int32 in [-1, 1] {
                for i in 0..<86 {
                    let sample = try precise(delta, i == 0 ? .began : i == 85 ? .ended : .changed)
                    let source = i == 0 ? panel : plate
                    let point = i == 0 ? title : local
                    try #require(view.handleShelfWheel(sample, deliveredTo: panel, from: source, at: point))
                }
                #expect(abs(list.contentView.bounds.minY - top - (delta < 0 ? 86 : 0)) < 1)
            }
            let begin = try precise(-1, .began)
            let changed = try precise(-1, .changed)
            let cancelled = try precise(-1, .cancelled)
            #expect(!view.handleShelfWheel(changed, deliveredTo: plate, from: nil, at: local))
            #expect(!view.handleShelfWheel(begin, deliveredTo: other, from: panel, at: title))
            #expect(!view.handleShelfWheel(begin, deliveredTo: panel, from: plate, at: .init(x: -20, y: -20)))
            try #require(view.handleShelfWheel(begin, deliveredTo: plate, from: plate, at: local))
            try #require(view.handleShelfWheel(changed, deliveredTo: plate, from: nil, at: .zero))
            try #require(view.handleShelfWheel(changed, deliveredTo: panel, from: plate, at: .zero))
            try #require(view.handleShelfWheel(cancelled, deliveredTo: plate, from: panel, at: title))
            #expect(!view.handleShelfWheel(changed, deliveredTo: plate, from: nil, at: local))
            #expect(abs(list.contentView.bounds.minY - top - 3) < 1)
            try #require(view.handleShelfWheel(begin, deliveredTo: plate, from: panel, at: title))
            #expect(!view.handleShelfWheel(changed, deliveredTo: plate, from: other, at: title))
            #expect(!view.handleShelfWheel(changed, deliveredTo: plate, from: nil, at: local))
            #expect(!view.handleShelfWheel(begin, deliveredTo: plate, from: panel, at: header))
            #expect(!view.handleShelfWheel(begin, deliveredTo: plate, from: nil, at: local))
            // A valid header start can continue through either local window.
            // A backing outside its own list still cannot start a new gesture.
            let beforeHeader = list.contentView.bounds.minY
            try #require(view.handleShelfWheel(begin, from: panel, at: header))
            #expect(view.handleShelfWheel(changed, deliveredTo: plate, from: nil, at: .zero))
            #expect(view.handleShelfWheel(changed, deliveredTo: panel, from: plate, at: local))
            #expect(abs(list.contentView.bounds.minY - beforeHeader - 3) < 1)
            #expect(view.handleShelfWheel(cancelled, deliveredTo: plate, from: panel, at: title))
            #expect(!view.handleShelfWheel(changed, from: panel, at: title))
            list.contentView.scroll(to: CGPoint(x: 0, y: top))
            list.reflectScrolledClipView(list.contentView)
            if group == .history {
                // A handled event does not imply movement. Deliver short precise
                // steps with a phase boundary and momentum, without posting input.
                for i in 0..<197 {
                    let delta: Int32 = (i == 160 || i == 196) ? 0 : -1
                    let raw = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                        wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0))
                    if i <= 160 {
                        let phase: CGScrollPhase = i == 0 ? .began : i == 160 ? .ended : .changed
                        raw.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
                    } else {
                        // Core Graphics momentum begin, continue, end.
                        raw.setIntegerValueField(.scrollWheelEventMomentumPhase, value: i == 161 ? 1 : i == 196 ? 3 : 2)
                    }
                    let sample = try #require(NSEvent(cgEvent: raw))
                    try #require(sample.hasPreciseScrollingDeltas && sample.scrollingDeltaY == CGFloat(delta))
                    try #require(view.handleShelfWheel(sample, from: panel, at: title))
                }
                let afterGesture = list.contentView.bounds.minY
                #expect(abs(afterGesture - top - 195) < 1)
                try await Task.sleep(for: .milliseconds(240))
                #expect(abs(list.contentView.bounds.minY - top - 195) < 1)
                // An actual scroller drag changes the origin independently of
                // wheel input. The next tick must start at the new position.
                list.contentView.scroll(to: CGPoint(x: 0, y: top + 100))
                list.reflectScrolledClipView(list.contentView)
                let reverse = try wheel(7)
                try #require(view.handleShelfWheel(reverse, from: panel, at: button))
                #expect(abs(list.contentView.bounds.minY - top - 93) < 1)
                list.contentView.scroll(to: CGPoint(x: 0, y: top))
                list.reflectScrolledClipView(list.contentView)
            }
            let upperEdge = try await scroll(title, step)
            #expect(abs(upperEdge - top) < 1)
            let down = try await scroll(thumbnail, -step)
            #expect(down > top)
            if group == .history {
                // A second delivery of the same pixel wheel would move about 160 pt.
                #expect(down - top > 40 && down - top < 120)
            }
            let up = try await scroll(button, step)
            #expect(up < down)
            let next = try await scroll(header, -step)
            #expect(next > up)
            let back = try await scroll(divider, step)
            #expect(back < next)
            let bottom = list.contentView.documentRect.maxY - list.contentView.bounds.height
            list.contentView.scroll(to: CGPoint(x: 0, y: bottom))
            list.reflectScrolledClipView(list.contentView)
            try #require(abs(list.contentView.bounds.origin.y - bottom) < 1)
            let lowerEdge = try await scroll(button, -step)
            #expect(abs(lowerEdge - bottom) < 1)
            list.contentView.scroll(to: CGPoint(x: 0, y: top))
            list.reflectScrolledClipView(list.contentView)
            // A coarse wheel uses the list's line height. An oversized step is
            // consumed at the lower limit without building up a reverse delay.
            let coarse = try wheel(-1, units: .line)
            try #require(!coarse.hasPreciseScrollingDeltas && list.verticalLineScroll > 0)
            try #require(view.handleShelfWheel(coarse, from: panel, at: header))
            #expect(abs(list.contentView.bounds.minY - top - list.verticalLineScroll) < 1)
            let overshoot = try wheel(-5000)
            try #require(view.handleShelfWheel(overshoot, from: panel, at: divider))
            #expect(abs(list.contentView.bounds.minY - bottom) < 1)
            let inward = try wheel(4)
            try #require(view.handleShelfWheel(inward, from: panel, at: title))
            #expect(abs(list.contentView.bounds.minY - bottom + 4) < 1)
            list.contentView.scroll(to: CGPoint(x: 0, y: top))
            list.reflectScrolledClipView(list.contentView)
            #expect(!panel.isKeyWindow && panel.firstResponder === first)
            if let previous, previous !== list { #expect(previous.contentView.bounds.origin == oldOffset) }

            for point in [CGPoint(x: rows.midX, y: rows.maxY + 45), CGPoint(x: 2, y: rows.midY),
                          CGPoint(x: rows.midX, y: rows.minY - 2)] {
                #expect(!view.handleShelfWheel(probe, from: panel, at: point))
            }
            #expect(!view.handleShelfWheel(probe, from: other, at: title))
            #expect(!view.handleShelfWheel(probe, from: nil, at: title))
            view.isHidden = true
            #expect(!view.handleShelfWheel(probe, from: panel, at: title))
            view.isHidden = false
            state.visible = false
            #expect(!view.handleShelfWheel(probe, from: panel, at: title))
            state.visible = true
            state.dropActive = true
            #expect(!view.handleShelfWheel(probe, from: panel, at: title))
            view.syncShelfBacking()
            #expect(view.testShelfBacking == nil)
            state.dropActive = false
            view.syncShelfBacking()
            #expect(view.testShelfBacking != nil && view.testShelfBacking !== plate)
            #expect(!view.handleShelfWheel(probe, deliveredTo: plate, from: panel, at: title))
            #expect(!view.handleShelfWheel(probe, deliveredTo: panel, from: plate, at: local))
            try #require(view.handleShelfWheel(begin, from: panel, at: title))
            previous = list
            lastTitle = title
        }

        // Remove and remount the shelf without replacing the tracking view.
        model.shown(.shelf, .island).wrappedValue = false
        #expect(!view.handleShelfWheel(probe, from: panel, at: lastTitle))
        try await settle()
        #expect(scroller(in: view) == nil && view.testShelfBacking == nil)
        model.shown(.shelf, .island).wrappedValue = true
        #expect(!view.handleShelfWheel(probe, from: panel, at: lastTitle))
        try await settle()
        let remounted = try #require(scroller(in: view))
        let start = remounted.contentView.bounds.origin.y
        try #require(view.handleShelfWheel(probe, from: panel, at: lastTitle))
        try await Task.sleep(for: .milliseconds(200))
        #expect(remounted.contentView.bounds.origin.y > start)
        state.phase = .resting
        #expect(!view.handleShelfWheel(probe, from: panel, at: lastTitle))
        #expect(!panel.isVisible && model.shelf.items.count == 14)
    }

    @Test func protectedContentHasDismissibleFeedbackEvenWithoutRows() throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        for count in 0...1 {
            if count == 1 {
                board.clearContents()
                try #require(board.setString("Fixture", forType: .string))
                try #require(model.shelf.capture(from: board))
            }
            let before = IslandShelfLayout(model)
            board.clearContents()
            try #require(board.setData(Data([1]), forType: .init("org.nspasteboard.ConcealedType")))
            #expect(!model.shelf.capture(from: board))
            #expect(model.shelf.message == L10n.text("Shelf.store.protected"))
            let warning = IslandShelfLayout(model)
            #expect(warning.height > before.height && warning.listHeight == before.listHeight)
            #expect(model.shelf.items.count == count)
            model.shelf.dismissMessage()
            #expect(IslandShelfLayout(model).height == before.height)
        }
    }
}

@MainActor private final class ShoulderDrag: NSObject, NSDraggingInfo {
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation = .copy
    var draggingLocation = CGPoint.zero
    var draggedImageLocation = CGPoint.zero
    nonisolated var draggedImage: NSImage? { nil }
    let draggingPasteboard = NSPasteboard.withUniqueName()
    var draggingSource: Any? { nil }
    var draggingSequenceNumber = 1
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?,
        classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
        using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}
