import SwiftUI
import BarSpaceCore
import BarSpaceSystem

struct CablePanel: View {
    let model: AppModel
    private var monitor: CableMonitor { model.cables }
    private var connected: [CablePort] { monitor.ports.filter(\.connected) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.text("Cable.connections")).font(.headline)
                Spacer()
                if monitor.loading { ProgressView().controlSize(.small) }
                SmallIcon(L10n.text("Cable.refresh"), "arrow.clockwise", disabled: monitor.loading) {
                    monitor.refresh()
                }.help(L10n.text("Cable.refresh"))
            }
            if monitor.failed {
                Text(L10n.text("Cable.unavailable")).foregroundStyle(.secondary)
            } else if connected.isEmpty {
                Text(L10n.text(monitor.loading ? "Cable.reading" : "Cable.empty"))
                    .foregroundStyle(.secondary).padding(.vertical, 10)
            } else {
                ForEach(connected) { port in
                    CableReport(port: port)
                }
                if model.prefs.isEnabled(.battery), model.readings.battery.plugged == true {
                    let power = model.readings.battery
                    if let contract = power.contract {
                        summary("Cable.contract", contract.power, icon: "bolt")
                    }
                    if let input = power.inputWatts, input.isFinite, input >= 0 {
                        summary("Cable.input", L10n.format("Cable.inputValue", input), icon: "powerplug")
                    }
                }
            }
            if !monitor.monitoring && !monitor.failed {
                Text(L10n.text("Cable.manual")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private func summary(_ key: String, _ value: String, icon: String) -> some View {
        HStack {
            Label(L10n.text(key), systemImage: icon)
            Spacer()
            Text(value).monospacedDigit()
        }.font(.callout).accessibilityElement(children: .combine)
    }
}

struct CableReport: View {
    let port: CablePort
    @Environment(\.colorScheme) private var scheme
    @State private var expanded = false

    private func rate(_ value: Int) -> String {
        let number = Double(value) / 1000
        return value >= 1000 ? number.formatted(.number.precision(.fractionLength(0...3))) + " Gb/s" : "\(value) Mb/s"
    }
    private var usb: String {
        if let speed = port.usbMbps { return rate(speed) }
        if port.fabric { return L10n.text("Cable.fabric") }
        if port.usb3 { return "USB 3" }
        if port.usb2 { return "USB 2" }
        return "—"
    }
    private var capability: String {
        var details: [String] = []
        if let power = port.identity?.milliwatts {
            details.append((Double(power) / 1000).formatted(.number.precision(.fractionLength(0...2))) + " W")
        }
        if let speed = port.identity?.megabitsPerSecond { details.append(rate(speed)) }
        return details.isEmpty ? L10n.text("Cable.unknown") : details.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(L10n.format("Cable.port", port.id), systemImage: "cable.connector").font(.headline)
                Spacer()
                Text(L10n.text("Cable.online")).font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 4) {
                metric("Cable.selected",
                       port.selected?.power ?? "—", color: .green)
                metric("Cable.usb", usb, color: .cyan)
                metric("Cable.video", port.displayMbps.map(rate) ?? (port.display ? "DP" : "—"), color: .blue)
            }
            if let profile = port.selected {
                line("Cable.power", profile.profile)
            }
            if let lanes = port.lanes, let speed = port.laneMbps {
                line("Cable.dp", "\(lanes) × " + rate(speed))
            }
            if port.display && port.lanes == 4 && port.usb2 && !port.usb3 && !port.fabric {
                Text(L10n.text("Cable.lanes")).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !port.profiles.isEmpty {
                DisclosureGroup(isExpanded: $expanded) {
                    VStack(spacing: 6) {
                        ForEach(Array(port.profiles.enumerated()), id: \.offset) { _, profile in
                            HStack {
                                Text(profile.profile)
                                Spacer()
                                if port.selected == profile {
                                    Image(systemName: "checkmark").accessibilityLabel(L10n.text("Cable.selected"))
                                }
                                Text(profile.power)
                            }.font(.callout).monospacedDigit().accessibilityElement(children: .combine)
                        }
                    }.padding(.top, 6)
                } label: { Text(L10n.text("Cable.options")).font(.callout) }
            }
            Divider()
            line("Cable.declared", capability)
            if port.identity == nil {
                Text(L10n.text("Cable.noMarker")).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(Color.subtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func line(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(L10n.text(key)).foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }.font(.callout).accessibilityElement(children: .combine)
    }

    private func metric(_ key: String, _ value: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 16, weight: .semibold)).monospacedDigit()
                .foregroundStyle(scheme == .dark ? color : Color(nsColor: NSColor(color).blended(withFraction: 0.36, of: .black) ?? .labelColor)).lineLimit(1).minimumScaleFactor(0.72)
            Text(L10n.text(key)).font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text(key))
        .accessibilityValue(value == "—" ? L10n.text("Cable.unknown") : value)
    }
}
