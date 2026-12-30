import AppKit
import SwiftUI
import Testing
import BarSpaceCore
import BarSpaceSystem

/// Assert the exact copy for the test process's language independently of the product's tables.
func expectedLabel(_ chinese: String, _ english: String) -> String {
    let chosen = Bundle.preferredLocalizations(from: ["zh-Hans", "en"], forPreferences: Locale.preferredLanguages)
    return chosen.first == "en" ? english : chinese
}

@Suite("宿主原生展示", .serialized)
@MainActor struct HostViewTests {
    @Test func awakeStatusKeepsMenuSizeAndCommunicatesSystemState() throws {
        _ = NSApplication.shared
        var prefs = Preferences()
        for id in PluginID.allCases {
            prefs.setEnabled(id, id == .awake)
            prefs.show(id, at: .menu, id == .awake)
        }
        let idle = BarDrawing(prefs, Readings(), History())
        let idlePixels = try #require(idle.image().tiffRepresentation)
        for phase in [AwakeController.State.running, .releasing, .failed] {
            var changed = BarDrawing(prefs, Readings(), History(), awakeState: phase)
            changed.refresh(Readings(), History())
            #expect(changed.geometry == idle.geometry)
            #expect(changed.description.contains(phase.label))
            #expect(changed.image().tiffRepresentation != idlePixels)
        }
    }

    @Test func menuSelectionIsNativeOnlyAndEditorPreviewStillMarksItsRow() throws {
        _ = NSApplication.shared
        let art = BarDrawing(Preferences(), Readings(), History())
        let normal = try #require(art.image().tiffRepresentation)
        let editing = try #require(art.image(preview: true).tiffRepresentation)
        for id in [PluginID.cpu, .memory, .network, .battery] {
            let live = try #require(art.image(selected: id).tiffRepresentation)
            let preview = try #require(art.image(selected: id, preview: true).tiffRepresentation)
            #expect(Bool(live == normal))
            #expect(Bool(preview != editing))
        }
    }

    @Test func inputWattageStaysVisibleWithTimeToFullAndUnknownProfiles() throws {
        var info = BatteryInfo()
        info.plugged = true
        info.minutesToFull = 12
        info.contract = AdapterContract(millivolts: 20000, milliamps: 3500)
        info.adapterWatts = 140
        info.inputWatts = 66.43
        let confirmed = try #require(PowerInputDisplay(info))
        #expect(confirmed.label == L10n.text("UI.battery.inputContract"))
        #expect(confirmed.value == "66.4 / 70 W")
        #expect(confirmed.spoken.contains("66.4 W") && confirmed.spoken.contains("70 W"))
        #expect(confirmed.help.contains("20 V × 3.5 A"))
        info.contract = nil
        #expect(PowerInputDisplay(info)?.label == L10n.text("UI.battery.inputAdapter"))
        #expect(PowerInputDisplay(info)?.value == "66.4 / 140 W")
        info.inputWatts = nil
        #expect(PowerInputDisplay(info)?.label == L10n.text("UI.battery.adapter"))
        info.adapterWatts = nil
        #expect(PowerInputDisplay(info) == nil)
        info.inputWatts = 0
        #expect(PowerInputDisplay(info)?.value == "0.0 W")
        info.plugged = false
        #expect(PowerInputDisplay(info) == nil)
    }

