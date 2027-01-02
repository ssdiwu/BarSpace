import SwiftUI
import BarSpaceCore
import BarSpaceSystem

extension CablePort.Location {
    var label: String {
        switch self {
        case .left: L10n.text("Cable.position.left")
        case .right: L10n.text("Cable.position.right")
        case .front: L10n.text("Cable.position.front")
        case .back: L10n.text("Cable.position.back")
        case .leftBack: L10n.text("Cable.position.left-back")
        case .leftFront: L10n.text("Cable.position.left-front")
        case .rightBack: L10n.text("Cable.position.right-back")
        case .rightFront: L10n.text("Cable.position.right-front")
        }
    }
}

extension CablePort {
    /// Count USB-C ports from the hinge, including vacant ones. Never infer
    /// their order from the registry index or the currently occupied set.
    func positionLabel(in ports: [CablePort], compact: Bool = false, host: CableHost = .current) -> String? {
        guard let location, ports.filter({ $0.location == location }).count == 1 else { return nil }
        if compact { return location.label }
        let known = ports.compactMap(\.location)
        let complete = host.specification?.count == ports.count &&
            known.count == ports.count && Set(known).count == known.count
        let side = location.rawValue.split(separator: "-").first
        let sameSide = known.filter { $0.rawValue.split(separator: "-").first == side }
        if complete && sameSide.count == 2 && host.specification?.family.hasPrefix("MacBook") == true {
            if sameSide.contains(.leftBack) && sameSide.contains(.leftFront) {
                return L10n.text(location == .leftBack ? "Cable.leftFirst" : "Cable.leftSecond")
            }
            if sameSide.contains(.rightBack) && sameSide.contains(.rightFront) {
                return L10n.text(location == .rightBack ? "Cable.rightFirst" : "Cable.rightSecond")
            }
        }
        if complete && sameSide.count == 1 {
            if location == .left { return L10n.text("Cable.leftOnly") }
            if location == .right { return L10n.text("Cable.rightOnly") }
        }
        return location.label
    }
}

struct CablePanel: View {
    let model: AppModel
    @State private var inspecting = false
    private var monitor: CableMonitor { model.cables }
    private var connected: [CablePort] { monitor.ports.filter(\.detected) }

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
                    CableReport(port: port, placement: port.positionLabel(in: monitor.ports))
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
            CableInspector(ports: monitor.ports, expanded: $inspecting)
        }
        // A CC-only insertion can change a persistent port without creating a
        // device. Check again only while this specific panel is on screen.
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                guard !Task.isCancelled, model.panel == .detail(.cables) else { return }
                monitor.refreshIfIdle()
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

extension CablePort {
    func cableRate(_ value: Double) -> String {
        let scaled = value >= 1000 ? value / 1000 : value
        return scaled.formatted(.number.precision(.fractionLength(0...3))) + (value >= 1000 ? " Gb/s" : " Mb/s")
    }
    var ratingText: String {
        var details: [String] = []
        // Only decoded SOP′ ratings carry a signaling generation. The active
        // link speed and the computer's port capabilities cannot supply it.
        if let speed = identity?.megabitsPerSecond {
            if speed == 80_000 { details.append("USB4 Gen 4") }
            if speed == 40_000 { details.append("USB4 Gen 3") }
            details.append(cableRate(Double(speed)))
        }
        if let power = identity?.milliwatts {
            details.append((Double(power) / 1000).formatted(.number.precision(.fractionLength(0...2))) + " W")
        }
        return details.isEmpty ? L10n.text("Cable.unknown") : details.joined(separator: " · ")
    }
}

/// A USB host budget is never a measurement or a cable rating.
struct DevicePowerRow: View {
    let allocation: USBPowerAllocation
    var showsPowerAbove = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(L10n.text(showsPowerAbove ? "Cable.toDevice" : "Cable.allocation"))
                .foregroundStyle(.secondary).layoutPriority(1)
            Spacer(minLength: 2)
            Text(showsPowerAbove ? allocation.profile : allocation.summary)
                .monospacedDigit().multilineTextAlignment(.trailing)
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text("Cable.allocation") + " " + allocation.summary)
        .accessibilityHint(L10n.text("Cable.allocationHint"))
    }
}

struct CableReport: View {
    let port: CablePort
    var placement: String? = nil
    @Environment(\.colorScheme) private var scheme
    @State private var expanded = false

    private var usb: String {
        if let speed = port.usbMbps { return port.cableRate(speed) }
        if port.fabric { return L10n.text("Cable.fabric") }
        if port.usb3 { return "USB 3" }
        if port.usb2 { return "USB 2" }
        return "—"
    }
    var capability: String { port.ratingText }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Label(L10n.format("Cable.port", port.id), systemImage: "cable.connector").font(.headline)
                    if let placement { Text(placement).font(.callout).foregroundStyle(.secondary) }
                }.accessibilityElement(children: .combine)
                Spacer()
                Text(L10n.text(port.awaitingPeer
                    ? (port.identity == nil ? "Cable.contact" : "Cable.identified") : "Cable.online"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !port.awaitingPeer {
                HStack(alignment: .top, spacing: 4) {
                    if port.selected == nil, let allocation = port.devicePower {
                        metric("Cable.allocation", allocation.power, color: .green)
                            .accessibilityHidden(true) // Announced with voltage and current in DevicePowerRow.
                    } else {
                        metric("Cable.selected", port.selected?.power ?? "—", color: .green)
                    }
                    metric(port.usb2 && !port.usb3 && !port.fabric && port.usbMbps != nil
                        ? "Cable.usb2Now" : "Cable.usb", usb, color: .cyan)
                    metric("Cable.video", port.displayMbps.map { port.cableRate(Double($0)) } ?? (port.display ? "DP" : "—"), color: .blue)
                }
                if let profile = port.selected {
                    line("Cable.power", profile.profile)
                }
                if let allocation = port.devicePower {
                    VStack(alignment: .leading, spacing: 4) {
                        DevicePowerRow(allocation: allocation, showsPowerAbove: port.selected == nil)
                        Text(L10n.text("Cable.allocationHint"))
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityHidden(true)
                    }
                }
                if let companion = port.compatibilityMbps {
                    line("Cable.companion", port.cableRate(companion))
                }
                if let lanes = port.lanes, let speed = port.laneMbps {
                    line("Cable.dp", "\(lanes) × " + port.cableRate(Double(speed)))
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
            }
            Divider()
            line(port.identity?.vendorReported == false ? "Cable.reported" : "Cable.declared", capability)
            if port.identity?.vendorReported == false {
                Text(L10n.text("Cable.unverified")).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let current = port.usbMbps, let rated = port.identity?.megabitsPerSecond,
               current < Double(rated), !port.awaitingPeer {
                Text(L10n.text("Cable.different")).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if port.awaitingPeer || port.identity == nil {
                Text(L10n.text(port.awaitingPeer
                    ? (port.identity == nil ? "Cable.contactHint" : "Cable.identifiedHint")
                    : "Cable.noMarker")).font(.caption).foregroundStyle(.secondary)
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
