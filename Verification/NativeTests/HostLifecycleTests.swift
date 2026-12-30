import AppKit
import SwiftUI
import Testing
import BarSpaceCore
import BarSpaceSystem

private final class CursorEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String] = []
    var events: [String] { lock.withLock { values } }
    func append(_ value: String) { lock.withLock { values.append(value) } }
    func clear() { lock.withLock { values.removeAll() } }
}

/// Only the host's navigation, observations and sensor stream. No actual windows or system actions.
@MainActor private final class HostObserver: AppActions {
    var openings = 0
    var routes: [PanelRoute] = []
    var wipes: [WipeDuration] = []
    var notices: [IslandNotice] = []
    var changes = 0
    var samples = 0

    func openSettings() { openings += 1 }
    func showPermissionDrag(_ destination: String) { Issue.record("本组导航不应打开权限浮条") }
    func showPanel(_ route: PanelRoute) { routes.append(route) }
    func showPreview(_ route: PanelRoute, from anchor: MenuAnchor) { routes.append(route) }
    func movePreview(_ route: PanelRoute, to anchor: MenuAnchor) {}
    func hidePanel() {}
    func startWipe(_ duration: WipeDuration) { wipes.append(duration) }
    func didSample() { samples += 1 }
    func changedPreferences(from previous: Preferences) { changes += 1 }
    func notice(_ info: IslandNotice) { notices.append(info) }

    func waitForSample(after count: Int) async throws {
        let end = ContinuousClock.now + .seconds(5)
        while samples <= count, ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(samples > count)
    }
}

// AppKit orders a parent window when presenting a sheet, even if never shown.
// Keep the test window outside every display, including after layout changes.
@MainActor private final class UsageTestWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func beginSheet(_ sheetWindow: NSWindow, completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil) {
        sheetWindow.alphaValue = 0
        sheetWindow.ignoresMouseEvents = true
        let origin = frame.origin
        super.beginSheet(sheetWindow, completionHandler: handler)
        // beginSheet can recenter the parent regardless of constrainFrameRect.
        setFrameOrigin(origin)
        sheetWindow.setFrameOrigin(origin)
    }
}

@Suite("宿主导航与采样生命周期", .serialized)
@MainActor struct HostLifecycleTests {
    @Test func usageHandoffReloadsFlushedHistoryOnce() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = PreferencesRepository(directory: directory)
        var prefs = Preferences()
        prefs.usagePeriod = .last24Hours
        prefs.setEnabled(.network, false)
        try repo.save(prefs)
        var writer: NetworkUsage? = NetworkUsage(directory: directory)
        let now = Date()
        writer?.record(.init(date: now.addingTimeInterval(-30), uptime: 10, counters: ["en0": .init(1, 2)]))
        writer?.record(.init(date: now, uptime: 40, counters: ["en0": .init(21, 32)]))
        let model = AppModel(sharing: SharingService(testing: true), verificationStorage: repo)
        defer { model.stop() }
        #expect(model.usageProblem == .busy)
        #expect(!model.setBackgroundUsage(true))
        model.start()
        try await Task.sleep(for: .milliseconds(150))
        #expect(model.usageProblem == .busy)
        writer?.interrupt()
        writer = nil
        let limit = ContinuousClock.now + .seconds(3)
        while model.usageProblem == .busy && ContinuousClock.now < limit {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(model.usageProblem == nil)
        #expect(model.usageReport().summary.total == 50)
        #expect(NetworkUsage(directory: directory).problem == .busy)
        model.clearUsage()
        #expect(!model.usageReport().summary.recorded)
    }

