import SwiftUI
import BarSpaceCore

struct OverviewView: View {
    let model: AppModel
    private var cards: [PluginID] { model.prefs.overviewItems.filter { $0 != .battery } }
    var body: some View {
        VStack(spacing: 10) {
            if model.prefs.overviewItems.isEmpty {
                VStack(spacing: 9) {
                    Image(systemName: "square.grid.2x2").font(.largeTitle).foregroundStyle(.secondary)
                    Text(L10n.text("UI.overview.empty")).font(.headline)
                    Button(L10n.text("UI.overview.choose")) { model.go(.plugins) }
                }.padding(.vertical, 26)
            }
            ForEach(0..<((cards.count + 1) / 2), id: \.self) { row in
                let pair = Array(cards.dropFirst(row * 2).prefix(2))
                HStack(spacing: 10) {
                    ForEach(pair) { id in
                        Button { model.reveal(.detail(id)) } label: {
                            SummaryCard(model: model, id: id)
                        }.buttonStyle(TilePress()).accessibilityHint(L10n.format("UI.overview.details", id.title))
                    }
                }
            }
            if model.prefs.isShown(.battery, at: .overview) {
                Button { model.reveal(.detail(.battery)) } label: {
                    let r = model.readings
                    HStack(spacing: 8) {
                        Image(systemName: PluginID.battery.symbol)
                            .foregroundStyle(PluginID.battery.tint).font(.system(size: 17))
                        Text(PluginID.battery.title).font(.system(size: 12, weight: .medium))
                        Text(r.string(.level)).font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit()
                        Spacer(minLength: 0)
                        if r.battery.state == .limited, let limit = r.battery.charge.value {
                            Text(L10n.format("UI.overview.atLimit", limit)).lineLimit(1).minimumScaleFactor(0.8)
                        } else {
                            Text(r.string(.supply)).lineLimit(1).minimumScaleFactor(0.82)
                            if r.battery.runtimeMinutes != nil { Text(r.string(.runtime, mode: .compact)) }
                            if let limit = r.battery.charge.value {
                                Text(limit == 100 ? L10n.text("UI.charge.unlimited") : L10n.format("UI.overview.limit", limit))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    }
                    .font(.system(size: 12)).padding(.horizontal, 13).frame(height: 46)
                    .contentShape(Rectangle())
                }.buttonStyle(TilePress())
            }
        }
    }
}

private struct TilePress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Tile(configuration: configuration) }
    private struct Tile: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovered = false
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            configuration.label
                .background(Color.primary.opacity(configuration.isPressed ? 0.115 : hovered ? 0.08 : 0.043), in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(hovered ? 0.14 : 0.068), lineWidth: 0.7))
                .contentShape(shape)
                .onHover { hovered = $0 }
        }
    }
}

private struct SummaryCard: View {
    let model: AppModel
    let id: PluginID

    var body: some View {
        let r = model.readings
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: id.symbol).foregroundStyle(id.tint).font(.system(size: 12))
                Text(id.title).font(.system(size: 12, weight: .medium))
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
            }
            if id == .network {
                VStack(alignment: .leading, spacing: 4) {
                    speed("arrow.up", .upload, .upload)
                    speed("arrow.down", .download, .download)
                }.frame(height: 47)
                TrendView(history: model.history, primary: .upload, color: .upload,
                          secondary: .download, small: true).frame(height: 20).clipped()
            } else {
                HStack(alignment: .center, spacing: 8) {
                    Text(r.string(id.primary)).font(.system(size: 23, weight: .semibold, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.78)
                        .layoutPriority(1)
                    if id != .disk {
                        TrendView(history: model.history, primary: id.trend, color: id.tint, small: true)
                            .frame(minWidth: 24)
                    }
                }.frame(height: 36)
                VStack(alignment: .leading, spacing: 6) {
                    FillMeter(fraction: r.fraction(id.primary), tint: id.tint)
                    Text(supplement).font(.system(size: 11.5)).monospacedDigit()
                        .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.80)
                }.frame(height: 31)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 13).padding(.vertical, 12).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var supplement: String {
        let r = model.readings
        switch id {
        case .memory: return L10n.format("UI.overview.memory", r.string(.memoryUsed), r.string(.memoryPressure))
        case .disk: return L10n.format("UI.overview.disk", r.string(.diskFree))
        default: return L10n.format("UI.overview.chip", r.string(.cpuTemperature))
        }
    }
    private func speed(_ direction: String, _ field: Field, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: direction).font(.system(size: 11, weight: .bold))
                .foregroundStyle(color).accessibilityLabel(field.title)
            Text(model.readings.string(field)).monospacedDigit()
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.85)
        }
    }
}

