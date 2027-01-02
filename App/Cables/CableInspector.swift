import SwiftUI
import BarSpaceCore
import BarSpaceSystem

struct CableInspector: View {
    static let anchor = "cables.inspector"
    let ports: [CablePort]
    @Binding var expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                expanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle").accessibilityHidden(true)
                    Text(L10n.text(expanded ? "Cable.hideSpecs" : "Cable.showSpecs"))
                    Spacer(minLength: 2)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold)).accessibilityHidden(true)
                }
                .font(.callout)
                .foregroundStyle(.tint)
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(Self.anchor)
            .accessibilityValue(L10n.text(expanded ? "Cable.expanded" : "Cable.collapsed"))
            .id(Self.anchor)
            if expanded {
                CableSpecifications(host: .current, ports: ports)
            }
        }
    }
}

extension CableHost {
    var reference: URL? {
        let language = Bundle.preferredLocalizations(from: ["zh-Hans", "en"]).first == "en" ? "en-us" : "zh-cn"
        return URL(string: "https://support.apple.com/\(language)/\(specification?.article ?? 109523)")
    }
}

private extension MacPortSpecification.Technology {
    var label: String {
        switch self {
        case .tb5: L10n.text("Cable.tb5")
        case .tb4: L10n.text("Cable.tb4")
        case .tb3USB4: L10n.text("Cable.tb3")
        case .usb10: "USB 3 · 10 Gb/s"
        case .usb2: "USB 2 · 480 Mb/s"
        }
    }
}

struct CableSpecifications: View {
    let host: CableHost
    let ports: [CablePort]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline) {
                    Text([host.specification?.family ?? "Mac", host.identifier]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.callout.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    if let url = host.reference {
                        Link(destination: url) {
                            HStack(spacing: 3) {
                                Text(L10n.text(host.specification == nil ? "Cable.appleHelp" : "Cable.appleSpecs"))
                                Image(systemName: "arrow.up.right").accessibilityHidden(true)
                            }.font(.caption).frame(minHeight: 22).contentShape(Rectangle())
                        }.help(url.absoluteString)
                    }
                }
                if let spec = host.specification {
                    Text(L10n.format("Cable.portLimits", spec.count))
                        .font(.caption).foregroundStyle(.secondary)
                    official(spec)
                    if !ports.isEmpty && ports.count != spec.count {
                        hint(L10n.format("Cable.partial", ports.count))
                    }
                } else {
                    hint(L10n.text("Cable.noModel"))
                }
            }
            if !ports.isEmpty {
                ForEach(ports) { port in
                    Divider()
                    report(port)
                }
                if ports.contains(where: { $0.detected && !$0.awaitingPeer && !$0.fabric && $0.usbMbps != nil }) {
                    hint(L10n.text("Cable.linkNote"))
                }
            }
        }
        .padding(12)
        .background(Color.subtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func official(_ spec: MacPortSpecification) -> some View {
        switch spec.layout {
        case let .uniform(technology):
            Text(technology.label).font(.callout.weight(.medium))
        case let .desktop(front, rear):
            line(L10n.format("Cable.frontCount", 2), front.label)
            line(L10n.format("Cable.backCount", spec.count - 2), label(for: rear) ?? L10n.text("Cable.rearUnknown"))
        case .neo:
            line(L10n.text("Cable.position.left-back"), MacPortSpecification.Technology.usb10.label)
            line(L10n.text("Cable.position.left-front"), MacPortSpecification.Technology.usb2.label)
        case .mixedIMac:
            line(L10n.text("Cable.boltIcon"), MacPortSpecification.Technology.tb3USB4.label)
            line(L10n.text("Cable.noBoltIcon"), MacPortSpecification.Technology.usb10.label)
        }
        if spec.technology(at: "back") == .tb5 {
            hint(L10n.text("Cable.boost"))
            if spec.article == 128108 { hint(L10n.text("Cable.usb4Limit")) }
        }
    }

    private func label(for technology: MacPortSpecification.Technology?) -> String? {
        if technology == .tb5 && host.specification?.article == 128108 { return L10n.text("Cable.tb5Only") }
        return technology?.label
    }

    func technology(for port: CablePort) -> MacPortSpecification.Technology? {
        guard let spec = host.specification else { return nil }
        guard ports.count <= spec.count else { return nil }
        switch spec.layout {
        case .neo:
            guard ports.filter({ $0.location == port.location }).count == 1 else { return nil }
        case .desktop:
            // Several connectors can legitimately share the same broad
            // location. Do not assign a speed to an overfull group.
            guard let location = port.location else { return nil }
            let side = location.rawValue.split(separator: "-").last
            let observed = ports.filter { $0.location?.rawValue.split(separator: "-").last == side }.count
            guard observed <= (side == "front" ? 2 : spec.count - 2) else { return nil }
        case .uniform, .mixedIMac: break
        }
        return spec.technology(at: port.location?.rawValue)
    }

    @ViewBuilder private func report(_ port: CablePort) -> some View {
        let technology = technology(for: port)
        let location = port.positionLabel(in: ports, host: host)
        HStack(alignment: .firstTextBaseline) {
            Text(L10n.format("Cable.port", port.id)).font(.callout.weight(.semibold))
            if let location { Text(location).font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 2)
            if !port.detected { Text(L10n.text("Cable.idle")).font(.caption).foregroundStyle(.secondary) }
        }.accessibilityElement(children: .combine)
        if let spec = host.specification, spec.technology(at: nil) == nil {
            line(L10n.text("Cable.thisPort"), label(for: technology) ?? L10n.text("Cable.unmapped"))
        }
        if port.detected {
            line(L10n.text("Cable.currentLink"), port.linkDescription)
            line(L10n.text(port.identity?.vendorReported == false ? "Cable.reported" : "Cable.declared"),
                 port.ratingText)
            hint(port.advice(host: technology))
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(title).foregroundStyle(.secondary).layoutPriority(1)
            Spacer(minLength: 2)
            Text(value).monospacedDigit().multilineTextAlignment(.trailing)
        }.font(.callout).accessibilityElement(children: .combine)
    }
}