    @Test func networkPanelAccessibilityAndSettings() async throws {
        _ = NSApplication.shared
        let model = AppModel()
        let host = HostObserver()
        model.actions = host
        let controller = PanelController(model)
        defer { controller.close(); model.stop() }
        let screen = try #require(NSScreen.screens.first)
        let anchor = MenuAnchor(screen: screen, column: .init(x: screen.visibleFrame.midX, y: screen.visibleFrame.maxY + 2,
                                                              width: 35, height: 22))
        let panel = controller.prepare(.detail(.network), anchor: anchor)
        let panelView = try #require(panel.contentView as? NSHostingView<PanelView>)
        let view = NSHostingView(rootView: panelView.rootView.environment(\.accessibilityEnabled, true))
        view.frame = panelView.frame
        view.sizingOptions = []
        panel.contentView = view
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        func elements(_ item: any NSAccessibilityProtocol, depth: Int = 0) -> [any NSAccessibilityProtocol] {
            guard depth < 18 else { return [] }
            return [item] + (item.accessibilityChildren() ?? []).compactMap { $0 as? any NSAccessibilityProtocol }
                .flatMap { elements($0, depth: depth + 1) }
        }
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let items = elements(view)
        for period in [UsagePeriod.week, .month, .today, .last24Hours] {
            let item = try #require(items.first { $0.accessibilityTitle() == period.title || $0.accessibilityLabel() == period.title })
            // NSSegmentedControl can return false offscreen even after dispatch.
            // Verify the action through the bound host selection.
            _ = item.accessibilityPerformPress()
            try await Task.sleep(for: .milliseconds(75))
            #expect(model.prefs.usagePeriod == period)
        }
        func listViews(_ v: NSView) -> [NSView] {
            [v] + v.subviews.flatMap { listViews($0) }
        }
        let picker = try #require(listViews(view).compactMap { $0 as? NSSegmentedControl }.first)
        #expect(panel.makeFirstResponder(picker))
        #expect(!panel.isVisible)
        NetworkUsageView(model: model, details: false).openDetails()
        #expect(model.page == .plugin(.network) && model.settingsBack == nil)
        #expect(host.openings == 1 && host.routes.isEmpty)
        controller.close()
        #expect(model.panel == nil)
        let end = Date()
        model.previewUsage(.init(date: end.addingTimeInterval(-3), uptime: 0, counters: ["en0": .init(0, 0)]))
        model.previewUsage(.init(date: end, uptime: 3, counters: ["en0": .init(15, 18)]))
        let right = NSScreen.screens.map { $0.frame.maxX }.max() ?? screen.frame.maxX
        let window = UsageTestWindow(contentRect: .init(x: right + 2048, y: 0, width: 620, height: 660), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.isExcludedFromWindowsMenu = true
        window.animationBehavior = .none
        defer { window.contentView = nil; window.close() }
        let prompt = UsagePrompt()
        let settings = NSHostingView(rootView: NetworkUsageView(model: model, details: true, prompt: prompt))
        settings.sizingOptions = []
        window.contentView = settings
        settings.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        for confirm in [false, true] {
            window.orderBack(nil)
            window.setFrameOrigin(.init(x: right + 2048, y: 0))
            try #require(window.frame.minX > right)
            prompt.presented = true
            try await Task.sleep(for: .milliseconds(350))
            #expect(model.usageReport().summary.total == 33)
            let alert = try #require(window.attachedSheet)
            let content = try #require(alert.contentView)
            let title = L10n.text(confirm ? "UI.usage.confirm" : "UI.usage.cancel")
            let actions = listViews(content).compactMap { $0 as? NSButton }
            #expect(window.frame.minX > right)
            #expect(alert.frame.minX > right)
            let action = try #require(actions.first { $0.title == title })
            action.performClick(nil)
            try await Task.sleep(for: .milliseconds(350))
            #expect(window.attachedSheet == nil && !prompt.presented)
            window.orderOut(nil)
            #expect(!window.isVisible)
            #expect(model.usageReport().summary.total == (confirm ? 0 : 33))
            #expect(model.usageReport().summary.recorded == !confirm)
        }
    }

    @Test func networkDisplayOnlyStopsForSessionAndMachineSleep() async throws {
        let model = AppModel()
        try #require(model.testing)
        let host = HostObserver()
        model.actions = host
        defer { model.stop() }
        model.change { p in
            for id in PluginID.metrics { p.setEnabled(id, id == .network) }
            p.usagePeriod = .last24Hours
            for place in PluginID.network.manifest.locations { p.show(.network, at: place, false) }
        }
        model.start()
        try await host.waitForSample(after: 0)
        try await host.waitForSample(after: host.samples)
        #expect(model.usageReport().summary.recorded)
        let before = try #require(model.lastUsageSample)
        let published = host.samples
        var suspension = HostSuspension()
        func notify(_ name: Notification.Name) {
            suspension.receive(name)
            if suspension.paused { model.suspend(displayOnly: suspension.displayOnly) }
            else { model.resume() }
        }
        notify(NSWorkspace.screensDidSleepNotification)
        #expect(suspension.displayOnly)
        let deadline = ContinuousClock.now + .seconds(5)
        while model.lastUsageSample == before && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        let dark = try #require(model.lastUsageSample)
        #expect(dark > before && host.samples == published && model.history.table.isEmpty)
        if ProcessInfo.processInfo.environment["BARSPACE_NETWORK_INTERVAL"] == "1" {
            let until = ContinuousClock.now + .seconds(42)
            while model.lastUsageSample == dark && ContinuousClock.now < until {
                try await Task.sleep(for: .milliseconds(200))
            }
            let next = try #require(model.lastUsageSample)
            #expect(next.timeIntervalSince(dark) >= 29 && host.samples == published)
            print("Network-only interval", next.timeIntervalSince(dark))
        }
        notify(NSWorkspace.willSleepNotification)
        notify(NSWorkspace.sessionDidResignActiveNotification)
        notify(NSWorkspace.didWakeNotification)
        #expect(!suspension.displayOnly && suspension.paused)
        let atSleep = model.lastUsageSample
        try await Task.sleep(for: .milliseconds(150))
        #expect(model.lastUsageSample == atSleep && host.samples == published)
        notify(NSWorkspace.sessionDidBecomeActiveNotification)
        #expect(suspension.displayOnly)
        notify(NSWorkspace.screensDidWakeNotification)
        try await host.waitForSample(after: published)
        #expect(model.readings[.upload] == nil && model.history[.download].count == 1)
        #expect(model.usageReport().summary.partial)
        let total = model.usageReport().summary.total
        model.enabled(.network).wrappedValue = false
        #expect(model.readings.networkSample == nil && model.usageReport().summary.total == total)
        let count = host.samples
        model.enabled(.network).wrappedValue = true
        try await host.waitForSample(after: count)
        #expect(model.usageReport().summary.total == total)
        model.clearUsage()
        try await host.waitForSample(after: host.samples)
        #expect(!model.usageReport().summary.recorded)
        model.stop()
        let stopped = model.lastUsageSample
        try await Task.sleep(for: .milliseconds(1200))
        #expect(model.lastUsageSample == stopped)
    }

    @Test func hidingShelfKeepsMemoryButDisableAndQuitClearIt() throws {
        let model = AppModel()
        try #require(model.testing)
        let host = HostObserver()
        model.actions = host
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally(); model.stop() }
        try #require(board.setString("shelf test", forType: .string))
        #expect(model.shelf.items.isEmpty)
        try #require(model.shelf.capture(from: board))
        let generation = board.changeCount
        model.openTool(.shelf, at: .contextMenu)
        model.openTool(.wechat, at: .island)
        #expect(host.routes == [.detail(.shelf)] && host.wipes.isEmpty)
        model.shown(.shelf, .island).wrappedValue = false
        #expect(model.shelf.items.count == 1 && model.prefs.tools(at: .island) == [.wipe])
        model.enabled(.shelf).wrappedValue = false
        #expect(model.shelf.items.isEmpty)
        model.openTool(.shelf, at: .shortcuts)
        #expect(host.routes == [.detail(.shelf)])
        model.enabled(.shelf).wrappedValue = true
        #expect(!model.prefs.isShown(.shelf, at: .island))
        try #require(model.shelf.capture(from: board))
        model.stop()
        #expect(model.shelf.items.isEmpty && board.changeCount == generation)
    }

