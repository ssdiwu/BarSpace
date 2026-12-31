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
            ReadingStep(title: L10n.text("Settings.reading.line"), value: style.lineGap, range: 0...4)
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
            ReadingStep(title: L10n.text("Settings.menu.markGap"), value: sizing.markGap, range: 0...8)
            Divider()
            ReadingStep(title: L10n.text("Settings.reading.padding"), value: sizing.padding, range: 0...12)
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

private struct ReadingSegments<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let items: [(Value, String)]

    var body: some View {
        SettingLine(title) {
            Picker(title, selection: $selection) {
                ForEach(items, id: \.0) { item in Text(item.1).tag(item.0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            .frame(width: 306)
        }
    }
}

private extension Binding where Value == Int? {
    var asPoints: Binding<Double?> {
        Binding<Double?>(get: { wrappedValue.map(Double.init) },
                         set: { wrappedValue = $0.map { Int($0.rounded()) } })
    }
}

private struct ReadingStep: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Double>

    var body: some View {
        SettingLine(title) {
            Slider(value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }),
                   in: range, step: 1)
                .accessibilityLabel(title).frame(maxWidth: 237)
            Text(L10n.format("Settings.points", value)).monospacedDigit()
                .frame(width: 57, alignment: .trailing)
        }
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
        return SettingLine(title) {
            Slider(value: Binding(get: { position }, set: { value = $0 }), in: range, step: step)
                .accessibilityLabel(title).accessibilityValue(display).frame(maxWidth: 200)
            Text(display).monospacedDigit().frame(width: 57, alignment: .trailing)
            SmallIcon(L10n.format("Settings.reading.automaticValue", title), "arrow.counterclockwise",
                      size: 12, disabled: value == nil) { value = nil }
        }
    }
}
