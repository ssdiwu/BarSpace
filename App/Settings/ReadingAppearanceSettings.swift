import SwiftUI
import BarSpaceCore

/// Both compact surfaces use the same controls, with separate preference bindings.
struct ReadingAppearanceSettings: View {
    let model: AppModel
    let island: Bool

    private var key: WritableKeyPath<Preferences, ReadingAppearance> {
        island ? \.islandAppearance : \.menuAppearance
    }

    private var defaults: ReadingAppearance { island ? .island : .menu }

    var body: some View {
        let appearance = model.prefs[keyPath: key]
        let style = model.binding(key)
        return SettingSection(L10n.text("Settings.reading.title"), note: L10n.text("Settings.reading.note")) {
            ReadingSegments(title: L10n.text("Settings.reading.face"), selection: style.face, items: [
                (.system, L10n.text("Settings.reading.system")),
                (.rounded, L10n.text("Settings.reading.rounded")),
                (.monospaced, L10n.text("Settings.reading.mono"))
            ])
            Divider()
            ReadingSegments(title: L10n.text("Settings.reading.weight"), selection: style.weight, items: [
                (.regular, L10n.text("Settings.reading.regular")), (.medium, L10n.text("Settings.reading.medium")),
                (.semibold, L10n.text("Settings.reading.semibold")), (.bold, L10n.text("Settings.reading.bold"))
            ])
            Divider()
            ReadingScale(title: L10n.text("Settings.reading.size"), value: style.pointSize,
                         automatic: 10, range: 8...12, step: 0.5)
            Divider()
            SwitchLine(L10n.text("Settings.reading.sameWidth"),
                       value: appearance.face == .monospaced ? .constant(true) : style.monospacedDigits)
                .disabled(appearance.face == .monospaced)
            Divider()
            ReadingScale(title: L10n.text("Settings.reading.icon"), value: style.iconSize.asPoints,
                         automatic: island ? 12 : 16, range: 8...20)
            Divider()
            ReadingStep(title: L10n.text("Settings.reading.line"), value: style.lineGap, range: 0...4, initial: defaults.lineGap)
            Divider()
            ReadingSegments(title: L10n.text("Settings.reading.alignment"), selection: style.alignment, items: [
                (.leading, L10n.text("Settings.reading.leading")), (.center, L10n.text("Settings.reading.center")),
                (.trailing, L10n.text("Settings.reading.trailing"))
            ])
            Divider()
            HStack {
                Text("Aa  0123456789").font(Font(appearance.readingFont(12)))
                    .foregroundStyle(.secondary).accessibilityHidden(true)
                Spacer()
                Button(L10n.text("Settings.reading.restore")) { style.wrappedValue = defaults }
                    .accessibilityLabel(L10n.text("Settings.reading.original"))
                    .disabled(appearance == defaults)
            }.controlSize(.small).frame(minHeight: 33)
        }
    }
}

struct IslandWidthSettings: View {
    let model: AppModel

    private func width(for side: IslandSide, linked: Bool) -> Binding<Double?> {
        Binding(get: {
            let sizing = model.prefs.islandSizing
            if linked {
                let left = model.prefs.islandReadings(\.leftReadings).isEmpty ? nil : sizing.leftWidth
                let right = model.prefs.islandReadings(\.rightReadings).isEmpty ? nil : sizing.rightWidth
                return [left, right].compactMap { $0 }.max().map(Double.init)
            }
            return (side == .left ? sizing.leftWidth : sizing.rightWidth).map(Double.init)
        }, set: { new in
            let points = new.map { Int($0.rounded()) }
            model.change {
                if linked || side == .left { $0.islandSizing.leftWidth = points }
                if linked || side == .right { $0.islandSizing.rightWidth = points }
            }
        })
    }

    var body: some View {
        let prefs = model.prefs
        let sizing = model.binding(\.islandSizing)
        let plan = IslandPreview.geometry(for: model)
        let left = !prefs.islandReadings(\.leftReadings).isEmpty
        let right = !prefs.islandReadings(\.rightReadings).isEmpty
        let empty = !left && !right
        let linked = prefs.islandSizing.equalWidth
        let total = empty && plan.notched ? plan.trigger.width : plan.compact.width
        return SettingSection(L10n.text("Settings.reading.islandWidth"), note: L10n.text("Settings.reading.widthNote")) {
            ReadingSegments(title: L10n.text("Settings.menu.networkWidth"), selection: sizing.networkWidth,
                            items: NetworkWidth.allCases.map { ($0, $0.title) })
            Divider()
            SwitchLine(L10n.text("Settings.reading.equal"), value: sizing.equalWidth)
            Divider()
            if linked {
                ReadingScale(title: L10n.text("Settings.reading.each"), value: width(for: .left, linked: true),
                             automatic: max(plan.left, plan.right), range: 24...128).disabled(empty)
            } else {
                ReadingScale(title: L10n.text("Settings.reading.left"), value: width(for: .left, linked: false),
                             automatic: plan.left, range: 24...128).disabled(!left)
                Divider()
                ReadingScale(title: L10n.text("Settings.reading.right"), value: width(for: .right, linked: false),
                             automatic: plan.right, range: 24...128).disabled(!right)
            }
            Divider()
            ReadingStep(title: L10n.text("Settings.menu.markGap"), value: sizing.markGap, range: 0...8, initial: IslandSizing().markGap)
            Divider()
            ReadingStep(title: L10n.text("Settings.reading.padding"), value: sizing.padding, range: 0...12, initial: IslandSizing().padding)
            Divider()
            SettingLine(L10n.text("Settings.reading.preview")) {
                Text(L10n.format("Settings.points", Int(total))).monospacedDigit()
                Button(L10n.text("Settings.menu.minimum")) {
                    model.change {
                        $0.islandSizing.leftWidth = 24
                        $0.islandSizing.rightWidth = 24
                    }
                }
                .accessibilityLabel(L10n.text("Settings.reading.widthCompact"))
                .disabled(empty || (prefs.islandSizing.leftWidth == 24 && prefs.islandSizing.rightWidth == 24))
                Button(L10n.text("Settings.reading.restore")) { sizing.wrappedValue = IslandSizing() }
                    .accessibilityLabel(L10n.text("Settings.reading.widthReset"))
                    .disabled(prefs.islandSizing == IslandSizing())
            }.controlSize(.small)
        }
    }
}

