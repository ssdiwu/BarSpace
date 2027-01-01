import SwiftUI
import BarSpaceCore

// Accessory mode does not need to decode the full ICNS at launch. Keep the
// original multi-resolution artwork for the Dock and in-app icon consumers.
@MainActor extension NSImage {
    static let barSpaceIcon: NSImage = {
        guard let url = Bundle.main.url(forResource: "BarSpace", withExtension: "icns"),
              let icon = NSImage(contentsOf: url) else { return NSApp.applicationIconImage }
        return icon
    }()
}

extension PluginID {
    var shortcutTitle: String {
        switch self {
        case .awake: L10n.text("Awake.short")
        case .shelf: L10n.text("Shelf.short")
        case .cables: L10n.text("Cable.short")
        default: title
        }
    }
    var tint: Color {
        switch self {
        case .cpu: Color(nsColor: .systemBlue)
        case .memory: Color(nsColor: .systemPurple)
        case .disk: Color(nsColor: .systemOrange)
        case .network: Color(nsColor: .systemTeal)
        case .battery: Color(nsColor: .systemGreen)
        case .wechat: Color(nsColor: .systemGreen)
        case .wipe: Color(nsColor: .systemIndigo)
        case .shelf: Color(nsColor: .systemTeal)
        case .screenshot: Color(nsColor: .systemBlue)
        case .cables: Color(nsColor: .systemTeal)
        case .awake: Color(nsColor: .systemOrange)
        }
    }
    var primary: Field {
        switch self {
        case .cpu: .cpuLoad
        case .memory: .memoryLoad
        case .disk: .diskLoad
        case .network: .download
        case .battery: .level
        default: .level
        }
    }
    var trend: Field {
        switch self {
        case .disk: .diskRead
        case .battery: .watts
        default: primary
        }
    }
}

extension Color {
    static var separator: Self { Color(nsColor: .separatorColor) }
    static var subtle: Self { Color.primary.opacity(0.045) }
    static var caption: Self { Color(nsColor: .secondaryLabelColor) }
    static var upload: Self { Color(nsColor: .systemBlue) }
    static var download: Self { Color(nsColor: .systemTeal) }
}

struct PluginGlyph: View {
    let id: PluginID
    var side: CGFloat = 32
    var body: some View {
        Image(systemName: id.symbol)
            .font(.system(size: side * 0.50, weight: .medium))
            .foregroundStyle(id.tint)
            .frame(width: side, height: side)
            .background(id.tint.opacity(0.115), in: RoundedRectangle(cornerRadius: side * 0.25))
            .accessibilityHidden(true)
    }
}

struct SmallIcon: View {
    let label: String
    let symbol: String
    var size: CGFloat = 13
    var disabled = false
    let action: () -> Void

    init(_ label: String, _ symbol: String, size: CGFloat = 13, disabled: Bool = false,
         action: @escaping () -> Void) {
        self.label = label
        self.symbol = symbol
        self.size = size
        self.disabled = disabled
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .medium))
                .frame(width: 25, height: 25).contentShape(Rectangle())
        }.buttonStyle(QuietPress()).help(label).accessibilityLabel(label).disabled(disabled)
    }
}

struct QuietPress: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        EventButton(configuration: configuration).opacity(enabled ? 1 : 0.32)
    }
    private struct EventButton: View {
        let configuration: ButtonStyleConfiguration
        @State private var hover = false
        var body: some View {
            configuration.label
                .background(Color.primary.opacity(configuration.isPressed ? 0.14 : hover ? 0.075 : 0),
                            in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle()).onHover { hover = $0 }
        }
    }
}

struct MetricBlock: View {
    let label: String
    let value: String
    var size: CGFloat = 17
    var color: Color = .primary
    var alignment = HorizontalAlignment.center
    var body: some View {
        VStack(alignment: alignment, spacing: 4) {
            Text(value).font(.system(size: size, weight: .semibold, design: .rounded))
                .foregroundStyle(color).monospacedDigit().lineLimit(1).minimumScaleFactor(0.62)
                .allowsTightening(true)
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label).accessibilityValue(value)
    }
}

struct Hint: View {
    let text: String
    var icon: String?
    var warning: Bool
    init(_ text: String, icon: String? = nil, warning: Bool = false) {
        self.text = text
        self.icon = icon
        self.warning = warning
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if let icon { Image(systemName: icon).accessibilityHidden(true) }
            Text(text).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
        }
        .font(.system(size: 11.5)).foregroundStyle(warning ? Color(nsColor: .systemOrange) : .caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct FillMeter: View {
    let fraction: Double?
    var tint: Color = .accentColor
    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(Color.primary.opacity(0.08))
                .overlay(alignment: .leading) {
                    if let fraction {
                        Capsule().fill(tint).frame(width: max(0, proxy.size.width * min(1, max(0, fraction))))
                    }
                }
        }.frame(height: 5).accessibilityHidden(true)
    }
}

struct JumpRow: View {
    let text: String
    let symbol: String
    var detail: String?
    var color: Color = .primary
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).foregroundStyle(color).frame(width: 17)
                Text(text)
                Spacer(minLength: 8)
                if let detail { Text(detail).foregroundStyle(.secondary).lineLimit(1) }
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 6).frame(minHeight: 28)
        }.buttonStyle(QuietPress())
    }
}