extension CablePort {
    var linkDescription: String {
        if !detected { return L10n.text("Cable.idle") }
        if awaitingPeer { return L10n.text("Cable.waiting") }
        if fabric { return L10n.text("Cable.fabricUnknown") }
        if usb3 || usb2 {
            let name = usb3 ? "USB 3" : "USB 2"
            if let usbMbps { return name + " · " + cableRate(usbMbps) }
            return L10n.text(usb3 ? "Cable.usb3Unknown" : "Cable.usb2Limit")
        }
        if display { return "DisplayPort" }
        return L10n.text("Cable.noDataLink")
    }

    func advice(host: MacPortSpecification.Technology?) -> String {
        switch diagnoseUSBConnection(detected: detected, awaitingPeer: awaitingPeer,
                                      fabric: fabric, usb3: usb3, usb2: usb2, usbMbps: usbMbps,
                                      display: display, lanes: lanes,
                                      megabitsPerSecond: identity?.megabitsPerSecond, host: host) {
        case .notDetected: return L10n.text("Cable.idle")
        case .awaitingPeer: return L10n.text(identity == nil ? "Cable.contactHint" : "Cable.identifiedHint")
        case .fabricRateUnknown: return L10n.text("Cable.fabricHelp")
        case .fourLaneDPWithUSB2: return L10n.text("Cable.lanes")
        case .unknownLink: return L10n.text("Cable.noRateHelp")
        case .hostConflict: return L10n.text("Cable.hostConflict")
        case .usb10Limit: return L10n.text("Cable.atUSB10")
        case .portLimited: return L10n.text("Cable.tryPort")
        case .unknownCableRating: return L10n.text("Cable.unknownRatingHelp")
        case .linkAboveRating: return L10n.text("Cable.conflictHelp")
        case .compareCable: return L10n.text("Cable.compareCable")
        case .linkBelowRating: return L10n.text("Cable.compareDevice")
        case .matchesRating: return L10n.text("Cable.matches")
        }
    }
}
