import AppKit
import SwiftUI
import Testing
import BarSpaceCore
import BarSpaceTransfer

/// Compose actual AppKit/SwiftUI content offscreen. Never select a display, capture the
/// desktop, activate another app or show a wipe overlay. Images stay under .build.
@Suite("原生视图离屏检查", .serialized)
@MainActor struct NativeLayoutTests {
    private var project: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    @discardableResult
    func draw<V: View>(_ screen: V, as filename: String, size: CGSize,
                       dark: Bool = true) async throws -> NSBitmapImageRep {
        let root = project.appendingPathComponent(".build/NativeViews", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let bounds = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        defer { window.contentView = nil; window.close() }
        let content = NSHostingView(rootView: screen
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, dark ? .dark : .light))
        content.sizingOptions = []
        content.frame = bounds
        window.contentView = content
        content.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        content.layoutSubtreeIfNeeded()
        #expect(!window.isVisible)
        #expect(content.frame == bounds)
        let image = try #require(content.bitmapImageRepForCachingDisplay(in: bounds))
        content.cacheDisplay(in: bounds, to: image)
        let bytes = try #require(image.representation(using: .png, properties: [:]))
        try bytes.write(to: root.appendingPathComponent(filename + ".png"), options: .atomic)
        #expect(image.pixelsWide >= Int(size.width) && image.pixelsHigh >= Int(size.height))
        #expect(bytes.count > 1_000)
        return image
    }

