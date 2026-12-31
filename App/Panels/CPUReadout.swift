import BarSpaceCore
import SwiftUI

extension TemperatureSource {
    var title: String {
        switch self {
        case .cpuMean: L10n.text("UI.cpu.mean")
        case .cpuPeak: L10n.text("UI.cpu.peak")
        case .cpuMean30: L10n.text("UI.cpu.mean30")
        case .airport: L10n.text("UI.cpu.airport")
        }
    }

    func explanation(_ data: Readings) -> String {
        guard data.temperature(self) != nil else {
            return L10n.format("UI.cpu.noReading", title)
        }
        switch self {
        case .cpuMean:
            return data.cpuSensorLabel.map { L10n.format("UI.cpu.sensor", $0) } ?? title
        case .cpuPeak: return L10n.text("UI.cpu.peakNote")
        case .cpuMean30:
            return L10n.format("UI.cpu.mean30Note", Int(data.cpuMean30ObservedSeconds.rounded()),
                               data.cpuMean30SampleCount)
        case .airport: return L10n.text("UI.cpu.airportNote")
        }
    }

    static func degrees(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%.1f °C", value)
    }
}

struct TemperaturePicker: View {
    @Binding var source: TemperatureSource

    var body: some View {
        CenteredPicker(L10n.text("UI.cpu.source"), selection: $source,
                       options: TemperatureSource.allCases) { $0.title }.controlSize(.small)
    }
}

struct CPUTrendPicker: View {
    @Binding var temperature: Bool

    var body: some View {
        Picker(L10n.text("UI.cpu.trend"), selection: $temperature) {
            Text(L10n.text("UI.cpu.load")).tag(false)
            Text(L10n.text("UI.cpu.temp")).tag(true)
        }
        .labelsHidden().pickerStyle(.segmented).controlSize(.small)
    }
}

struct ThermalStatus: View {
    let pressure: ThermalPressure?
    let showTitle: Bool

    private var state: (String, Color) {
        switch pressure {
        case .nominal: (L10n.text("UI.cpu.nominal"), .green)
        case .fair: (L10n.text("UI.cpu.fair"), .yellow)
        case .serious: (L10n.text("UI.cpu.serious"), .orange)
        case .critical: (L10n.text("UI.cpu.critical"), .red)
        case nil: (L10n.text("UI.cpu.unknown"), .secondary)
        }
    }

    var body: some View {
        let (title, color) = state
        HStack(spacing: 5) {
            if showTitle { Text(L10n.text("UI.cpu.pressure")).foregroundStyle(.secondary) }
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).fontWeight(.medium)
        }
        .lineLimit(1).minimumScaleFactor(0.82)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text("UI.cpu.pressure"))
        .accessibilityValue(title)
    }
}

struct CPUReadout: View {
    let model: AppModel

    var body: some View {
        let data = model.readings
        let source = model.prefs.cpuTemperatureSource
        let value = TemperatureSource.degrees(data.temperature(source))
        VStack(spacing: 13) {
            HStack(alignment: .center, spacing: 10) {
                MetricBlock(label: L10n.text("UI.cpu.usage"), value: data.string(.cpuLoad),
                            size: 28, color: PluginID.cpu.tint, alignment: .leading)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(value)
                        .font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
                        .accessibilityLabel(source.title).accessibilityValue(value)
                    TemperaturePicker(source: model.binding(\.cpuTemperatureSource))
                        .frame(width: 166)
                }
            }
            HStack(spacing: 6) {
                CPUTrendPicker(temperature: model.binding(\.cpuTrendTemperature))
                    .frame(width: 166)
                Spacer(minLength: 0)
                ThermalStatus(pressure: data.thermalPressure, showTitle: true)
                    .font(.system(size: 11.5))
            }
            if model.prefs.cpuTrendTemperature {
                TemperatureTrend(history: model.history, source: source)
                    .id(source)
            } else {
                TrendView(history: model.history, primary: .cpuLoad, color: PluginID.cpu.tint)
            }
        }
    }
}
