import AppKit
import SwiftUI
import Testing
import BarSpaceCore

@MainActor @Suite(.serialized) struct PerformanceTests {
    @Test func searchUsesInterfaceTermsAndKeepsFilters() async throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        let cases: [(PluginID, String, String)] = [
            (.cpu, "中央处理器", "processor temperature"), (.memory, "运行内存", "RAM"),
            (.disk, "硬盘", "hard drive"), (.network, "网速", "network speed"),
            (.battery, "电池健康", "wattage"), (.wipe, "清屏", "keyboard lock"),
            (.wechat, "聊天记录", "chat history"), (.shelf, "剪贴板", "clipboard"),
            (.awake, "防休眠", "keep awake"), (.screenshot, "打码", "redact"),
            (.cables, "线材", "USB-C")
        ]
        for (id, zh, en) in cases {
            let term = expectedLabel(zh, en)
            #expect(PluginFilter.all.bundled(in: model, query: term).map(\.id) == [id])
            #expect(PluginFilter.all.bundled(in: model, query: id.title).contains { $0.id == id })
        }
        let awake = expectedLabel("防休眠", "Keep Awake")
        #expect(PluginFilter.active.bundled(in: model, query: awake).isEmpty)
        #expect(PluginFilter.disabled.bundled(in: model, query: awake).map(\.id) == [.awake])
        #expect(PluginFilter.setup.bundled(in: model, query: awake).isEmpty)
        #expect(PluginFilter.all.bundled(in: model, query: Field.download.title).map(\.id) == [.network])
        #expect(PluginFilter.all.bundled(in: model, query: "").count == cases.count)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let example = try PluginExample.export(to: folder)
        let store = model.community
        store.start()
        let clock = try await store.prepare(example, replacing: nil)
        let term = expectedLabel("时区", "time zone")
        #expect(clock.manifest.matches(term))
        store.confirm(clock, replacing: nil)
        let deadline = ContinuousClock.now + .seconds(5)
        while !store.pending.isEmpty && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(25)) }
        #expect(PluginFilter.active.community(in: store, query: term).map(\.id) == [clock.id])
        store.setEnabled(clock.id, false)
        #expect(PluginFilter.active.community(in: store, query: term).isEmpty)
        #expect(PluginFilter.disabled.community(in: store, query: term).map(\.id) == [clock.id])
        let file = example.appendingPathComponent("plugin.json")
        var raw = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        raw.removeValue(forKey: "keywords")
        try JSONSerialization.data(withJSONObject: raw).write(to: file)
        let old = try LocalPlugin.load(example)
        #expect(old.manifest.matches("507") && !old.manifest.matches(term))
        let invalid: [Any] = [NSNull(), ["en": [""]], ["en": ["a\nb"]], ["en": Array(repeating: "x", count: 17)],
                              ["zh-Hans": [String(repeating: "a", count: 41)]], ["bad": ["x"]], ["en": "x"]]
        for item in invalid {
            raw["keywords"] = item
            try JSONSerialization.data(withJSONObject: raw).write(to: file)
            #expect(throws: LocalPluginError.self) { try LocalPlugin.load(example) }
        }
    }

    @Test func reloadingSameValueUpdatesSpokenPluginName() async throws {
        let store = CommunityPlugins(directory: nil)
        var names: [String] = []
        store.onChange = { [weak store] in
            if let name = store?.menu.first?.name { names.append(name) }
        }
        store.start()
        defer { store.stop() }
        for name in ["Original", "Renamed"] {
            let item = LocalPlugin(manifest: .init(apiVersion: 1, id: "example.constant", name: name, author: "Test",
                                                   version: "1.0.0", entry: "index.js", locations: ["menu"], permissions: []),
                                   source: "function render(){ return 'ok' }")
            store.confirm(item, replacing: store.installed.first?.id)
            let deadline = ContinuousClock.now + .seconds(5)
            while !store.pending.isEmpty && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(25)) }
            try #require(store.menu.first?.name == name)
            #expect(names.last == name)
        }
    }

    @Test func hidingSettingsKeepsSearchAndEditor() async throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        model.change { $0.setEnabled(.wipe, false); $0.setEnabled(.wechat, false) }
        model.page = .plugins
        let query = expectedLabel("网速", "network speed")
        model.focusCommunity = query
        let navigation = SettingsNavigation()
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 914, height: 706),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let view = NSHostingView(rootView: SettingsRoot(model: model, navigation: navigation))
        view.sizingOptions = []
        window.contentView = view
        func layout() async throws -> [NSView] {
            func children(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap { children($0) } }
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(120))
            view.layoutSubtreeIfNeeded()
            return children(view)
        }
        let initial = try await layout()
        #expect(initial.compactMap { $0 as? NSTextField }.contains { $0.stringValue == query })
        navigation.presenting = false
        let hidden = try await layout()
        #expect(!hidden.contains { $0 is NSSegmentedControl })
        navigation.presenting = true
        let restored = try await layout()
        #expect(restored.compactMap { $0 as? NSTextField }.contains { $0.stringValue == query })
        model.page = .menu
        model.menuEditor = .individual
        model.editMetric = .battery
        _ = try await layout()
        navigation.presenting = false
        _ = try await layout()
        navigation.presenting = true
        let visible = try await layout()
        #expect(model.menuEditor == .individual && model.editMetric == .battery)
        #expect(visible.contains { $0 is NSSegmentedControl })
        #expect(!window.isVisible)
    }

    @Test func settingsReleasesTheTreeButKeepsEdits() async throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        let controller = SettingsController(model)
        model.page = .menu
        let window = controller.prepare()
        defer { window.close(); model.stop() }
        let frame = window.frame
        weak var original: NSView?
        let navigation: SettingsNavigation
        do {
            let content = try #require(window.contentView as? NSHostingView<SettingsRoot>)
            original = content
            navigation = content.rootView.navigation
            navigation.query = "probe"
            navigation.filter = .disabled
            navigation.zoom = 2
            var draft = PairDraft(first: .network)
            var line = LineStyle(id: .network)
            line.mark = .words
            line.field = .upload
            draft.lines[.network] = line
            navigation.draft = draft
            content.layoutSubtreeIfNeeded()
        }
        controller.hide()
        try await Task.sleep(for: .milliseconds(100))
        #expect(window.contentView == nil)
        #expect(original == nil)
        #expect(controller.prepare() === window)
        let restored = try #require(window.contentView as? NSHostingView<SettingsRoot>)
        restored.layoutSubtreeIfNeeded()
        #expect(restored.rootView.navigation === navigation)
        #expect(navigation.presenting && navigation.zoom == 2)
        #expect(navigation.query == "probe" && navigation.filter == .disabled)
        #expect(navigation.draft?.top == .network)
        #expect(navigation.draft?.lines[.network]?.mark == .words)
        #expect(navigation.draft?.lines[.network]?.field == .upload)
        #expect(window.frame == frame)

        controller.hide()
        _ = controller.prepare()
        try await Task.sleep(for: .milliseconds(60))
        #expect(window.contentView === restored)
        navigation.preparing = true
        controller.hide()
        try await Task.sleep(for: .milliseconds(60))
        #expect(window.contentView === restored)
        // Failure finishes the import without another close notification.
        navigation.preparing = false
        try await Task.sleep(for: .milliseconds(100))
        #expect(window.contentView == nil)
        _ = controller.prepare()

        // A successful import still needs a user decision on the next open.
        let fixture = LocalPlugin(manifest: .init(apiVersion: 1, id: "example.deferred", name: "Clock", author: "Test",
            version: "1.0.0", entry: "index.js", locations: ["menu"], permissions: []),
            source: "function render(){ return 'ok' }")
        navigation.preparing = true
        controller.hide()
        try await Task.sleep(for: .milliseconds(60))
        navigation.candidate = PluginCandidate(plugin: fixture, folder: URL(fileURLWithPath: "/fixture"), replacing: nil)
        navigation.preparing = false
        try await Task.sleep(for: .milliseconds(60))
        #expect(window.contentView != nil)
        _ = controller.prepare()
        #expect(navigation.candidate?.id == "example.deferred")
        #expect(model.community.installed.isEmpty)
        navigation.candidate = nil
        controller.hide()
        try await Task.sleep(for: .milliseconds(60))
        #expect(window.contentView == nil)
        model.change { $0.pairs = [] }
        _ = controller.prepare()
        #expect(navigation.draft == nil)
        #expect(navigation.query == "probe")
    }

    @Test func menuRetainsHistoryOnlyForVisibleSparklines() {
        var prefs = Preferences()
        prefs.pairs = [Pair(.cpu, .memory)]
        prefs.singles[.cpu]?.mark = .sparkline
        var data = Readings()
        data[.cpuLoad] = 0
        var history = History()
        history.add(data, at: 1, enabled: prefs.activeMetrics)
        // The single style is dormant while the two standard rows are paired.
        var art = BarDrawing(prefs, data, history)
        #expect(art.history.table.isEmpty)
        history.add(data, at: 2, enabled: prefs.activeMetrics)
        art.refresh(data, history)
        #expect(art.history.table.isEmpty)

        prefs.lines[.cpu]?.mark = .sparkline
        art = BarDrawing(prefs, data, history)
        #expect(art.history[.cpuLoad] == history[.cpuLoad])
        #expect(art.history.table.count == 1 && art.history[.memoryLoad].isEmpty)
        let prior = art
        data[.cpuLoad] = nil
        history.add(data, at: 3, enabled: prefs.activeMetrics)
        art.refresh(data, history)
        #expect(art.history[.cpuLoad] == history[.cpuLoad])
        #expect(prior.history[.cpuLoad] == [.init(1, 0), .init(2, 0)])
        prefs.show(.cpu, at: .menu, false)
        art = BarDrawing(prefs, data, history)
        #expect(art.history.table.isEmpty)
        #expect(history[.cpuLoad] == [.init(1, 0), .init(2, 0), .init(3, nil)])
    }

    @Test func trendRetainsTheSelectedSeriesAcrossUpdates() {
        let enabled = Set(PluginID.metrics)
        var history = History()
        var data = Readings()
        data[.upload] = 0
        data[.download] = 128
        data[.watts] = -0.05
        history.add(data, at: 1, enabled: enabled)
        data[.download] = nil
        history.add(data, at: 2, enabled: enabled)
        let pair = TrendView(history: history, primary: .upload, color: .upload, secondary: .download, small: true)
        let power = TrendView(history: history, primary: .watts, color: .green)
        history.discard(.network)
        history.add(Readings(), at: 70, enabled: enabled)
        #expect(pair.series == [.init(1, 0), .init(2, 0)])
        #expect(pair.companion == [.init(1, 128), .init(2, nil)])
        #expect(power.series == [.init(1, -0.05), .init(2, -0.05)])
        #expect(power.companion.isEmpty)
        #expect(history[.watts] == [.init(70, nil)])
    }

    @Test func sparkRefreshFollowsValuesAndConnections() throws {
        var prefs = Preferences()
        prefs.pairs = []
        for id in PluginID.metrics { prefs.show(id, at: .menu, id == .disk) }
        prefs.singles[.disk]?.mark = .sparkline
        prefs.singles[.disk]?.hideText = true
        var snapshot = Readings()
        var history = History()
        var art = BarDrawing(prefs, snapshot, history)
        func append(_ t: Double, _ value: Double?) -> Bool {
            snapshot[.diskRead] = value
            history.add(snapshot, at: t, enabled: [.disk])
            return art.refresh(snapshot, history)
        }
        // No segment yet, so the unavailable mark stays unchanged.
        #expect(!append(1, 0))
        #expect(append(2, 0))
        for t in 3...22 { #expect(append(Double(t), 0)) }
        let flat = try #require(art.image().tiffRepresentation)
        #expect(!append(23, 0))
        #expect(!append(24.1, 0))
        #expect(art.image().tiffRepresentation == flat)
        #expect(art.history[.diskRead].last?.time == 24.1)
        #expect(append(27, 0))
        #expect(append(28, 0))
        #expect(art.image().tiffRepresentation != flat)
        #expect(append(29, 0)) // the same gap advances by one slot
        #expect(append(30, 1000))
        #expect(append(31, nil))
        #expect(!append(32, nil))
        #expect(!append(33, 0))
        #expect(append(34, 0))
        #expect(append(41, nil))
        #expect(!append(42, 0))
    }

    @Test func menuDescriptionKeepsOrderedFieldsAndRows() {
        var prefs = Preferences()
        prefs.pairs = [Pair(.cpu, .battery)]
        for id in PluginID.allCases {
            prefs.show(id, at: .menu, id == .cpu || id == .battery || id == .awake)
        }
        prefs.setEnabled(.awake, true)
        prefs.lines[.cpu]?.mark = .sparkline
        prefs.lines[.cpu]?.field = .cpuLoad
        prefs.lines[.battery]?.mark = .power
        prefs.lines[.battery]?.field = .supply
        var data = Readings()
        data[.cpuLoad] = 0
        data[.level] = 80
        data.battery.state = .onBattery
        let plugins = [PluginReading(id: "fixture.a", name: "A", text: "2"),
                       PluginReading(id: "fixture.b", name: "B", text: "三")]
        let item = L10n.text("UI.accessibility.itemSeparator")
        let row = L10n.text("UI.accessibility.rowSeparator")
        func value(_ field: Field) -> String {
            field.title + " " + data.menuAccessibilityValue(field)
        }
        let drawing = BarDrawing(prefs, data, History(), awakeState: .running, community: plugins)
        let spoken = [PluginID.cpu.title + item + value(.cpuLoad),
                     PluginID.battery.title + item + value(.supply),
                     PluginID.awake.title + item + AwakeController.State.running.label,
                     "A 2", "B 三"].joined(separator: row)
        #expect(drawing.description == spoken)

        prefs.pairs = []
        prefs.show(.cpu, at: .menu, false)
        prefs.show(.awake, at: .menu, false)
        prefs.singles[.battery]?.dial = DialStyle(outer: .field(.level), inner: .field(.minutes),
            center: .icon, top: .field(.level), bottom: .field(.minutes))
        var battery = BarDrawing(prefs, data, History())
        let missing = [PluginID.battery.title, value(.level), value(.supply), L10n.text("UI.menu.noRuntime")]
        #expect(battery.description == missing.joined(separator: item))
        data.battery.runtimeMinutes = 123
        let refreshed = battery.refresh(data, History())
        let full = [PluginID.battery.title, value(.level), value(.minutes), value(.supply)]
        #expect(refreshed && battery.description == full.joined(separator: item))
    }

    @Test func skipOnlyUnchangedMenuPixels() throws {
        var prefs = Preferences()
        prefs.pairs = []
        for id in PluginID.metrics { prefs.show(id, at: .menu, id == .cpu) }
        var sample = Readings()
        sample[.cpuLoad] = 12.31
        var art = BarDrawing(prefs, sample, History())
        let original = try #require(art.image().tiffRepresentation)
        sample[.cpuLoad] = 12.42
        sample[.memoryUsed] = 200
        sample.updatedAt = .now
        let identical = art.refresh(sample, History())
        #expect(!identical && art.image().tiffRepresentation == original)
        sample[.cpuLoad] = 13
        let changed = art.refresh(sample, History())
        #expect(changed && art.image().tiffRepresentation != original)
        prefs.singles[.cpu]?.mark = .sparkline
        var history = History()
        history.add(sample, at: 1, enabled: [.cpu])
        art = BarDrawing(prefs, sample, history)
        history.add(sample, at: 2, enabled: [.cpu])
        let moved = art.refresh(sample, history)
        #expect(moved)
        prefs.show(.cpu, at: .menu, false)
        prefs.show(.battery, at: .menu, true)
        sample[.level] = 70.1
        art = BarDrawing(prefs, sample, history)
        sample[.level] = 70.2
        let changedRing = art.refresh(sample, history)
        #expect(changedRing)
        sample.battery.state = .charging
        let changedSymbol = art.refresh(sample, history)
        #expect(changedSymbol)
        prefs.show(.battery, at: .menu, false)
        prefs.show(.network, at: .menu, true)
        prefs.networkWidth = .fitted
        sample[.upload] = 1
        art = BarDrawing(prefs, sample, history)
        sample[.upload] = 12000000
        let rateChanged = art.refresh(sample, history)
        #expect(rateChanged && art.geometry == BarDrawing(prefs, sample, history).geometry)
        let oldLabel = art.description
        sample[.upload] = 12_200_000
        let compactChanged = art.refresh(sample, history)
        #expect(!compactChanged)
        #expect(art.description != oldLabel && art.description.contains("12.2 MB/s"))
    }
}