    @Test func cursorRestoresOnceBeforePickerForAllCoverEndings() throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let controller = WipeController(model)
        let sequence = CursorEvents()
        controller.didEnd = { sequence.append($0 ? "picker" : "quiet") }
        var previous: ((WipeSession.Exit) -> Void)?
        for reason: WipeSession.Exit in [.escape, .elapsed, .interrupted, .sleep, .quit, .escape] {
            sequence.clear()
            let cursor = WipeCursor {
                sequence.append($0 ? "hide" : "show")
            }
            let finish = try #require(controller.beginInertSession(cursor: cursor))
            cursor.coverDidAppear()
            previous?(.elapsed)
            #expect(sequence.events == ["hide"])
            let quiet = reason == .sleep || reason == .quit
            if quiet {
                controller.end(reason)
                controller.end(reason)
                #expect(sequence.events == ["hide", "show"])
            }
            finish(reason)
            finish(reason)
            cursor.coverDidAppear()
            #expect(sequence.events == ["hide", "show", quiet ? "quiet" : "picker"])
            #expect(!controller.isRunning)
            previous = finish
        }
        sequence.clear()
        let missing = try #require(controller.beginInertSession())
        missing(.unavailable)
        #expect(sequence.events == ["picker"])
    }

    @Test func panelSettingsKeepStylesWithoutReopeningDisabledPlugins() throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let host = HostObserver()
        model.actions = host
        model.panel = .detail(.battery)
        model.go(.plugin(.battery))
        model.panel = nil
        #expect(model.page == .plugin(.battery) && model.settingsBack == nil)
        #expect(host.routes.isEmpty && host.openings == 1)
        model.panel = .detail(.network)
        model.go(.menu, edit: .network)
        model.panel = nil
        #expect(model.editMetric == .network && model.page == .menu)
        model.change { p in
            p.singles[.network]?.mark = .words
            p.lines[.network]?.field = .download
            p.pair(.network, .disk)
        }
        let selected = model.prefs
        model.shown(.network, .menu).wrappedValue = false
        #expect(model.status(.network) == .ready)
        #expect(model.prefs.overviewItems.contains(.network) && model.prefs.islandItems.contains(.network))
        model.shown(.network, .menu).wrappedValue = true
        model.enabled(.network).wrappedValue = false
        #expect(model.status(.network) == .off)
        #expect(model.panel == nil && host.routes.isEmpty)
        model.reveal(.detail(.network))
        #expect(host.routes.isEmpty)
        model.enabled(.network).wrappedValue = true
        #expect(model.prefs == selected)
        model.reveal(.detail(.network))
        #expect(host.routes == [.detail(.network)])
        model.binding(\.wipeDuration).wrappedValue = .twoMinutes
        #expect(host.wipes.isEmpty && host.openings == 2)
        #expect(model.settingsBack == nil)
        #expect(model.prefs.wipeDuration == .twoMinutes)
    }

    @Test func settingsWindowOwnsDockAndNeverRestoresAPanel() throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        let host = HostObserver()
        model.actions = host
        let controller = SettingsController(model)
        var policies: [NSApplication.ActivationPolicy] = []
        controller.applyDockPolicy = { policies.append($0) }
        defer { model.stop() }
        model.binding(\.dock).wrappedValue = true
        controller.updateDock()
        #expect(policies == [.accessory])
        model.panel = .detail(.battery)
        model.go(.plugin(.battery))
        model.panel = nil
        let window = controller.prepare()
        #expect(!window.isVisible && policies.last == .regular)
        #expect(model.settingsBack == nil)
        model.go(.menu, edit: .battery, back: .plugin(.battery))
        #expect(model.settingsBack == .plugin(.battery))
        model.page = .plugin(.battery) // The settings button inside the single-item editor.
        #expect(model.settingsBack == nil)
        model.go(.menu, edit: .battery, back: .plugin(.battery))
        #expect(model.settingsBack == .plugin(.battery))
        controller.windowDidMiniaturize(Notification(name: NSWindow.didMiniaturizeNotification, object: window))
        controller.applicationVisibilityChanged(hidden: true)
        controller.updateDock()
        #expect(policies.last == .regular)
        window.performClose(nil)
        #expect(model.settingsBack == nil && policies.last == .accessory)
        #expect(model.prefs.dock && model.panel == nil && host.routes.isEmpty)
        model.directSettings()
        #expect(controller.prepare() === window)
        #expect(policies.last == .regular)
        model.binding(\.dock).wrappedValue = false
        controller.updateDock()
        #expect(policies.last == .accessory)
        window.close()
        model.settingsBack = .general
        model.go(.island)
        #expect(model.settingsBack == nil)
        _ = controller.prepare()
        #expect(policies.last == .accessory)
        window.close()
        #expect(policies.last == .accessory && host.routes.isEmpty)
    }

    @Test func settingsDiscardOnlyDisabledMetricsBeforeReenabling() throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        model.change { prefs in
            for id in PluginID.metrics { prefs.setEnabled(id, true) }
            prefs.show(.memory, at: .menu, true)
        }
        let host = HostObserver()
        model.actions = host
        var snapshot = Readings()
        snapshot[.cpuLoad] = 50
        snapshot[.memoryLoad] = 0
        snapshot[.diskWrite] = 10
        snapshot[.download] = 0
        snapshot[.level] = 70
        snapshot.interfaces = ["test0"]
        snapshot.battery.present = true
        var series = History()
        series.add(snapshot, at: 1, enabled: model.prefs.activeMetrics)
        model.setBatteryPreview(snapshot, history: series)

        model.shown(.memory, .menu).wrappedValue = false
        model.shown(.memory, .menu).wrappedValue = false
        #expect(host.changes == 1)
        #expect(model.readings == snapshot)
        #expect(model.history == series)

        model.change { prefs in
            for id in [PluginID.cpu, .network, .battery] { prefs.setEnabled(id, false) }
        }
        #expect(model.prefs.activeMetrics == [.memory, .disk])
        #expect(model.readings[.cpuLoad] == nil && model.readings[.download] == nil)
        #expect(model.readings.interfaces.isEmpty && !model.readings.battery.present)
        #expect(model.readings[.memoryLoad] == 0 && model.readings[.diskWrite] == 10)
        #expect(model.history[.memoryLoad] == [History.Sample(1, 0)])
        #expect(model.history[.diskRead] == [History.Sample(1, nil)])
        #expect(model.history[.diskWrite] == [History.Sample(1, 10)])
        #expect(model.history.table.count == 3)
        let remaining = model.history
        let readings = model.readings

        model.enabled(.network).wrappedValue = true
        #expect(model.prefs.activeMetrics == [.memory, .disk, .network])
        #expect(model.history == remaining && model.readings == readings)
        model.change { prefs in
            prefs.setEnabled(.disk, false)
            prefs.setEnabled(.cpu, true)
        }
        #expect(model.prefs.activeMetrics == [.cpu, .memory, .network])
        #expect(model.history.table == [.memoryLoad: [History.Sample(1, 0)]])
        #expect(model.readings[.diskWrite] == nil && model.readings[.cpuLoad] == nil)
        #expect(host.changes == 4 && host.samples == 0)
    }

    @Test func lastMetricStopsAndRestartsWithoutExtraSamplers() async throws {
        let model = AppModel()
        try #require(model.testing)
        let host = HostObserver()
        model.actions = host
        defer { model.stop() }
        model.change { config in
            for id in PluginID.metrics { config.setEnabled(id, false) }
        }
        model.start()
        try await host.waitForSample(after: 0)
        #expect(model.prefs.menuColumns == [.fallback])
        #expect(model.history.table.isEmpty)
        #expect(model.readings.values.isEmpty)
        let inactive = host.samples
        try await Task.sleep(for: .milliseconds(1250))
        #expect(host.samples == inactive)
        model.enabled(.memory).wrappedValue = true
        try await host.waitForSample(after: inactive)
        try #require(model.readings[.memoryLoad] != nil)
        let first = host.samples
        for i in 0..<120 {
            model.shown(.memory, .menu).wrappedValue = i.isMultiple(of: 2)
            model.binding(\.gap).wrappedValue = 1 + (i % 9)
        }
        #expect(model.prefs.menuColumns == [.fallback])
        #expect(model.prefs.activeMetrics == [.memory])
        #expect(host.samples == first)
        try await host.waitForSample(after: first)
        #expect(host.samples == first + 1)
        #expect(model.history[.memoryLoad].count == 2)
        model.suspend()
        #expect(model.history.table.isEmpty)
        let atSleep = host.samples
        model.enabled(.network).wrappedValue = true
        try await Task.sleep(for: .milliseconds(1250))
        #expect(host.samples == atSleep)
        model.resume()
        try await host.waitForSample(after: atSleep)
        #expect(model.history[.memoryLoad].count == 1)
        #expect(model.readings[.download] == nil)
        #expect(host.notices.isEmpty)
        model.stop()
        let atStop = host.samples
        try await Task.sleep(for: .milliseconds(1200))
        #expect(host.samples == atStop)
    }

    @Test func wakingBeforeReleaseRestoresIslandWithoutReopeningWipe() throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let controller = WipeController(model)
        var hidden = true
        var picker = false
        var callbacks = 0
        controller.didEnd = { shouldOpen in
            callbacks += 1
            hidden = false
            picker = shouldOpen
        }
        let delayed = try #require(controller.beginInertSession())
        controller.end(.sleep)
        hidden = controller.isRunning // The real wake handler keeps the island hidden until release.
        #expect(hidden && callbacks == 0)
        delayed(.sleep)
        #expect(!hidden && !picker && !controller.isRunning && callbacks == 1)
        delayed(.elapsed)
        #expect(callbacks == 1)

        let concurrent = try #require(controller.beginInertSession())
        controller.end(.interrupted)
        controller.end(.sleep)
        hidden = controller.isRunning
        concurrent(.interrupted)
        #expect(!hidden && !picker && callbacks == 2)

        let normal = try #require(controller.beginInertSession())
        normal(.escape)
        #expect(picker && callbacks == 3 && !controller.isRunning)
    }

    @Test func offThenOnInOneEventStartsNewObservation() async throws {
        let model = AppModel()
        try #require(model.testing)
        let host = HostObserver()
        model.actions = host
        defer { model.stop() }
        model.change { p in
            for id in PluginID.metrics { p.setEnabled(id, id == .network || id == .memory) }
        }
        model.start()
        try await host.waitForSample(after: 0)
        try await host.waitForSample(after: host.samples)
        let original = try #require(model.readings.networkStartedAt)
        try #require(model.readings[.download] != nil && model.readings[.upload] != nil)
        let memory = model.history[.memoryLoad].count
        let last = host.samples
        model.enabled(.network).wrappedValue = false
        model.enabled(.network).wrappedValue = true
        try await host.waitForSample(after: last)
        #expect(model.history[.download].count == 1)
        #expect(model.readings[.download] == nil && model.readings[.upload] == nil)
        let updated = try #require(model.readings.networkStartedAt)
        #expect(updated > original)
        #expect(model.readings[.uploaded] == 0 && model.readings[.downloaded] == 0)
        #expect(model.history[.memoryLoad].count == memory + 1)
        #expect(host.notices.isEmpty)
    }
}