enum ReadingControls {
    static let width: CGFloat = 306
    static let single: CGFloat = 184
}

struct ReadingSegments<Value: Equatable>: View {
    let title: String
    var note: String? = nil
    @Binding var selection: Value
    let items: [(Value, String)]
    var width = ReadingControls.width

    var body: some View {
        SettingLine(title, note: note) {
            EqualSegments(title: title, selection: $selection, items: items)
                .frame(width: width)
        }
    }
}

/// SwiftUI's segmented picker can hug its labels inside a wider frame.
/// Size the native control itself and divide its entire width equally.
private struct EqualSegments<Value: Equatable>: NSViewRepresentable {
    let title: String
    @Binding var selection: Value
    let items: [(Value, String)]
    @Environment(\.isEnabled) private var enabled

    @MainActor final class Coordinator: NSObject {
        var field: EqualSegments
        init(_ field: EqualSegments) { self.field = field }

        @objc func selectItem(_ sender: NSSegmentedControl) {
            let index = sender.selectedSegment
            guard sender.isEnabled, field.items.indices.contains(index) else { return }
            let next = field.items[index].0
            if next != field.selection { field.selection = next }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: items.map(\.1), trackingMode: .selectOne,
                                         target: context.coordinator, action: #selector(Coordinator.selectItem(_:)))
        control.segmentDistribution = .fillEqually
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.field = self
        control.setAccessibilityLabel(title)
        control.isEnabled = enabled
        if control.segmentCount != items.count { control.segmentCount = items.count }
        for (i, item) in items.enumerated() where control.label(forSegment: i) != item.1 {
            control.setLabel(item.1, forSegment: i)
        }
        control.selectedSegment = items.firstIndex { $0.0 == selection } ?? -1
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: nsView.intrinsicContentSize.height)
    }
}

private extension Binding where Value == Int? {
    var asPoints: Binding<Double?> {
        Binding<Double?>(get: { wrappedValue.map(Double.init) },
                         set: { wrappedValue = $0.map { Int($0.rounded()) } })
    }
}

struct ReadingStep: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Double>
    let initial: Int

    var body: some View {
        ReadingSlider(title: title, value: $value.asDouble, range: range,
                      display: L10n.format("Settings.points", value),
                      resetTitle: L10n.text("Settings.reading.restore") + " · " + title,
                      canReset: value != initial) { value = initial }
    }
}

extension Binding where Value == Int {
    var asDouble: Binding<Double> {
        Binding<Double>(get: { Double(wrappedValue) }, set: { wrappedValue = Int($0.rounded()) })
    }
}

private struct ReadingScale: View {
    let title: String
    @Binding var value: Double?
    let automatic: Double
    let range: ClosedRange<Double>
    var step: Double = 1

    var body: some View {
        let display = value.map { L10n.format("Settings.reading.points", $0) } ?? L10n.text("Settings.reading.auto")
        let position = min(range.upperBound, max(range.lowerBound, value ?? automatic))
        return ReadingSlider(title: title, value: Binding(get: { position }, set: { value = $0 }),
                             range: range, step: step, display: display,
                             resetTitle: L10n.format("Settings.reading.automaticValue", title),
                             canReset: value != nil) { value = nil }
    }
}

struct ReadingSlider: View {
    let title: String
    var note: String? = nil
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let display: String
    var spokenTitle: String? = nil
    var spokenValue: String? = nil
    let resetTitle: String
    let canReset: Bool
    let reset: () -> Void

    var body: some View {
        SettingLine(title, note: note) {
            HStack(spacing: 10) {
                Slider(value: $value, in: range, step: step)
                    .accessibilityLabel(spokenTitle ?? title)
                    .accessibilityValue(spokenValue ?? display)
                Text(display).monospacedDigit().frame(width: 57, alignment: .trailing)
                SmallIcon(resetTitle, "arrow.counterclockwise", size: 12, disabled: !canReset, action: reset)
            }.frame(width: ReadingControls.width)
        }
    }
}