    @Test func trendRangePreservesGapsSignsAndFlatReadings() throws {
        #expect(TrendRange([]) == nil)
        #expect(TrendRange([.init(1, nil), .init(2, nil)]) == nil)
        let inputs: [[Double?]] = [
            [nil, 0, nil], [-0.0, 0.0], [0.0, -0.0], [nil, 17.2, 17.2],
            [-14.9, nil, 9.2, nil], [9.2, nil, -14.9], [-0.04, 0.049, 0.05],
        ]
        for input in inputs {
            let samples = input.enumerated().map { History.Sample(Double($0.offset), $0.element) }
            let values = input.compactMap { $0 }
            let low = try #require(values.min())
            let high = try #require(values.max())
            let bounds = try #require(TrendRange(samples))
            #expect(bounds.low.bitPattern == low.bitPattern)
            #expect(bounds.high.bitPattern == high.bitPattern)
            #expect(bounds.peak == values.map(abs).max())
            #expect(bounds.summary(for: .watts) == L10n.format(
                "UI.trend.range", Field.watts.title, PowerAxis.reading(low), PowerAxis.reading(high)))
        }
    }

    @Test func trendRangeKeepsSeparateRateAndPercentageLabels() throws {
        let incoming = try #require(TrendRange([.init(1, 4096), .init(2, nil), .init(3, 0)]))
        let outgoing = try #require(TrendRange([.init(1, 2048), .init(2, 2048)]))
        #expect(incoming.peak == 4096)
        #expect(outgoing.peak == 2048)
        #expect(incoming.summary(for: .download) == L10n.format(
            "UI.trend.range", Field.download.title, Format.bytes(0, rate: true), Format.bytes(4096, rate: true)))
        #expect(outgoing.summary(for: .upload) == L10n.format(
            "UI.trend.range", Field.upload.title, Format.bytes(2048, rate: true), Format.bytes(2048, rate: true)))
        let cpu = try #require(TrendRange([.init(1, 98), .init(2, 0)]))
        #expect(cpu.summary(for: .cpuLoad) == L10n.format("UI.trend.range", Field.cpuLoad.title, "0%", "98%"))
    }

    @Test func batteryPowerAxisUsesTheVisibleNetPowerRange() throws {
        #expect(PowerAxis([]) == nil)
        #expect(PowerAxis([.init(1, nil)]) == nil)
        #expect(PowerAxis([.init(1, 0)])?.ticks == [-1, 0, 1])
        #expect(PowerAxis([.init(1, 9.2)])?.ticks == [-10, -5, 0, 5, 10])
        var history = History()
        var data = Readings()
        data.battery.inputWatts = 82
        data.battery.contract = AdapterContract(millivolts: 20000, milliamps: 5000)
        for t in 0...61 {
            data[.watts] = t == 0 ? -14.9 : 9.2
            history.add(data, at: Double(t), enabled: [.battery])
            if t == 60 {
                let axis = try #require(PowerAxis(history[.watts]))
                #expect(axis.ticks.map(PowerAxis.label) == ["−15 W", "−10 W", "−5 W", "0 W", "+5 W", "+10 W", "+15 W"])
                #expect(PowerAxis.reading(axis.latest.value) == "+9.2 W")
                #expect(axis.timeLabel(axis.latest.time) == expectedLabel("现在", "Now"))
                #expect(axis.timeLabel(30) == expectedLabel("30 秒前", "30s ago"))
            }
        }
        #expect(PowerAxis(history[.watts])?.limit == 10)
        for peak in [0.05, 1.1, 3.8, 6.2, 10.1, 15.01, 32, 61, 99, 135, 208, 299.99] {
            let axis = try #require(PowerAxis([.init(1, -peak)]))
            #expect(axis.limit >= peak && axis.ticks.count <= 7)
            #expect(axis.ticks == axis.ticks.reversed().map { -$0 })
            #expect(axis.ticks.allSatisfy { $0.rounded() == $0 })
        }
    }

    @Test func menuLightningMatchesPreviewDuringShortReversals() throws {
        _ = NSApplication.shared
        var trend = MenuChargeTrend()
        var charge = Readings()
        charge.battery.present = true
        charge.battery.plugged = true
        charge.battery.state = .charging
        charge.battery.charge = .init(value: 80)
        charge[.level] = 79
        charge[.watts] = 3.81
        trend.apply(to: &charge, charging: true, at: 0)
        var reverse = charge
        reverse.battery.state = .drawingWhileConnected
        reverse[.watts] = -12.49
        trend.apply(to: &reverse, charging: true, at: 1)
        for pair in [false, true] {
            var prefs = Preferences()
            prefs.pairs.removeAll()
            if pair {
                let paired = prefs.pair(.battery, .cpu)
                try #require(paired)
            }
            var art = BarDrawing(prefs, charge, History())
            let original = try #require(art.image().tiffRepresentation)
            let preview = try #require(art.image(preview: true).tiffRepresentation)
            art.refresh(reverse, History())
            #expect(art.image().tiffRepresentation == original)
            #expect(art.image(preview: true).tiffRepresentation == preview)
            #expect(art.description.contains(Supply.charging.title))
            #expect(reverse.string(.supply) == Supply.drawingWhileConnected.title)
        }
    }

    @Test func fullBatteryUsesTheBoltInBothMenuLayoutsAndPreviews() throws {
        _ = NSApplication.shared
        var trend = MenuChargeTrend()
        var sample = Readings()
        sample.battery.present = true
        sample.battery.plugged = true
        sample.battery.charge = .init(value: 100)
        sample.battery.state = .charged
        sample[.level] = 100
        sample[.watts] = 0
        trend.apply(to: &sample, charging: false, at: 0)
        var reverse = sample
        reverse.battery.state = .drawingWhileConnected
        reverse[.watts] = -1.9
        trend.apply(to: &reverse, charging: false, at: 1)
        var holding = reverse
        holding[.level] = 99
        trend.apply(to: &holding, charging: false, at: 2)
        var drawing = holding
        drawing[.level] = 98
        trend.apply(to: &drawing, charging: false, at: 3)
        #expect(reverse.menuSupply.symbol == "bolt.fill" && holding.menuSupply.symbol == "bolt.fill")
        #expect(drawing.menuSupply.symbol == "arrow.down.right")
        for pair in [false, true] {
            var prefs = Preferences()
            prefs.pairs.removeAll()
            if pair {
                let paired = prefs.pair(.battery, .cpu)
                try #require(paired)
            }
            var bar = BarDrawing(prefs, sample, History())
            let baseline = try #require(bar.image().tiffRepresentation)
            let preview = try #require(bar.image(preview: true).tiffRepresentation)
            bar.refresh(reverse, History())
            #expect(bar.image().tiffRepresentation == baseline)
            #expect(bar.image(preview: true).tiffRepresentation == preview)
            #expect(bar.description.contains(Supply.charged.title))
            bar.refresh(holding, History())
            #expect(bar.description.contains(Supply.powered.title))
            bar.refresh(drawing, History())
            #expect(bar.description.contains(Supply.drawingWhileConnected.title))
            #expect(bar.image().tiffRepresentation != baseline)
        }
    }

    @Test func menuStatusStaysStableInBothRingsAndStackedRowsAtTheLimit() throws {
        _ = NSApplication.shared
        var stable = Readings()
        stable[.level] = 80
        stable[.watts] = 0
        stable.battery.present = true
        stable.battery.plugged = true
        stable.battery.charge = .init(value: 80)
        stable.battery.state = .limited
        var deficit = stable
        deficit[.watts] = -1.9
        deficit.battery.state = .drawingWhileConnected
        var unplugged = deficit
        unplugged.battery.plugged = false
        unplugged.battery.state = .onBattery
        for pair in [false, true] {
            var prefs = Preferences()
            prefs.pairs.removeAll()
            if pair {
                let paired = prefs.pair(.battery, .cpu)
                try #require(paired)
            }
            var drawing = BarDrawing(prefs, stable, History())
            let baseline = try #require(drawing.image().tiffRepresentation)
            drawing.refresh(deficit, History())
            #expect(drawing.image().tiffRepresentation == baseline)
            #expect(drawing.description.contains(Supply.limited.title))
            #expect(!drawing.description.contains(Supply.drawingWhileConnected.title))
            drawing.refresh(unplugged, History())
            #expect(drawing.image().tiffRepresentation != baseline)
            #expect(drawing.description.contains(Supply.onBattery.title))
        }
    }

    @Test func powerHoverUsesSampleTimeAndPreservesGaps() throws {
        let axis = try #require(PowerAxis([.init(1, -13.091), .init(2, nil), .init(3, 0),
                                         .init(7, 9.2), .init(8.2, 8), .init(9, nil)]))
        #expect(axis.latest == History.Sample(8.2, 8))
        #expect(axis.timeLabel(axis.latest.time) == expectedLabel("1 秒前", "1s ago"))
        #expect(axis.selection(at: 8).value == -13.091)
        #expect(axis.selection(at: 6).value == 0)
        #expect(axis.selection(at: 1.45) == History.Sample(7, 9.2))
        for age in [0.0, 4, 7, 60] {
            #expect(axis.selection(at: age).value == nil)
        }
        #expect(PowerAxis.reading(nil) == "—")
        #expect(PowerAxis.reading(-0.04) == "0.0 W")
        #expect(PowerAxis.reading(-13.091) == "-13.1 W")
    }

    @Test func batteryPowerDashesNeverConnectMissingSamples() {
        let a = History.Sample(0, 0)
        #expect(!TrendView.hasPowerSamples([]))
        #expect(!TrendView.hasPowerSamples([.init(1, nil), .init(2, nil)]))
        #expect(TrendView.hasPowerSamples([a]))
        #expect(TrendView.hasPowerSamples([.init(1, nil), .init(2, -13.091)]))
        #expect(TrendView.zeroSegment(from: a, to: .init(1, 0)))
        #expect(TrendView.zeroSegment(from: .init(0, -0.04), to: .init(1, 0.049)))
        #expect(!TrendView.zeroSegment(from: a, to: .init(1, 0.05)))
        #expect(!TrendView.zeroSegment(from: .init(0, -4), to: a))
        #expect(!TrendView.zeroSegment(from: a, to: .init(1, nil)))
        #expect(!TrendView.zeroSegment(from: .init(0, nil), to: .init(1, 0)))
        #expect(!TrendView.zeroSegment(from: a, to: .init(4, 0)))
        #expect(!TrendView.zeroSegment(from: .init(0, -4), to: .init(1, -4)))
    }

    @Test func unavailableRuntimeLeavesNoDashesAndReturnsWithValidMinutes() throws {
        _ = NSApplication.shared
        var p = Preferences()
        for id in PluginID.metrics { p.show(id, at: .menu, id == .battery) }
        var sample = Readings()
        sample[.level] = 95
        sample.battery.state = .limited
        var art = BarDrawing(p, sample, History())
        #expect(!art.description.contains("—"))
        #expect(art.description.contains(expectedLabel("续航暂无估算", "No battery life estimate")))
        for zoom: CGFloat in [1, 2] {
            let raw = try #require(art.image(preview: true, zoom: zoom).tiffRepresentation)
            let pixels = try #require(NSBitmapImageRep(data: raw))
            // The two rings occupy 20 pt. No dash should survive to either side.
            let scale = Double(pixels.pixelsWide) / art.geometry.size.width
            var left = pixels.pixelsWide, right = -1
            for x in 0..<pixels.pixelsWide {
                if (0..<pixels.pixelsHigh).contains(where: { (pixels.colorAt(x: x, y: $0)?.alphaComponent ?? 0) > 0.2 }) {
                    left = min(left, x)
                    right = max(right, x)
                }
            }
            #expect(right >= left && Double(right - left + 1) <= 21 * scale)
        }
        sample.battery.runtimeMinutes = 60
        art.refresh(sample, History())
        #expect(art.description.contains(expectedLabel("1 小时", "1 hr")) &&
                art.description.contains(expectedLabel("00 分", "00 min")))
        sample.battery.runtimeMinutes = 23
        art.refresh(sample, History())
        #expect(art.description.contains(expectedLabel("0 小时", "0 hr")) &&
                art.description.contains(expectedLabel("23 分", "23 min")))
        for value: Int? in [nil, 0, -1, 10_081] {
            sample.battery.runtimeMinutes = value
            art.refresh(sample, History())
            #expect(!art.description.contains("—"))
            #expect(art.description.contains("95%"))
            #expect(sample.string(.runtime) == "—")
        }
    }

    @Test func menuPreservesWidthsAcrossReadings() throws {
        _ = NSApplication.shared
        var prefs = Preferences()
        prefs.show(.disk, at: .menu, true)
        var high = Readings()
        for key in Field.allCases {
            high[key] = key.isPercentage ? 100 : key.isSpeed ? 90_000_000 : 900_000_000
        }
        high.battery.runtimeMinutes = 632
        high.battery.charge = .init(value: 95, supported: [80, 85, 90, 95, 100])
        high.battery.state = .charging
        let blank = BarDrawing(prefs, Readings(), History())
        let full = BarDrawing(prefs, high, History())
        // A missing runtime now folds only the missing labels. All other
        // unknown-to-high transitions still preserve their original widths.
        var noRuntime = high
        noRuntime.battery.runtimeMinutes = nil
        #expect(blank.geometry == BarDrawing(prefs, noRuntime, History()).geometry)
        var low = Readings()
        low.battery.runtimeMinutes = 1
        #expect(BarDrawing(prefs, low, History()).geometry == full.geometry)
        #expect(blank.geometry.size.width < full.geometry.size.width)
        for id in PluginID.metrics where id != .battery {
            #expect(blank.geometry.cell(for: id) == full.geometry.cell(for: id))
        }
        for selected in PluginID.metrics {
            let image = full.image(selected: selected)
            #expect(image.isTemplate)
            #expect(image.size.height == 22)
            try #require(image.tiffRepresentation != nil)
            let preview = full.image(selected: selected, preview: true, zoom: 2)
            #expect(preview.size.width == 2 * image.size.width)
            #expect(preview.size.height == 44)
            #expect(!preview.isTemplate)
        }
    }

    @Test func stableAndFittedWidthsTrackVisibleRatesAndHitRegions() throws {
        _ = NSApplication.shared
        var prefs = Preferences()
        var data = Readings()
        data[.cpuLoad] = 100
        data[.memoryLoad] = 86
        data[.upload] = 76_000
        data[.download] = 33_000
        let base = BarDrawing(prefs, data, History())
        let cells = base.geometry.cells
        try #require(cells.count == 3)
        #expect(cells[1].frame.minX - cells[0].frame.maxX == 3)
        #expect(cells[2].frame.minX - cells[1].frame.maxX == 3)
        #expect(cells[0].frame.minX == 1 && cells[2].frame.maxX == base.geometry.size.width - 1)
        #expect(base.geometry.size.width < 115)
        prefs.networkWidth = .fitted
        var fitted = BarDrawing(prefs, data, History())
        let narrow = fitted.geometry
        #expect(narrow.size.width < base.geometry.size.width)
        for speed in [0.0, 1_200, 99_000, 100_000, 999_000, 1_000_000, 100_000_000] {
            data[.download] = speed
            let fixed = BarDrawing(base.prefs, data, History())
            #expect(fixed.geometry == base.geometry)
            fitted.refresh(data, History())
            #expect(fitted.geometry == BarDrawing(prefs, data, History()).geometry)
            let net = try #require(fitted.geometry.cell(for: .network))
            let bat = try #require(fitted.geometry.cell(for: .battery))
            let cpu = try #require(fitted.geometry.cell(for: .cpu))
            #expect(fitted.geometry.hit(CGPoint(x: bat.frame.midX, y: 5))?.plugin(at: 5) == .battery)
            #expect(fitted.geometry.hit(CGPoint(x: cpu.frame.midX, y: 12))?.plugin(at: 12) == .memory)
            #expect(fitted.geometry.hit(CGPoint(x: net.frame.midX, y: 3))?.plugin(at: 3) == .network)
            #expect(fitted.image(preview: true, zoom: 2).size.width == fitted.geometry.size.width * 2)
            if speed == 999_000 { #expect(fitted.geometry.size.width > narrow.size.width) }
        }
        prefs.markGap = 0
        data[.download] = 33_000
        let tight = BarDrawing(prefs, data, History())
        #expect(tight.geometry.size.width < narrow.size.width)
        prefs.gap = 1
        #expect(BarDrawing(prefs, data, History()).geometry.size.width == tight.geometry.size.width - 4)
    }

    @Test func mixedAndCombinedBatteryKeepAUsableEntry() throws {
        var p = Preferences()
        var sample = Readings()
        sample.battery.state = .limited
        sample[.batteryTemperature] = 32
        p.singles[.battery]?.dial.top = .field(.batteryTemperature)
        p.singles[.battery]?.dial.center = .field(.hours)
        let mixed = BarDrawing(p, sample, History())
        #expect(mixed.description.contains("32.0 °C"))
        #expect(mixed.description.contains(expectedLabel("续航暂无估算", "No battery life estimate")))
        p.singles[.battery]?.dial.top = .field(.runtime)
        p.singles[.battery]?.dial.bottom = .field(.duration)
        p.singles[.battery]?.dial.outer = .hidden
        p.singles[.battery]?.dial.inner = .hidden
        let plain = BarDrawing(p, sample, History())
        #expect(plain.description.contains(expectedLabel("已达上限", "Limit Reached")))
        let added = p.pair(.battery, .network)
        try #require(added)
        p.lines[.battery]?.mark = .hidden
        p.lines[.battery]?.field = .runtime
        var combo = BarDrawing(p, sample, History())
        #expect(combo.description.contains(expectedLabel("已达上限", "Limit Reached")))
        let cell = try #require(combo.geometry.cell(for: .battery))
        #expect(cell.plugin(at: 3) == .battery && cell.plugin(at: 16) == .network)
        sample.battery.runtimeMinutes = 632
        combo.refresh(sample, History())
        #expect(combo.description.contains(expectedLabel("10 小时 32 分", "10 hr 32 min")))
        #expect(combo.prefs == p)
    }

    @Test func focusIsForKeyboardNavigationOnly() {
        let nav = SettingsNavigation()
        #expect(!nav.usingKeyboard)
        nav.update(.keyDown, keyCode: 48)
        #expect(nav.usingKeyboard)
        nav.update(.mouseMoved)
        #expect(nav.usingKeyboard)
        nav.update(.leftMouseDown)
        #expect(!nav.usingKeyboard)
        nav.update(.keyDown, keyCode: 125)
        #expect(nav.usingKeyboard)
        nav.update(.rightMouseDown)
        #expect(!nav.usingKeyboard)
    }

    @Test func changingIndependentUnitsDoesNotRedrawCombinedColumns() throws {
        _ = NSApplication.shared
        var p = Preferences()
        let added = p.pair(.network, .disk)
        try #require(added)
        var data = Readings()
        data[.download] = 8_234_000
        data[.diskFree] = 400_003_000_000
        let compact = BarDrawing(p, data, History())
        p.singles[.network]?.unit = .full
        p.singles[.disk]?.unit = .full
        let same = BarDrawing(p, data, History())
        #expect(compact.geometry == same.geometry)
        let original = try #require(compact.image().tiffRepresentation)
        let unchanged = try #require(same.image().tiffRepresentation)
        #expect(Bool(original == unchanged))
        p.lines[.network]?.unit = .full
        let full = BarDrawing(p, data, History())
        let expanded = try #require(full.image().tiffRepresentation)
        #expect(full.geometry.size.width > compact.geometry.size.width)
        #expect(Bool(expanded != original))
    }

    @Test func powerPlotKeepsOnlyTheUnchangedGrid() async throws {
        _ = NSApplication.shared
        func plot(_ watts: Double) -> TrendView {
            var history = History()
            var reading = Readings()
            for second in 0...60 {
                reading[.watts] = second == 60 ? watts : 1
                history.add(reading, at: Double(second), enabled: [.battery])
            }
            return TrendView(history: history, primary: .watts, color: .green)
        }

        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 364, height: 180),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil; window.close() }
        let host = NSHostingView(rootView: plot(5))
        host.sizingOptions = []
        window.contentView = host
        func images() async throws -> [AnyObject] {
            try await Task.sleep(for: .milliseconds(80))
            host.layoutSubtreeIfNeeded()
            func collect(_ view: NSView) -> [AnyObject] {
                var result = view.subviews.flatMap(collect)
                if view.bounds.height == 122, let contents = view.layer?.contents {
                    result.append(contents as AnyObject)
                }
                return result
            }
            let result = collect(host)
            try #require(result.count == 2)
            return result
        }
        let first = try await images()
        host.rootView = plot(5.5) // Same ±6 W range, different trace.
        let changed = try await images()
        #expect(first.filter { old in changed.contains { $0 === old } }.count == 1)
        host.rootView = plot(14) // New ±15 W labels and grid positions.
        let rescaled = try await images()
        #expect(!changed.contains { old in rescaled.contains { $0 === old } })
        #expect(!window.isVisible)
    }

    @Test func compactTrendRedrawsWithGapsInTheSameView() async throws {
        _ = NSApplication.shared
        func plot(gap: ClosedRange<Int>) -> TrendView {
            var readings = Readings()
            var history = History()
            for second in 0...60 {
                readings[.cpuLoad] = gap.contains(second) ? nil : 50
                history.add(readings, at: Double(second), enabled: [.cpu])
            }
            return TrendView(history: history, primary: .cpuLoad, color: .blue, small: true)
        }

        let bounds = CGRect(x: 0, y: 0, width: 180, height: 36)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        defer { window.contentView = nil; window.close() }
        let view = NSHostingView(rootView: plot(gap: 25...35))
        view.sizingOptions = []
        window.contentView = view
        func paintedColumns() async throws -> [Bool] {
            try await Task.sleep(for: .milliseconds(80))
            view.layoutSubtreeIfNeeded()
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            return [1, 2, 3].map { quarter in
                let x = quarter * bitmap.pixelsWide / 4
                return (0..<bitmap.pixelsHigh).contains { y in
                    (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5
                }
            }
        }
        let first = try await paintedColumns()
        #expect(first == [true, false, true])
        view.rootView = plot(gap: 10...20)
        let next = try await paintedColumns()
        #expect(next == [false, true, true])
        #expect(!window.isVisible)
    }

    @Test func sparklineRemainsVisibleWithoutData() throws {
        _ = NSApplication.shared
        var p = Preferences()
        for id in PluginID.metrics { p.show(id, at: .menu, id == .cpu) }
        p.singles[.cpu]?.mark = .sparkline
        p.singles[.cpu]?.hideText = true
        func render(_ observations: [(Double, Double?)]) throws -> Data {
            var readings = Readings()
            var history = History()
            for (t, v) in observations {
                readings[.cpuLoad] = v
                history.add(readings, at: t, enabled: [.cpu])
            }
            let art = BarDrawing(p, readings, history)
            #expect(art.description.contains(expectedLabel("使用率", "Usage")))
            let rendered = try #require(art.image(preview: true).tiffRepresentation)
            let bitmap = try #require(NSBitmapImageRep(data: rendered))
            let painted = (0..<bitmap.pixelsWide).contains { x in
                (0..<bitmap.pixelsHigh).contains { y in
                    (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2
                }
            }
            #expect(painted)
            return rendered
        }
        let placeholder = try render([])
        for sequence in [[(0.0, nil), (1.0, nil)], [(0, 19), (1, nil), (2, 9)],
                         [(0, 9), (1, 12), (2, nil)], [(0, 15), (4, 16)]] as [[(Double, Double?)]] {
            let unavailable = try render(sequence)
            #expect(Bool(placeholder == unavailable))
        }
        let zero = try render([(0, 0), (1, 0)])
        let change = try render([(0, 3), (1, 87)])
        #expect(Bool(zero != placeholder && zero != change))
        #expect(!History.hasLine([.init(0, 5), .init(1, nil), .init(2, 15)]))
        #expect(History.hasLine([.init(1, 0), .init(2, 0)]))
    }

    @Test func menuOrderKeepsHiddenMembersAndUsesTheDisplayedColumns() throws {
        var prefs = Preferences()
        prefs.pairs = [Pair(.cpu, .memory), Pair(.network, .battery)]
        prefs.extraWidth = 79
        prefs.normalize()
        let community = [PluginReading(id: "demo", name: "Demo", text: "42")]
        for mask in 0..<32 {
            for (index, id) in PluginID.metrics.enumerated() {
                prefs.show(id, at: .menu, mask & (1 << index) != 0)
            }
            for additions in [[], community] {
                let geometry = BarDrawing(prefs, Readings(), History(), community: additions).geometry
                let minimumOnly = geometry.cells.count == 1 && geometry.cells.first?.column == .fallback
                #expect(minimumOnly == (mask == 0 && additions.isEmpty))
                #expect(geometry.size.width == geometry.minimumWidth + (minimumOnly ? 0 : 79))
                let blocks = prefs.blocks
                #expect(blocks.count == 3)
                for block in blocks {
                    let first = try #require(block.first)
                    #expect(prefs.canMove(first, offset: -1) == (block != blocks.first))
                    #expect(prefs.canMove(first, offset: 1) == (block != blocks.last))
                    let width = block.reduce(nil as CGFloat?) { $0 ?? geometry.cell(for: $1)?.frame.width }
                    let visible = block.first { prefs.isShown($0, at: .menu) }
                    #expect(width == geometry.cell(for: visible)?.frame.width)
                    #expect((width != nil) == (visible != nil))
                }
            }
            prefs.move(prefs.order[0], offset: 1)
        }
        #expect(prefs.extraWidth == 79)
    }

    @Test func minimumEntryPreservesCustomWidthForLater() throws {
        var prefs = Preferences()
        prefs.extraWidth = 144
        let before = BarDrawing(prefs, Readings(), History())
        for id in PluginID.metrics { prefs.show(id, at: .menu, false) }
        let small = BarDrawing(prefs, Readings(), History())
        #expect(small.geometry.size.width == 21)
        #expect(small.geometry.size.width == small.geometry.minimumWidth)
        #expect(small.geometry.cells.first?.column == .fallback)
        #expect(prefs.extraWidth == 144)
        for id in Preferences().visibleMetrics { prefs.show(id, at: .menu, true) }
        let restored = BarDrawing(prefs, Readings(), History())
        #expect(restored.geometry == before.geometry)
    }

    @Test func settingsSchemesResolveWithoutOpeningSystemSettings() throws {
        for destination in SettingsLink.allCases {
            let url = try #require(URL(string: destination.deepLink))
            #expect(url.scheme == "x-apple.systempreferences")
            let target = try #require(NSWorkspace.shared.urlForApplication(toOpen: url))
            #expect(Bundle(url: target)?.bundleIdentifier == "com.apple.systempreferences")
        }
        let shared = try #require(URLComponents(string: SettingsLink.sharing.deepLink))
        if #available(macOS 15, *) {
            #expect(shared.queryItems == [URLQueryItem(name: "extensionPointIdentifier", value: "com.apple.share-services")])
        } else {
            #expect(shared.query == "Sharing")
        }
    }

    @Test func viewsFitBothAppearances() throws {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        for scheme in [ColorScheme.light, .dark] {
            for id in PluginID.allCases {
                let route = PanelRoute.detail(id)
                let host = NSHostingView(rootView: PanelView(model: model, size: PanelSize(), route: route,
                    resize: { _ in }).contents.frame(width: 400).environment(\.colorScheme, scheme))
                let fit = host.fittingSize
                #expect(abs(fit.width - 400) < 1)
                #expect(fit.height >= 70 && fit.height < 760)
            }
            let root = NSHostingView(rootView: SettingsRoot(model: model).environment(\.colorScheme, scheme))
            root.sizingOptions = []
            root.frame = .init(x: 0, y: 0, width: 768, height: 536)
            root.layoutSubtreeIfNeeded()
            #expect(root.bounds.width == 768)
        }
    }

    @Test func chargeControlReceivesPointerAndCancelsInPanelAndSettings() async throws {
        let model = AppModel()
        try #require(model.testing)
        defer { model.stop() }
        var sample = Readings()
        sample.battery.present = true
        sample.battery.charge = .init(value: 95, supported: [80, 85, 90, 95, 100])
        model.setBatteryPreview(sample, history: History())
        model.page = .plugin(.battery)
        func find(_ root: NSView) -> ChargeWindowProbe? {
            if let probe = root as? ChargeWindowProbe { return probe }
            for child in root.subviews { if let hit = find(child) { return hit } }
            return nil
        }
        for settings in [false, true] {
            let size = settings ? CGSize(width: 768, height: 820) : CGSize(width: 400, height: 690)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.contentView = nil; window.close() }
            let root = settings ? AnyView(SettingsRoot(model: model)) :
                AnyView(PanelView(model: model, size: PanelSize(), route: .detail(.battery), resize: { _ in }))
            let host = NSHostingView(rootView: root)
            host.sizingOptions = []
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(130))
            let probe = try #require(find(host))
            try #require(probe.bounds.width > 200 && probe.bounds.height >= 26)
            var submissions: [[Int]] = []
            model.onChargeSubmission = { submissions.append([$0, $1]) }
            let original = try #require(probe.pointer)
            var phases: [ChargeWindowProbe.Phase] = []
            probe.pointer = { phase, fraction in phases.append(phase); original(phase, fraction) }
            let r = probe.convert(probe.bounds, to: nil)
            func local(_ type: NSEvent.EventType, _ fraction: CGFloat) throws {
                let pt = CGPoint(x: r.minX + fraction * r.width, y: r.midY)
                let event = try #require(NSEvent.mouseEvent(with: type, location: pt, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                if type == .leftMouseDown {
                    try #require(host.hitTest(pt) === probe)
                    probe.mouseDown(with: event)
                } else if type == .leftMouseDragged { probe.mouseDragged(with: event) }
                else { probe.mouseUp(with: event) }
            }
            try local(.leftMouseDown, 0.7)
            try local(.leftMouseDragged, 0.3)
            NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
            try local(.leftMouseUp, 0.3)
            #expect(phases == [.began, .moved, .ended])
            #expect(submissions.isEmpty)
            try local(.leftMouseDown, 0.9)
            try local(.leftMouseDragged, 0.1)
            #expect(submissions.isEmpty)
            try local(.leftMouseUp, 0.1)
            #expect(submissions == [[80, 95]])
            try local(.leftMouseDown, 0.5)
            try local(.leftMouseUp, 0.5)
            #expect(submissions == [[80, 95], [90, 95]])
            #expect(model.readings.battery.charge.value == 95 && !model.busyCharging && !window.isVisible)
        }
    }

    @Test func chargeSegmentsFollowSupportedValuesAndOnlyReleaseOnce() {
        let state = ChargeLimitState(value: 95, supported: [80, 90, 95, 100])
        var draft = ChargeDraft()
        let down = draft.track(.began, fraction: 0, state: state)
        #expect(down == nil && draft.value == 80)
        let move = draft.track(.moved, fraction: 0.3, state: state)
        #expect(move == nil && draft.value == 90)
        let end = draft.track(.ended, fraction: 1, state: state)
        #expect(end?.target == 100 && end?.expected == 95)
        let late = draft.track(.ended, fraction: 1, state: state)
        #expect(late == nil)
        _ = draft.track(.began, fraction: 0.1, state: state)
        draft.cancel()
        _ = draft.track(.moved, fraction: 0.2, state: state)
        let cancelled = draft.track(.ended, fraction: 0.2, state: state)
        #expect(cancelled == nil && !draft.active)
        _ = draft.track(.began, fraction: 0.8, state: state)
        let changed = draft.track(.ended, fraction: 0.8, state: .init(value: 80, supported: state.supported))
        #expect(changed == nil && !draft.active)
        _ = draft.track(.began, fraction: 0.8, state: .init(value: 90, supported: [90]))
        #expect(!draft.active)
    }

    @Test func chargeEditCancellationIsScopedToItsOwnWindow() throws {
        _ = NSApplication.shared
        let frame = CGRect(x: 0, y: 0, width: 300, height: 90)
        let first = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        let other = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        first.isReleasedWhenClosed = false
        other.isReleasedWhenClosed = false
        defer { first.close(); other.close() }
        let hook = ChargeWindowProbe(frame: .zero)
        let state = ChargeLimitState(value: 95, supported: [80, 85, 90, 95, 100])
        var edits = ChargeDraft()
        var calls = 0
        hook.interrupted = { edits.cancel(); calls += 1 }
        first.contentView = hook
        try #require(hook.window === first)
        for event in [NSWindow.didResignKeyNotification, NSWindow.willMiniaturizeNotification] {
            edits.begin(state)
            edits.move(to: 1)
            NotificationCenter.default.post(name: event, object: other)
            #expect(edits.value == 85)
            NotificationCenter.default.post(name: event, object: first)
            let canceled = edits.finish()
            #expect(canceled == nil)
        }
        #expect(calls == 2)
        first.contentView = nil
        other.contentView = hook
        edits.begin(state)
        edits.move(to: 2)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: first)
        let correct = edits.finish()
        #expect(correct?.target == 90 && calls == 2)
        edits.begin(state)
        edits.move(to: 0)
        other.close()
        let closed = edits.finish()
        #expect(closed == nil && calls >= 3)
        #expect(!first.isVisible && !other.isVisible)
    }

    @Test func hiddenStatusAndDisabledIslandUseVisibleUnpointedPanel() throws {
        _ = NSApplication.shared
        let screen = try #require(NSScreen.screens.first)
        let visible = screen.visibleFrame
        let nominal = MenuAnchor(screen: screen,
            column: CGRect(x: visible.maxX + 290, y: visible.maxY + 40, width: 20, height: 22))
        let center = try #require(MenuAnchor.resolve(constrained: true, current: nil,
            island: nil, status: nominal, screen: screen))
        #expect(!center.pointsToItem && center.column.midX == visible.midX)
        let model = AppModel()
        let panel = PanelController(model)
        defer { panel.close(); model.stop() }
        model.change { $0.island.enabled = false }
        model.statusConstrained = true
        let window = panel.prepare(.detail(.cpu), anchor: center)
        #expect(!window.isVisible)
        #expect(visible.contains(window.frame))
        #expect(abs(window.frame.midX - visible.midX) <= 1)
        let hosted = try #require(window.contentView as? NSHostingView<PanelView>)
        #expect(hosted.rootView.size.tip == nil)
        let shape = PanelBackdrop(tip: hosted.rootView.size.tip).path(in: hosted.bounds)
        #expect(shape.boundingRect.minY == 7)
        let shown = MenuAnchor(screen: screen, column: center.column.offsetBy(dx: 50, dy: 0))
        let correct = MenuAnchor.resolve(constrained: true, current: nil, island: shown, status: nominal, screen: screen)
        #expect(correct?.column == shown.column && correct?.pointsToItem == true)
        let regular = MenuAnchor.resolve(constrained: false, current: center, island: nil, status: shown, screen: screen)
        #expect(regular?.column == shown.column && regular?.pointsToItem == true)
        panel.reposition(shown)
        let tip = try #require(hosted.rootView.size.tip)
        #expect(abs(tip + window.frame.minX - shown.column.midX) <= 1)
        let pointed = PanelBackdrop(tip: tip).path(in: hosted.bounds)
        #expect(pointed.boundingRect.minY < 1)
        panel.reposition(center)
        #expect(hosted.rootView.size.tip == nil)
    }

    @Test func blackCoverNeedsAnUnexpiredHeartbeat() throws {
        _ = NSApplication.shared
        let cover = TimedCover(frame: .init(x: 0, y: 0, width: 240, height: 128), display: WipeDisplay())
        let mask = cover.expiryMask
        #expect(cover.layer?.mask === mask)
        #expect(mask.opacity == 0)
        let reading = ProcessInfo.processInfo.systemUptime
        #expect(cover.renew(until: reading + 45))
        let animation = try #require(mask.animation(forKey: TimedCover.key) as? CAKeyframeAnimation)
        #expect(animation.duration <= WipeDriver.overlayLifetime)
        #expect(animation.duration < WipeDriver.responsivenessLimit)
        #expect(animation.isRemovedOnCompletion)
        #expect(mask.opacity == 0)
        #expect(!cover.renew(until: reading - 1))
        #expect(mask.animation(forKey: TimedCover.key) == nil)
        #expect(mask.opacity == 0)
    }

    @Test func independentLayoutEdit() {
        let model = AppModel()
        defer { model.stop() }
        var p = model.prefs
        let original = p.single(.battery).dial
        model.change { value in
            value.pair(.battery, .network)
            value.lines[.battery]?.field = .health
            value.setEnabled(.wechat, false)
        }
        #expect(model.prefs.paired(.battery))
        #expect(model.prefs.single(.battery).dial == original)
        model.change { $0.show(.battery, at: .menu, false) }
        #expect(model.prefs.menuColumns.contains(.single(.network)))
        #expect(model.prefs.isShown(.battery, at: .island))
        p = model.prefs
        p.show(.battery, at: .menu, true)
        #expect(p.paired(.battery) && p.line(.battery).field == .health)
        #expect(!p.isEnabled(.wechat))
    }
}
