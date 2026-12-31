import AppKit
import BarSpaceCore
import SwiftUI
import Testing

@Suite("CPU 温度面板", .serialized)
@MainActor struct ThermalPanelTests {
    private func sampleModel() throws -> AppModel {
        _ = NSApplication.shared
        let model = AppModel()
        try #require(model.testing)
        var series = History()
        var sample = Readings()
        for tick in 0...60 {
            let now = Double(tick)
            let t = sin(now / 4) * 5 + (tick >= 38 ? 15.0 : 0.0)
            sample[.cpuLoad] = 40 + sin(now) * 12
            sample[.cpuSystem] = 15
            sample[.cpuUser] = (sample[.cpuLoad] ?? 0) - 15
            sample[.cpuIdle] = 100 - (sample[.cpuLoad] ?? 0)
            if tick.isMultiple(of: 3) {
                sample.cpuTemperatureSampledAt = now
                sample[.cpuTemperature] = 70 + t
                sample.cpuPeakTemperature = tick == 24 ? nil : 83 + t
                sample.cpuMean30Temperature = 70 + max(0, now - 37) / 2
                sample.cpuMean30SampleCount = min(11, tick / 3 + 1)
                sample.cpuMean30ObservedSeconds = min(now, 30)
                sample.airportTemperature = 56 + t / 6
            }
            sample.batteryTemperatureSampledAt = now
            sample[.batteryTemperature] = 34 + t / 20
            sample.thermalPressure = .fair
            sample.cpuSensorLabel = L10n.format("Core.sampler.sensors", 18)
            series.add(sample, at: now, enabled: [.cpu, .battery])
        }
        model.setBatteryPreview(sample, history: series)
        return model
    }

    @Test func temperatureScaleAndHoverPreserveRealGaps() throws {
        #expect(TemperatureAxis([]) == nil)
        #expect(TemperatureAxis([.init(60, nil)]) == nil)
        let flat = try #require(TemperatureAxis([.init(6, 90), .init(9, 90)]))
        #expect(flat.lower < 90 && flat.upper > 90 && flat.ticks.count >= 4)
        let high = try #require(TemperatureAxis([.init(60, 103.4)]))
        #expect(high.upper > 103.4 && high.lower < 103.4)
        let model = try sampleModel()
        defer { model.stop() }
        let peak = TemperatureTrend(history: model.history, source: .cpuPeak)
        #expect(peak.series.count == 21 && peak.end == 60)
        #expect(peak.selection(at: 36).value == nil)
        #expect(peak.selection(at: 37).value == nil)
        #expect(peak.selection(at: 1).value == model.readings.cpuPeakTemperature)
        #expect(peak.selection(at: 0).time == 60)
        let air = TemperatureTrend(history: model.history, source: .airport)
        #expect(air.selection(at: 36).value != nil)
        #expect(TemperatureSource.degrees(nil) == "—")
        #expect(TemperatureSource.degrees(0) == "0.0 °C")
    }

    @Test func switchingDetailSourceNeverRelabelsOtherSurfaces() throws {
        let model = try sampleModel()
        defer { model.stop() }
        let mean = model.readings[.cpuTemperature]
        #expect(model.readings[.batteryTemperature] != nil)
        #expect(TemperatureSource.allCases == [.cpuMean, .cpuPeak, .cpuMean30, .airport])
        let oldMenu = model.readings.string(.cpuTemperature, mode: .compact)
        let original = model.history
        for source in TemperatureSource.allCases {
            model.binding(\.cpuTemperatureSource).wrappedValue = source
            model.binding(\.cpuTrendTemperature).wrappedValue = true
            #expect(model.prefs.cpuTemperatureSource == source)
            #expect(model.readings.temperature(source) != nil)
            #expect(model.readings[.cpuTemperature] == mean)
            #expect(model.readings.string(.cpuTemperature, mode: .compact) == oldMenu)
            #expect(model.history == original)
        }
        model.change { $0.setEnabled(.battery, false) }
        #expect(model.readings[.batteryTemperature] == nil)
        #expect(model.history[.batteryTemperature].isEmpty)
        #expect(!model.history[temperature: .cpuPeak].isEmpty)
        for source in TemperatureSource.allCases {
            #expect(model.history[temperature: source] == original[temperature: source])
        }
    }

    @Test @available(macOS 26, *)
    func nativeBatteryRetainsItsTemperature() throws {
        let model = try sampleModel()
        defer { model.stop() }
        var data = model.readings
        data.battery.present = true
        data.battery.state = .onBattery
        data.battery.charge = .init(value: 95, supported: [80, 85, 90, 95, 100])
        data[.batteryTemperature] = 32.5
        model.setBatteryPreview(data, history: model.history)
        let view = NativeBatteryView(model: model)
        try #require(view.refresh())
        let nodes = try #require(view.accessibilityChildren() as? [NSAccessibilityElement])
        let temperature = try #require(nodes.first { $0.accessibilityLabel() == L10n.text("UI.battery.temperature") })
        #expect(temperature.accessibilityValue() as? String == data.string(.batteryTemperature))
    }

    @Test func thermalSourcesAndBothTrendsRender() async throws {
        let model = try sampleModel()
        defer { model.stop() }
        let views = NativeLayoutTests()
        func panel(_ name: String, dark: Bool) async throws {
            let size = PanelSize()
            let item = PanelView(model: model, size: size, route: .detail(.cpu), resize: { _ in })
            let height = ceil(NSHostingView(rootView: item.contents.frame(width: 400)).fittingSize.height) + 7
            #expect(height > 300 && height < 540)
            size.height = height
            // Give the offscreen glass a neutral backing, never a desktop capture.
            let preview = item.background(Color(white: dark ? 0.12 : 0.97), in: PanelBackdrop(tip: size.tip))
            try await views.draw(preview, as: name, size: CGSize(width: 400, height: height), dark: dark)
        }
        try await panel("CPUUsage", dark: false)
        for source in TemperatureSource.allCases {
            model.change {
                $0.cpuTrendTemperature = true
                $0.cpuTemperatureSource = source
            }
            try await panel("CPUTemp-" + source.rawValue, dark: source != .cpuPeak)
        }
        model.change { $0.setEnabled(.battery, false) }
        try await panel("CPUTemp-Off", dark: true)
        model.page = .plugin(.cpu)
        try await views.draw(SettingsRoot(model: model), as: "CPUSourceSettings",
                             size: CGSize(width: 768, height: 600), dark: false)
    }
}