/// Keep measured input and negotiated ceiling together even when a time to full appears.
struct PowerInputDisplay {
    let label: String
    let value: String
    let help: String
    let spoken: String

    init?(_ battery: BatteryInfo) {
        guard battery.plugged == true else { return nil }
        let input = battery.inputWatts
        let active = battery.contract
        let capacity = active?.power ?? battery.adapterWatts.map { "\($0) W" }
        let kind = active != nil ? L10n.text("UI.battery.contract") : L10n.text("UI.battery.adapter")
        if let active {
            help = L10n.format("UI.battery.profile", active.profile)
        } else if capacity != nil {
            help = L10n.text("UI.battery.adapterNote")
        } else {
            help = L10n.text("UI.battery.inputNote")
        }
        let title = L10n.text("UI.battery.input")
        if let input, let capacity {
            label = active != nil ? L10n.text("UI.battery.inputContract") : L10n.text("UI.battery.inputAdapter")
            value = L10n.format("UI.battery.inputPair", input, capacity)
            spoken = [title, L10n.format("UI.battery.inputPower", input), kind, capacity].joined(separator: " ")
        } else if let input {
            label = title
            value = L10n.format("UI.battery.inputPower", input)
            spoken = label + " " + value
        } else if let capacity {
            label = kind
            value = capacity
            spoken = label + " " + value
        } else { return nil }
    }
}