    @available(macOS 26, *)
    @Test func backgroundControlsAreIndependentAndPersist() async throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: folder) }
        let store = PreferencesRepository(directory: folder)
        let model = AppModel(sharing: SharingService(testing: true), verificationStorage: store)
        try #require(model.testing)
        defer { model.stop() }
        let bounds = CGRect(x: 0, y: 0, width: 534, height: 360)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let view = NSHostingView(rootView: BackgroundSettings(model: model, reduceTransparency: false)
            .environment(\.accessibilityEnabled, true))
        view.sizingOptions = []
        window.contentView = view
        view.frame = bounds
        func settle() async throws {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(90))
            view.layoutSubtreeIfNeeded()
        }
        func control(_ name: String) throws -> AnyObject {
            let nodes = (view.accessibilityChildren() ?? []).map { $0 as AnyObject }
            let matches = nodes.filter { $0.accessibilityIdentifier?() == "BarSpace." + name }
            try #require(matches.count == 1)
            return matches[0]
        }
        try await settle()
        for id in ["PanelOpacity", "PanelFrost", "IslandOpacity", "IslandFrost"] {
            let slider = try control(id)
            #expect(slider.accessibilityRole?() == .slider)
            let title = slider.accessibilityLabel?() ?? ""
            #expect(!title.isEmpty)
        }
        _ = try control("PanelClearFrost").accessibilityPerformPress?()
        try await settle()
        #expect(model.prefs.panelOpacity == 0 && model.prefs.panelFrost == 100)
        #expect(model.prefs.islandOpacity == 100 && model.prefs.islandFrost == 0)
        _ = try control("IslandClearFrost").accessibilityPerformPress?()
        try await settle()
        _ = try control("PanelRestoreGlass").accessibilityPerformPress?()
        try await settle()
        #expect(model.prefs.panelOpacity == 100 && model.prefs.panelFrost == 0)
        #expect(model.prefs.islandOpacity == 0 && model.prefs.islandFrost == 100)
        _ = try control("IslandOpacity").accessibilityPerformIncrement?()
        _ = try control("PanelFrost").accessibilityPerformIncrement?()
        try await settle()
        #expect(model.prefs.islandOpacity > 0 && model.prefs.islandFrost == 100)
        #expect(model.prefs.panelOpacity == 100 && model.prefs.panelFrost > 0)
        model.flush()
        #expect(try store.load() == model.prefs)
        let saved = model.prefs
        view.rootView = BackgroundSettings(model: model, reduceTransparency: true)
            .environment(\.accessibilityEnabled, true)
        try await settle()
        for id in ["PanelOpacity", "PanelFrost", "IslandOpacity", "IslandFrost",
                   "PanelClearFrost", "IslandRestoreGlass"] {
            let enabled = try control(id).isAccessibilityEnabled?()
            #expect(enabled == false)
        }
        #expect(model.prefs == saved && !window.isVisible)
        let app = NSApplication.shared
        let icon = app.applicationIconImage
        defer { app.applicationIconImage = icon }
        let sampleIcon: NSImage = try #require(NSImage(contentsOf: project.appendingPathComponent("App/Resources/BarSpace.icns")))
        app.applicationIconImage = sampleIcon
        model.change { p in
            p.panelOpacity = 0
            p.panelFrost = 100
            p.islandOpacity = 30
            p.islandFrost = 85
        }
        model.page = .general
        for dark in [false, true] {
            try await draw(SettingsRoot(model: model), as: dark ? "background-dark" : "background-light",
                           size: CGSize(width: dark ? 768 : 914, height: dark ? 536 : 706), dark: dark)
        }
    }

    @available(macOS 26, *)
    @Test func panelFrostIsBehindTheContentAtZeroOpacity() async throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let size = PanelSize()
        size.tip = 74
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 415)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        defer { window.contentView = nil; window.close() }
        let panel = PanelView(model: model, size: size, route: .overview, resize: { _ in })
        let view = NSHostingView(rootView: AnyView(panel))
        view.sizingOptions = []
        window.contentView = view
        view.frame = bounds
        func frost(_ root: NSView) -> WindowFrost? {
            if let effect = root as? WindowFrost { return effect }
            for child in root.subviews { if let effect = frost(child) { return effect } }
            return nil
        }
        func settle() async throws {
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(110))
            view.layoutSubtreeIfNeeded()
        }
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        for (opacity, strength) in [(0, 100), (0, 50), (30, 100), (100, 1)] {
            model.change { p in
                p.panelOpacity = opacity
                p.panelFrost = strength
                p.islandOpacity = 3
                p.islandFrost = 7
            }
            try await settle()
            if reduced {
                #expect(frost(view) == nil && model.prefs.panelFrost == strength)
                continue
            }
            let effect = try #require(frost(view))
            #expect(effect.blendingMode == .behindWindow && effect.state == .active)
            #expect(abs(effect.alphaValue - CGFloat(strength) / 100) < 0.001)
            #expect(effect.hitTest(.init(x: 80, y: 80)) == nil && !effect.isAccessibilityElement())
            #expect(effect.maskImage?.size == bounds.size && effect.outline == .panel(tip: 74))
            #expect(view.alphaValue == 1 && !window.isVisible)
        }
        size.tip = 311
        try await settle()
        let clipped = frost(view)?.outline
        if reduced { #expect(clipped == nil) }
        else { #expect(clipped == .panel(tip: 311)) }
        model.change { $0.panelFrost = 0; $0.panelOpacity = 0 }
        try await settle()
        #expect(frost(view) == nil)
        model.change { $0.panelFrost = 100 }
        view.rootView = AnyView(Color.clear.modifier(PanelSurface(shape: .init(tip: 311),
            opacity: 0, frost: 100, reduceTransparency: true)))
        try await settle()
        #expect(frost(view) == nil && model.prefs.panelFrost == 100)
    }

    @available(macOS 26, *)
    @Test func frostMasksTrackTipsAndShoulders() throws {
        let effect = WindowFrost(frame: CGRect(x: 0, y: 0, width: 400, height: 256))
        func coverage(_ outline: WindowFrost.Outline) throws -> NSBitmapImageRep {
            effect.configure(outline, strength: 100)
            effect.layoutSubtreeIfNeeded()
            let mask = try #require(effect.maskImage)
            let data = try #require(mask.tiffRepresentation)
            return try #require(NSBitmapImageRep(data: data))
        }
        let left = try coverage(.panel(tip: 70))
        let scale = left.pixelsWide / 400
        #expect(scale > 0)
        func opaque(_ image: NSBitmapImageRep, _ x: Int, _ y: Int) -> Bool {
            (image.colorAt(x: x * scale, y: y * scale)?.alphaComponent ?? 0) > 0.95
        }
        #expect(opaque(left, 70, 4) && !opaque(left, 280, 4))
        let right = try coverage(.panel(tip: 280))
        #expect(!opaque(right, 70, 4) && opaque(right, 280, 4))
        let island = try coverage(.island(reach: 9))
        #expect(opaque(island, 160, 75) && !opaque(island, 4, 70))
        #expect(!opaque(island, 10, 254) && opaque(island, 200, 254))
        let plain = try coverage(.island(reach: 0))
        #expect(opaque(plain, 4, 70) && !opaque(plain, 1, 254))
    }

    @Test func updateChannelAlignsWithTrailingEdge() async throws {
        let suite = "app.barspace.test.alignment." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let updates = SoftwareUpdates()
        updates.configureForVerification(defaults)
        func picker(_ view: NSView) -> NSSegmentedControl? {
            if let control = view as? NSSegmentedControl { return control }
            for child in view.subviews { if let found = picker(child) { return found } }
            return nil
        }
        for (width,track) in [(CGFloat(610),UpdateTrack.stable),(CGFloat(520),.daily)] {
            updates.select(track)
            let frame = NSRect(x: 0, y: 0, width: width, height: 455)
            let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.contentView = nil; window.close() }
            let view = NSHostingView(rootView: VStack {
                AboutSettings(updates: updates)
            }.padding(24).frame(width: width, height: frame.height))
            view.sizingOptions = []
            window.contentView = view
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(90))
            view.layoutSubtreeIfNeeded()
            let control = try #require(picker(view))
            let edge = control.convert(control.alignmentRect(forFrame: control.frame), from: control.superview)
            let right = control.convert(edge, to: view).maxX
            // About inset plus SettingSection's content padding. Check the real
            // control, so centering it in a larger wrapper cannot pass.
            #expect(abs(right - (width - 24 - 14)) <= 1.0)
            #expect(control.selectedSegment == UpdateTrack.allCases.firstIndex(of: track))
            #expect(!window.isVisible)
        }
    }

    @Test func localPluginViews() async throws {
        let app = NSApplication.shared
        let original = app.applicationIconImage
        let icon: NSImage = try #require(NSImage(contentsOf: project.appendingPathComponent("App/Resources/BarSpace.icns")))
        app.applicationIconImage = icon
        defer { app.applicationIconImage = original }
        let model = AppModel()
        try #require(model.testing)
        model.change { $0.setEnabled(.wechat, false); $0.setEnabled(.wipe, false) }
        model.community.start()
        defer { model.stop() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = try PluginExample.export(to: root)
        let clock = try await model.community.prepare(folder, replacing: nil)
        let candidate = PluginCandidate(plugin: clock, folder: URL(fileURLWithPath: "/Examples/WorldClock"), replacing: nil)
        try await draw(PluginConfirmation(candidate: candidate) {}.background(Color(nsColor: .windowBackgroundColor)), as: "PluginReview",
                       size: CGSize(width: 410, height: 340), dark: false)
        model.community.confirm(clock, replacing: nil)
        let deadline = ContinuousClock.now + .seconds(5)
        while !model.community.pending.isEmpty && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        try #require(model.community.menu.first?.text.hasPrefix("TYO ") == true)
        model.page = .plugins
        for size in [CGSize(width: 768, height: 536), CGSize(width: 914, height: 706), CGSize(width: 1140, height: 760)] {
            try await draw(SettingsRoot(model: model), as: "Community-\(Int(size.width))", size: size, dark: size.width == 768)
        }
        model.page = .menu
        try await draw(SettingsRoot(model: model), as: "WorldClockMenu", size: .init(width: 914, height: 706), dark: false)
    }

    @Test func emptyPluginResults() async throws {
        let app = NSApplication.shared
        let original = app.applicationIconImage
        let icon: NSImage = try #require(NSImage(contentsOf: project.appendingPathComponent("App/Resources/BarSpace.icns")))
        app.applicationIconImage = icon
        defer { app.applicationIconImage = original }
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        model.change { prefs in
            prefs.setEnabled(.wipe, false)
            prefs.setEnabled(.wechat, false)
        }
        model.page = .plugins
        let root = project.appendingPathComponent(".build/NativeViews")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for size in [CGSize(width: 768, height: 536), CGSize(width: 914, height: 706), CGSize(width: 1140, height: 760)] {
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.contentView = nil; window.close() }
            let dark = size.width == 768
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let view = NSHostingView(rootView: SettingsRoot(model: model)
                .environment(\.accessibilityEnabled, true)
                .environment(\.colorScheme, dark ? .dark : .light))
            view.sizingOptions = []
            window.contentView = view
            func render() async throws -> NSBitmapImageRep {
                view.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(100))
                let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: image)
                return image
            }
            func subviews(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap { subviews($0) } }
            _ = try await render()
            let picker = try #require(subviews(view).compactMap { $0 as? NSSegmentedControl }.first)
            #expect(window.makeFirstResponder(picker))
            let controls = (view.accessibilityChildren() ?? []).compactMap { $0 as? any NSAccessibilityProtocol }
            let groupControl = try #require(controls.first { $0.accessibilityRole() == .radioGroup })
            let segments = (groupControl.accessibilityChildren() ?? []).compactMap { $0 as? any NSAccessibilityProtocol }
            let setup = try #require(segments.first {
                $0.accessibilityTitle() == PluginFilter.setup.title || $0.accessibilityLabel() == PluginFilter.setup.title
            })
            _ = setup.accessibilityPerformPress()
            let image = try await render()
            let data = try #require(image.representation(using: .png, properties: [:]))
            try data.write(to: root.appendingPathComponent("PluginsEmpty-\(Int(size.width)).png"), options: .atomic)

            // AppKit reports screen coordinates. Exclude the sidebar, divider and 12 pt gap below the filter.
            let top = window.convertToScreen(picker.convert(picker.bounds, to: nil)).minY - 12
            let nodes = (view.accessibilityChildren() ?? []).map { $0 as AnyObject }
            let title = L10n.text("Settings.plugins.showAll")
            let show = try #require(nodes.first { $0.accessibilityRole?() == .button && $0.accessibilityLabel?() == title })
            let button = try #require(show.accessibilityFrame?())
            let label = try #require(nodes.filter { $0.accessibilityRole?() == .staticText }
                .compactMap { $0.accessibilityFrame?() }.first { $0.maxY < top })
            let group = label.union(button)
            #expect(abs(group.midX - (window.frame.minX + 175 + window.frame.maxX) / 2) < 2)
            #expect(abs(group.midY - (window.frame.minY + top) / 2) < 4)
            _ = show.accessibilityPerformPress?()
            _ = try await render()
            #expect(picker.selectedSegment == PluginFilter.allCases.firstIndex(of: .all))
            #expect(subviews(view).contains { $0 is NSScrollView })
            #expect(!window.isVisible)
        }
    }

    @Test func networkPeriodsAndDetails() async throws {
        let app = NSApplication.shared
        let original = app.applicationIconImage
        let icon: NSImage = try #require(NSImage(contentsOf: project.appendingPathComponent("App/Resources/BarSpace.icns")))
        app.applicationIconImage = icon
        defer { app.applicationIconImage = original }
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let end = Calendar.current.startOfDay(for: Date()).addingTimeInterval(13 * 3600 + 125)
        var history = History(), live = Readings()
        for t in 0...60 {
            live[.upload] = Double((t * 13) % 7 + 1) * 150_000
            live[.download] = Double((t * 17) % 31 + 3) * 110_000
            history.add(live, at: Double(t), enabled: [.network])
        }
        model.setBatteryPreview(live, history: history)
        let art = BarDrawing(model.prefs, live, history)
        let cell = try #require(art.geometry.cell(for: .network))
        for y: CGFloat in [2, 19] { #expect(cell.plugin(at: y) == .network) }
        model.panel = .detail(.network)
        for i in 0...500 {
            model.previewUsage(NetworkSample(date: end.addingTimeInterval(Double((i - 500) * 60)),
                uptime: Double(i * 60), counters: ["en0": .init(UInt64(i) * 1_230_457, UInt64(i) * 38_500_010)]))
        }
        for period in UsagePeriod.allCases {
            model.binding(\.usagePeriod).wrappedValue = period
            let report = model.usageReport()
            #expect(report.summary.total == 19_865_233_500 && report.summary.partial)
            let size = PanelSize()
            let view = PanelView(model: model, size: size, route: .detail(.network), resize: { _ in })
            size.height = ceil(NSHostingView(rootView: view.contents.frame(width: 400)).fittingSize.height) + 7
            #expect(size.height < 570)
            try await draw(view, as: "Network-" + period.rawValue, size: .init(width: 400, height: size.height),
                           dark: period == .week || period == .last24Hours)
        }
        model.go(.plugin(.network))
        model.panel = nil
        #expect(model.settingsBack == nil && model.page == .plugin(.network))
        try await draw(SettingsRoot(model: model), as: "Network-month-details", size: .init(width: 768, height: 536))
        model.binding(\.usagePeriod).wrappedValue = .last24Hours
        try await draw(SettingsRoot(model: model), as: "Network-hour-details", size: .init(width: 914, height: 706), dark: false)
    }

    @Test func batteryPowerSamples() async throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        var data = Readings()
        data.battery.present = true
        data.battery.plugged = true
        data.battery.state = .paused
        data.battery.charge = .init(value: 100, supported: [80, 85, 90, 95, 100])
        data.battery.inputWatts = 85.4
        data.battery.adapterWatts = 100
        data.battery.contract = AdapterContract(millivolts: 20000, milliamps: 5000)
        data.battery.loadWatts = 68.9
        data[.level] = 95
        data[.health] = 91
        data[.batteryTemperature] = 33.1
        data[.cycles] = 111
        for source in ["Idle", "Mixed", "Charging", "Supplement", "Missing", "First"] {
            var history = History()
            data.battery.charge = .init(value: source == "Charging" ? 80 : 100, supported: [80, 85, 90, 95, 100])
            data[.level] = source == "Charging" ? 74 : 95
            data[.batteryTemperature] = source == "Charging" ? 33.2 : 33.1
            for t in 0...60 {
                if ["Supplement", "Missing", "First"].contains(source) {
                    data[.level] = 50
                    data.battery.minutesToFull = nil
                    data.battery.inputWatts = 66.43
                    data.battery.loadWatts = 79.521
                    data.battery.adapterWatts = 70
                    data.battery.contract = AdapterContract(millivolts: 20000, milliamps: 3500)
                    data.battery.state = .drawingWhileConnected
                    data.battery.confirmedLoadDeficit = source != "Missing"
                    if source == "Missing" {
                        data.battery.contract = nil
                        data.battery.state = .reportedCharging
                        data[.watts] = nil
                    } else if source == "First" {
                        data[.watts] = t == 60 ? -13.091 : nil
                    } else {
                        data[.watts] = t < 18 ? 0.495 : t < 45 ? -17.097 : -13.091
                    }
                } else if source == "Charging" {
                    data.battery.state = .charging
                    data.battery.minutesToFull = 104
                    data.battery.inputWatts = 82
                    data.battery.loadWatts = 78
                    let ripple = sin(Double(t) / 3) + 0.4 * cos(Double(t))
                    data[.watts] = switch t {
                    case 0...7: 0
                    case 8...18: 4 + ripple
                    case 19...36: 13.5 + ripple
                    case 60: 9.2
                    default: 9 + ripple
                    }
                } else if source == "Idle" || t < 28 { data[.watts] = 0 }
                else if t < 34 { data[.watts] = nil }
                else {
                    data.battery.state = .charging
                    data.battery.minutesToFull = 22
                    data[.watts] = 16 + sin(Double(t) / 4) * 2
                }
                history.add(data, at: Double(t), enabled: [.battery])
            }
            model.setBatteryPreview(data, history: history)
            let size = PanelSize()
            let view = PanelView(model: model, size: size, route: .detail(.battery), resize: { _ in })
            let measure = NSHostingView(rootView: view.contents.frame(width: 400))
            let h = ceil(measure.fittingSize.height) + 7
            size.height = h
            try await draw(view, as: "BatteryPower" + source, size: .init(width: 400, height: h),
                           dark: ["Mixed", "Missing", "Charging"].contains(source))
            if source == "Charging" {
                try await draw(view, as: "BatteryPowerChargingLight", size: .init(width: 400, height: h), dark: false)
            }
        }
    }

    /// Render both clickable rows and their panels from one deterministic sample.
    /// The prototype never reads personal preferences, chat or clipboard content.
    @Test func pairedMenuAndDetailsMatchOneSample() async throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        var history = History(), data = Readings()
        data.battery.present = true
        data.battery.plugged = false
        data.battery.state = .onBattery
        data.battery.runtimeMinutes = 385
        data[.health] = 93
        data[.level] = 82
        data[.cpuTemperature] = 46
        data[.cpuSystem] = 5
        data[.cpuUser] = 13
        data[.cpuIdle] = 82
        data[.upload] = 256_000
        data[.download] = 3_200_000
        data[.memoryPressure] = Double(MemoryPressure.normal.rawValue)
        data.memoryCapacity = 32 * 1_073_741_824
        data[.memoryUsed] = 21.76 * 1_073_741_824
        data[.memoryFree] = 10.24 * 1_073_741_824
        data[.memoryRemaining] = 32
        data[.swap] = 0
        data.cpuSensorLabel = L10n.format("Core.sampler.sensors", 8)
        for i in 0...60 {
            let t = Double(i)
            let bump = (21...26).contains(i) ? 25.0 : 0.0
            data[.cpuLoad] = i == 60 ? 18 : 18 + 7 * sin(t / 4) + 3 * cos(t) + bump
            data[.memoryLoad] = i == 60 ? 68 : 64 + 2 * sin(t / 5) + 3 * t / 60
            history.add(data, at: t, enabled: [.cpu, .memory, .network, .battery])
        }
        model.setBatteryPreview(data, history: history)
        let art = BarDrawing(model.prefs, data, history)
        let cell = try #require(art.geometry.cell(for: .cpu))
        #expect(cell.plugin(at: cell.frame.minY + 2) == .cpu)
        #expect(cell.plugin(at: cell.frame.maxY - 2) == .memory)
        let folder = project.appendingPathComponent(".build/NativeViews", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, id) in [("MenuStrip", PluginID?.none), ("MenuTop", PluginID.cpu), ("MenuBottom", PluginID.memory)] {
            let png = art.image(selected: id, preview: true, zoom: 9)
            let input = try #require(png.tiffRepresentation)
            let rep = try #require(NSBitmapImageRep(data: input))
            try #require(rep.pixelsWide >= 900)
            let encoded = try #require(rep.representation(using: .png, properties: [:]))
            try encoded.write(to: folder.appendingPathComponent(name + ".png"), options: .atomic)
        }
        for id in [PluginID.cpu, .memory] {
            let size = PanelSize()
            let view = PanelView(model: model, size: size, route: .detail(id), resize: { _ in })
            size.height = ceil(NSHostingView(rootView: view.contents.frame(width: 400)).fittingSize.height) + 7
            try await draw(view, as: "Paired-" + id.rawValue, size: .init(width: 400, height: size.height), dark: false)
        }
    }

    @Test func sleepModeAndCompactIsland() async throws {
        let driver = TestAwakePower()
        let service = AwakeController(power: driver, lid: { .sleepsOnClose })
        let model = AppModel(verificationAwake: service)
        defer { model.stop() }
        try #require(model.testing)
        model.start()
        model.page = .plugin(.awake)
        model.enabled(.awake).wrappedValue = true
        model.change { $0.awakeMinutes = 120 }
        try await draw(SettingsRoot(model: model), as: "SleepSettings", size: .init(width: 914, height: 706), dark: false)
        let minimal = IslandGeometry(screen: .init(x: 0, y: 0, width: 1280, height: 800), topInset: 0,
            leading: nil, trailing: nil, showLeft: false, showRight: false, showMetrics: false, menuBarBottom: 776)
        let state = IslandPresentation()
        state.phase = .pinned
        state.visible = true
        state.geometry = minimal
        model.change { p in for id in PluginID.metrics { p.show(id, at: .island, false) } }
        let noMetrics = minimal.expandedFrame(shelf: IslandShelfLayout(model))
        try await draw(IslandView(model: model, state: state), as: "IslandActions", size: noMetrics.size)
        for name in ["Ready", "Invalid", "Active", "Display"] {
            if name == "Invalid" { model.editAwakeDuration("1441") }
            if name == "Active" { model.editAwakeDuration(nil); model.toggleAwake() }
            if name == "Display" {
                model.toggleAwake()
                model.change { $0.awakeMode = .display; $0.awakeMinutes = 0 }
                model.toggleAwake()
            }
            let size = PanelSize()
            let view = PanelView(model: model, size: size, route: .detail(.awake), resize: { _ in })
            let measure = NSHostingView(rootView: view.contents.frame(width: 400))
            size.height = ceil(measure.fittingSize.height) + 7
            #expect(size.height < 610)
            try await draw(view, as: "Sleep" + name, size: .init(width: 400, height: size.height), dark: name != "Ready")
        }
        #expect(driver.acquired == [.system, .display])
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        for item in 1...6 {
            board.clearContents()
            try #require(board.setString("BarSpace • \(item)", forType: .string))
            try #require(model.shelf.capture(from: board))
        }
        let full = minimal.expandedFrame(shelf: IslandShelfLayout(model))
        try await draw(IslandView(model: model, state: state), as: "IslandOnlyShelf", size: full.size)
        let summary = PanelSize()
        let overview = PanelView(model: model, size: summary, route: .overview, resize: { _ in })
        summary.height = ceil(NSHostingView(rootView: overview.contents.frame(width: 400)).fittingSize.height) + 7
        try await draw(overview, as: "OverviewTools", size: .init(width: 400, height: summary.height))
    }

    @Test func actualNativeLayouts() async throws {
        let app = NSApplication.shared
        let originalIcon = app.applicationIconImage
        if let icon = NSImage(contentsOf: project.appendingPathComponent("App/Resources/BarSpace.icns")) {
            app.applicationIconImage = icon
        }
        defer { app.applicationIconImage = originalIcon }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally(); try? FileManager.default.removeItem(at: directory) }
        let store = try TransferStore(root: directory)
        let model = AppModel(sharingService: SharingService(verificationStore: store, board: board))
        try #require(model.testing)
        model.start()
        defer { model.stop() }
        if ProcessInfo.processInfo.environment["BARSPACE_FULL_HISTORY"] == "1" {
            // Optional evidence run. Never pre-fill a live graph with artificial data.
            let timeout = ContinuousClock.now + .seconds(75)
            while (model.history[.cpuLoad].count < 53 || model.history[.download].count < 53)
                    && ContinuousClock.now < timeout {
                try await Task.sleep(for: .seconds(1))
            }
            try #require(model.history[.cpuLoad].count >= 53 && model.history[.download].count >= 53)
        } else { try await Task.sleep(for: .milliseconds(1400)) }

        let normal = CGSize(width: 914, height: 706)
        try await draw(SettingsRoot(model: model), as: "Menu", size: normal)
        model.page = .about
        let suiteName = "app.barspace.test.about." + UUID().uuidString
        let isolated = try #require(UserDefaults(suiteName: suiteName))
        defer { isolated.removePersistentDomain(forName: suiteName) }
        model.updates.configureForVerification(isolated, installed: .daily)
        try await draw(SettingsRoot(model: model), as: "About", size: normal, dark: false)
        try await draw(SettingsRoot(model: model), as: "AboutNarrow", size: CGSize(width: 768, height: 536))
        model.page = .plugins
        try await draw(SettingsRoot(model: model), as: "Plugins", size: normal)
        model.page = .plugin(.wechat)
        try await draw(SettingsRoot(model: model), as: "WeChat", size: CGSize(width: 914, height: 900))
        model.page = .menu
        model.menuEditor = .pairs
        model.change { prefs in
            prefs.pair(.network, .disk)
        }
        try await draw(SettingsRoot(model: model), as: "Pairs", size: normal, dark: false)
        model.change {
            $0.lines[.network]?.unit = .full
            $0.lines[.disk]?.unit = .full
        }
        try await draw(SettingsRoot(model: model), as: "PairsNarrow", size: CGSize(width: 768, height: 580))
        model.change {
            $0.lines[.network]?.unit = .compact
            $0.lines[.disk]?.unit = .compact
        }
        model.menuEditor = .individual
        model.editMetric = .battery
        model.change { prefs in
            prefs.singles[.battery]?.dial.inner = .field(.health)
            prefs.singles[.battery]?.dial.center = .field(.level)
            prefs.singles[.battery]?.dial.top = .field(.batteryTemperature)
            prefs.singles[.battery]?.dial.bottom = .field(.limit)
        }
        try await draw(SettingsRoot(model: model), as: "BatteryStyle", size: normal)
        model.page = .island
        model.change {
            $0.island.left = IslandContent(.cpu)
            $0.island.right = IslandContent(.battery)
        }
        try await draw(SettingsRoot(model: model), as: "IslandSettings", size: CGSize(width: 768, height: 536))

        model.islandHasNotch = false
        model.islandInfo = L10n.text("UI.island.overlay")
        model.change { $0.island.allowWithoutNotch = true }
        try await draw(SettingsRoot(model: model), as: "NoNotchSettings", size: normal, dark: false)
        model.page = .plugin(.wipe)
        model.enabled(.wipe).wrappedValue = false
        try await draw(SettingsRoot(model: model), as: "WipeDisabled", size: CGSize(width: 768, height: 536))
        model.enabled(.wipe).wrappedValue = true
        try await draw(SettingsRoot(model: model), as: "WipePermissions", size: normal, dark: false)
        try await draw(SettingsRoot(model: model), as: "WipePermissionsNarrow", size: CGSize(width: 768, height: 706))
        try await draw(SettingsRoot(model: model), as: "WipePermissionsWide", size: CGSize(width: 1140, height: 760))
        model.islandHasNotch = true
        let state = IslandPresentation()
        let profile = IslandGeometry(screen: .init(x: 0, y: 0, width: 1512, height: 982), topInset: 32,
            leading: .init(x: 0, y: 950, width: 663, height: 32),
            trailing: .init(x: 848, y: 950, width: 664, height: 32),
            showLeft: true, showRight: true, showMetrics: true)
        state.geometry = profile
        state.phase = .open
        state.visible = true
        let originalAwake = model.prefs.plugins[.awake]
        model.enabled(.awake).wrappedValue = true
        model.shown(.awake, .island).wrappedValue = true
        try #require(model.prefs.action(.shelf, at: .island) == .shelf)
        try #require(model.prefs.action(.wipe, at: .island) == .chooseDuration)
        try #require(model.prefs.action(.awake, at: .island) == .keepAwake)
        let island = IslandView(model: model, state: state)
        let empty = profile.expandedFrame(shelf: IslandShelfLayout(model))
        #expect(profile.interactionFrame(in: empty) == profile.expanded)
        #expect(empty == profile.expandedSurface)
        try await draw(island, as: "Island", size: empty.size)
        let shelfBoard = NSPasteboard.withUniqueName()
        defer { shelfBoard.releaseGlobally() }
        try #require(shelfBoard.setString("BarSpace · Notes", forType: .string))
        try #require(model.shelf.capture(from: shelfBoard))
        let file = directory.appendingPathComponent("Example.txt")
        try Data("Example".utf8).write(to: file)
        try #require(model.shelf.acceptFiles([file]))
        state.phase = .pinned
        let filled = profile.expandedFrame(shelf: IslandShelfLayout(model))
        #expect(filled.maxY == empty.maxY && filled.height > empty.height)
        try await draw(island, as: "IslandShelf", size: filled.size)
        model.change { $0.plugins[.awake] = originalAwake }
        model.page = .plugin(.shelf)
        try await draw(SettingsRoot(model: model), as: "ShelfSettings", size: normal, dark: false)
        model.shelf.chooseRecording(true)
        for sample in ["海盐蓝 · #619BCB", "天晴时沿木栈道向北走，灯塔在左手边。",
                       "https://example.org/spring", "周五下午三点，在海边书店碰面。记得带上相机。",
                       "周末拍摄清单\n相机、备用电池、三脚架、偏振镜和地图"] {
            shelfBoard.clearContents()
            try #require(shelfBoard.setString(sample, forType: .string))
            let accepted = await model.shelf.record(from: shelfBoard)
            try #require(accepted)
        }
        let recent = profile.expandedFrame(shelf: IslandShelfLayout(model))
        #expect(recent.height == filled.height + IslandShelfLayout.rowHeight && recent.maxY == filled.maxY)
        #expect(profile.expandedFrame(shelf: IslandShelfLayout(model, selection: .saved)) == filled)
        let marked = try #require(model.shelf.items.first?.id)
        model.shelf.togglePin(marked)
        #expect(IslandShelfLayout(model).entries.first?.id == marked)
        #expect(IslandShelfLayout(model, selection: .saved).entries.first?.id == marked)
        try await draw(island, as: "ClipboardIsland", size: recent.size)
        state.shelfGroup = .saved
        try await draw(island, as: "ClipboardSaved", size: recent.size)
        state.shelfGroup = nil
        try await draw(SettingsRoot(model: model), as: "ClipboardSettings", size: normal, dark: false)
        let clipboardSize = PanelSize()
        let clipboardPanel = PanelView(model: model, size: clipboardSize, route: .detail(.shelf), resize: { _ in })
        clipboardSize.height = min(650, ceil(NSHostingView(rootView: clipboardPanel.contents.frame(width: 400)).fittingSize.height) + 7)
        try await draw(clipboardPanel, as: "ClipboardPanel", size: .init(width: 400, height: clipboardSize.height))
        model.shelf.clear()
        let wipe = WipeDisplay()
        wipe.seconds = 57
        wipe.pressedAt = ProcessInfo.processInfo.systemUptime - WipeSession.holdInterval * 0.4
        try await draw(WipeCountdown(display: wipe), as: "WipeLayout", size: .init(width: 460, height: 260))
        for page: PanelRoute in [.overview, .detail(.battery), .detail(.network)] {
            let panelSize = PanelSize()
            let view = PanelView(model: model, size: panelSize, route: page, resize: { _ in })
            let measure = NSHostingView(rootView: view.contents.frame(width: 400))
            let height = ceil(measure.fittingSize.height) + 7
            panelSize.height = height
            try await draw(view, as: "Panel-" + (page.plugin?.rawValue ?? "overview"),
                           size: CGSize(width: 400, height: height))
            if page == .overview {
                try await draw(view, as: "Panel-overview-light", size: .init(width: 400, height: height), dark: false)
            }
        }
    }
}