struct StatusDetails: View {
    let model: AppModel
    let id: PluginID
    private var r: Readings { model.readings }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            if let message = r.unavailable[id] {
                Hint(message, icon: "exclamationmark.circle", warning: true)
            }
            switch id {
            case .cpu:
                headline(L10n.text("UI.cpu.usage"), .cpuLoad, extra: r.string(.cpuTemperature), note: Field.cpuTemperature.title)
                chart()
                trio([
                    (L10n.text("UI.cpu.user"), .cpuUser),
                    (L10n.text("UI.cpu.system"), .cpuSystem),
                    (L10n.text("UI.cpu.idle"), .cpuIdle)
                ])
                Hint(r.cpuSensorLabel.map { L10n.format("UI.cpu.sensor", $0) } ?? L10n.text("UI.cpu.noTemperature"))
            case .memory:
                headline(L10n.text("UI.memory.usage"), .memoryLoad, extra: r.string(.memoryPressure), note: Field.memoryPressure.title)
                chart()
                trio([
                    (L10n.text("UI.memory.used"), .memoryUsed),
                    (L10n.text("UI.memory.available"), .memoryFree),
                    (L10n.text("UI.memory.availableRatio"), .memoryRemaining),
                    (L10n.text("UI.memory.swap"), .swap)
                ])
                Hint(L10n.format("UI.memory.note", Format.bytes(r.memoryCapacity, binary: true)))
            case .disk:
                headline(L10n.text("UI.disk.usage"), .diskLoad, extra: r.string(.diskFree), note: Field.diskFree.title)
                FillMeter(fraction: r.fraction(.diskLoad), tint: id.tint)
                HStack {
                    Text(L10n.format("UI.disk.used", r.string(.diskUsed)))
                    Spacer()
                    Text(L10n.format("UI.disk.available", r.string(.diskRemaining)))
                    Spacer()
                    Text(L10n.format("UI.disk.total", Format.bytes(r.diskCapacity)))
                }.font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
                Divider()
                directions(.diskRead, .diskWrite,
                           names: (L10n.text("UI.disk.read"), L10n.text("UI.disk.write")), colors: (.orange, .purple))
                TrendView(history: model.history, primary: .diskRead, color: .orange,
                          secondary: .diskWrite, secondColor: .purple)
                Hint(L10n.text("UI.disk.note"))
            case .network:
                directions(.upload, .download,
                           names: (L10n.text("UI.network.upload"), L10n.text("UI.network.download")), colors: (.upload, .download))
                TrendView(history: model.history, primary: .upload, color: .upload, secondary: .download)
                Divider()
                NetworkUsageView(model: model, details: false)
            case .battery:
                battery
            default: EmptyView()
            }
        }.monospacedDigit()
    }

    private func headline(_ title: String, _ field: Field, extra: String, note: String) -> some View {
        HStack(alignment: .lastTextBaseline) {
            MetricBlock(label: title, value: r.string(field), size: 28, color: id.tint, alignment: .leading)
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text(extra).font(.system(size: 18, weight: .semibold, design: .rounded))
                Text(note).font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
    }

    private func chart() -> some View {
        TrendView(history: model.history, primary: id.trend, color: id.tint)
    }

    private func trio(_ metrics: [(String, Field)]) -> some View {
        HStack(spacing: 2) {
            ForEach(metrics, id: \.1) { name, key in
                MetricBlock(label: name, value: r.string(key), size: 15)
            }
        }.padding(.vertical, 10).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
    }

    private func directions(_ a: Field, _ b: Field,
                           names: (String, String), colors: (Color, Color)) -> some View {
        HStack {
            MetricBlock(label: "↑ \(names.0)", value: r.string(a), size: 20, color: colors.0)
            Divider().frame(height: 32)
            MetricBlock(label: "↓ \(names.1)", value: r.string(b), size: 20, color: colors.1)
        }
    }

    private var battery: some View {
        let input = PowerInputDisplay(r.battery)
        return VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 4) {
                MetricBlock(label: L10n.text("UI.battery.level"), value: r.string(.level), size: 22, color: id.tint)
                MetricBlock(label: L10n.text("UI.battery.supply"), value: r.string(.supply), size: 15)
                if let input {
                    MetricBlock(label: input.label, value: input.value, size: 17)
                        .accessibilityLabel(input.spoken).accessibilityValue("")
                        .accessibilityHint(input.help).help(input.help)
                } else if r.battery.state == .charging, let minutes = BatteryInfo.validDuration(r.battery.minutesToFull) {
                    MetricBlock(label: L10n.text("UI.battery.timeToFull"),
                                    value: Format.duration(minutes, compact: true), size: 18)
                } else if r.battery.plugged == true, let limit = r.battery.charge.value {
                    MetricBlock(label: L10n.text("UI.battery.systemLimit"),
                                value: limit == 100 ? L10n.text("UI.charge.unlimited") : "\(limit)%", size: 16)
                } else {
                    MetricBlock(label: L10n.text("UI.battery.timeLeft"),
                                    value: r[.runtime] == nil ? L10n.text("UI.battery.noEstimate") : r.string(.runtime, mode: .compact), size: 18)
                }
            }
            HStack(spacing: 1) {
                ForEach([Field.watts, .batteryTemperature, .health, .cycles]) { key in
                    MetricBlock(label: key == .watts ? L10n.text("UI.battery.power") :
                                    key == .batteryTemperature ? L10n.text("UI.battery.temperature") : key.title,
                                value: r.string(key), size: 13.5)
                }
            }
            .padding(.vertical, 12).padding(.horizontal, 5)
            .background(.primary.opacity(0.043), in: RoundedRectangle(cornerRadius: 10))
            if r.battery.present {
                ChargeLimitView(model: model)
                if !model.busyCharging, model.chargeError == nil, let note = r.supplyExplanation {
                    Hint(note, icon: "info.circle")
                }
                PanelSeparator()
                VStack(spacing: 7) {
                    HStack {
                        Text(L10n.text("UI.battery.power")).font(.system(size: 12, weight: .medium))
                        Spacer()
                        if r.battery.state == .charging, input != nil,
                           let minutes = BatteryInfo.validDuration(r.battery.minutesToFull) {
                            Text(L10n.format("UI.battery.fullEstimate", Format.duration(minutes, compact: true)))
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        if let w = r.battery.loadWatts {
                            Text(L10n.format("UI.battery.systemWatts", w)).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                    TrendView(history: model.history, primary: .watts, color: id.tint)
                }
                JumpRow(text: L10n.text("UI.battery.settings"), symbol: "arrow.up.forward.square") { model.open(.battery) }
            }
        }
    }
}
