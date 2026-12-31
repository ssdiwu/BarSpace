import SwiftUI
import BarSpaceCore

/// Give every selector the same share. Only long localized titles need a
/// larger minimum. Header, draft and populated rows all use these minima.
@MainActor struct PairColumns {
    static let gap: CGFloat = 4
    static let position: CGFloat = 36
    static let item = minimum(PluginID.metrics.map(\.title) + [L10n.text("Settings.pair.choose")])
    static let unit = minimum([L10n.text("Settings.pair.compact"), L10n.text("Settings.pair.full")])
    static let preview: CGFloat = 60
    let mark: CGFloat
    let reading: CGFloat
    let units: Bool

    init(fields: [Field], marks: [Mark?]) {
        mark = Self.minimum(marks.map { $0?.title ?? L10n.text("Settings.island.followMenu") })
        units = fields.contains(where: \.usesByteUnits)
        reading = Self.minimum(fields.map(\.title) + [L10n.text("Settings.island.iconOnly")])
    }

    private static func minimum(_ choices: [String]) -> CGFloat {
        let font = NSFont.systemFont(ofSize: CenteredPickerCell.smallestFont)
        let widest = choices.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return ceil(widest) + CenteredPickerCell.smallInsets
    }

    func header(island: Bool) -> some View {
        HStack(spacing: Self.gap) {
            Text(L10n.text("Settings.pair.position")).frame(width: Self.position)
            Text(L10n.text("Settings.pair.item")).accessibilityIdentifier("Header.pair.item").frame(minWidth: Self.item, maxWidth: .infinity)
            Text(L10n.text("Settings.mark")).accessibilityIdentifier("Header.mark").frame(minWidth: mark, maxWidth: .infinity)
            Text(L10n.text("Settings.pair.reading")).accessibilityIdentifier("Header.pair.reading").frame(minWidth: reading, maxWidth: .infinity)
            if units { Text(L10n.text("Settings.pair.unit")).accessibilityIdentifier("Header.pair.unit").frame(minWidth: Self.unit, maxWidth: .infinity) }
            if island { Color.clear.frame(width: 25, height: 1) }
            else { Text(L10n.text("Settings.pair.preview")).frame(width: Self.preview) }
        }.font(.system(size: 11)).foregroundStyle(.secondary)
    }
}

/// Both surfaces share the same localized selectors and metric catalog.
/// Nil means following the menu mark or showing just that mark on the island.
@MainActor struct MetricPickers {
    let id: PluginID
    let caption: String
    @Binding var mark: Mark?
    @Binding var field: Field?
    let island: Bool
    let canHideField: Bool

    init(id: PluginID, caption: String, style: Binding<LineStyle>) {
        self.id = id
        self.caption = caption
        _mark = Binding(get: { style.wrappedValue.mark }, set: { if let next = $0 { style.wrappedValue.mark = next } })
        _field = Binding(get: { style.wrappedValue.field }, set: { if let next = $0 { style.wrappedValue.field = next } })
        island = false
        canHideField = false
    }

    init(caption: String, item: Binding<IslandContent>, prefs: Preferences) {
        self.id = item.wrappedValue.plugin
        self.caption = caption
        _mark = Binding(get: { item.wrappedValue.mark }, set: { next in
            var value = item.wrappedValue
            value.mark = next
            if next == .hidden { value.iconOnly = false }
            item.wrappedValue = value
        })
        _field = Binding(get: { item.wrappedValue.iconOnly ? nil : item.wrappedValue.field }, set: { next in
            var value = item.wrappedValue
            value.iconOnly = next == nil
            if let next { value.field = next }
            item.wrappedValue = value
        })
        island = true
        canHideField = item.wrappedValue.resolvedMark(in: prefs) != .hidden
    }

    @ViewBuilder func pair(_ columns: PairColumns) -> some View {
        markPicker.frame(minWidth: columns.mark, maxWidth: .infinity)
        readingPicker.frame(minWidth: columns.reading, maxWidth: .infinity)
    }

    var markPicker: some View {
        let marks = island ? IslandContent.marks(id) : LineStyle.marks(id)
        return CenteredPicker(L10n.format("Settings.markAt", caption), selection: $mark,
                              options: (island ? [nil] : []) + marks.map(Optional.some),
                              dividerBefore: island ? 1 : nil) {
            $0?.title ?? L10n.text("Settings.island.followMenu")
        }
    }

    var readingPicker: some View {
        CenteredPicker(L10n.format("Settings.readingAt", caption), selection: $field,
                       options: (island ? [nil] : []) + id.manifest.fields.map(Optional.some),
                       dividerBefore: island ? 1 : nil, disabled: { $0 == nil && !canHideField }) {
            $0?.title ?? L10n.text("Settings.island.iconOnly")
        }
    }
}

struct MetricUnitPicker: View {
    let caption: String
    @Binding var unit: UnitStyle
    var body: some View {
        let label = L10n.format("Settings.unitAt", caption)
        CenteredPicker(label, selection: $unit, options: UnitStyle.allCases) {
            $0 == .compact ? L10n.text("Settings.pair.compact") : L10n.text("Settings.pair.full")
        }
    }
}

struct PairDraft {
    var top: PluginID?
    var bottom: PluginID?
    var lines: [PluginID: LineStyle] = [:]
    init(first: PluginID? = nil) { top = first }
}

struct PairEditor: View {
    @Bindable var model: AppModel
    @Binding var draft: PairDraft?

    var body: some View {
        let prefs = model.prefs
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(L10n.text("Settings.pair.click")).font(.system(size: 13, weight: .semibold))
                Spacer()
                if draft == nil && prefs.pairs.count < 2 {
                    Button { draft = PairDraft() } label: {
                        Label(L10n.text("Settings.pair.create"), systemImage: "plus")
                    }
                    .disabled(remaining.count < 2)
                }
            }
            if draft != nil {
                group(nil, index: prefs.pairs.count + 1)
            }
            if prefs.pairs.isEmpty && draft == nil {
                ContentUnavailableView(L10n.text("Settings.pair.empty"), systemImage: "rectangle.split.1x2",
                                       description: Text(L10n.text("Settings.pair.emptyNote")))
                    .frame(minHeight: 145)
            }
            ForEach(Array(prefs.pairs.enumerated()), id: \.element.id) { index, pair in
                group(pair, index: index + 1)
            }
            Hint(draft != nil ? L10n.text("Settings.pair.draft") :
                    remaining.count < 2 && prefs.pairs.count < 2 ? L10n.text("Settings.pair.requiresTwo") :
                    L10n.text("Settings.pair.swapNote"),
                 icon: "info.circle")
        }
    }
    private var remaining: [PluginID] {
        model.prefs.order.filter { model.prefs.isEnabled($0) && model.prefs.pair(for: $0) == nil }
    }

    private var columns: PairColumns {
        var lines = model.prefs.pairs.flatMap(\.members).map { model.prefs.line($0) }
        if let draft {
            lines += [draft.top, draft.bottom].compactMap { $0 }.map {
                draft.lines[$0] ?? model.prefs.line($0)
            }
        }
        return PairColumns(fields: lines.map(\.field), marks: lines.map { $0.mark })
    }

    private func group(_ pair: Pair?, index: Int) -> some View {
        let a = pair?.top ?? draft?.top
        let b = pair?.bottom ?? draft?.bottom
        let columns = self.columns
        let hidden = pair?.members.filter { !model.prefs.isShown($0, at: .menu) } ?? []
        let label = L10n.format("Settings.pair.number", index)
        return SettingSection {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.split.1x2").foregroundStyle(Color.accentColor)
                Text(pair == nil ? L10n.text("Settings.pair.new") : label).font(.system(size: 13, weight: .semibold))
                if let pair, hidden.isEmpty {
                    let geometry = BarDrawing(model.prefs, model.readings, model.history, community: model.community.menu).geometry
                    if let width = geometry.cell(for: pair.top)?.frame.width {
                        Text(L10n.format("Settings.points", Int(width))).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if let pair {
                    Button {
                        model.change { $0.flip(pair) }
                    } label: { Label(L10n.text("Settings.pair.swap"), systemImage: "arrow.up.arrow.down") }
                        .accessibilityLabel(L10n.format("Settings.pair.swapNamed", label))
                    Button(L10n.text("Settings.pair.unpair")) { model.change { $0.unpair(pair) } }
                        .accessibilityLabel(L10n.format("Settings.pair.unpairNamed", label))
                } else { Button(L10n.text("Settings.cancel")) { draft = nil } }
            }.controlSize(.small).padding(.vertical, 8)
            Divider()
            VStack(spacing: 8) {
                columns.header(island: false)
                row(id: a, other: b, top: true, pair: pair, title: label, columns: columns)
                row(id: b, other: a, top: false, pair: pair, title: label, columns: columns)
            }.padding(.vertical, 9)
            if !hidden.isEmpty {
                HStack {
                    let names = hidden.map(\.title).joined(separator: L10n.text("Settings.pair.separator"))
                    Hint(L10n.format("Settings.pair.hidden", names))
                    if hidden.allSatisfy(model.prefs.isEnabled) {
                        Button(L10n.text("Settings.pair.restore")) {
                            model.change { preferences in
                                for id in hidden { preferences.show(id, at: .menu, true) }
                            }
                        }.controlSize(.small)
                    }
                }.padding(.bottom, 7)
            }
        }
    }

    private func row(id: PluginID?, other: PluginID?, top: Bool, pair: Pair?, title: String,
                     columns: PairColumns) -> some View {
        let position = top ? L10n.text("Settings.top") : L10n.text("Settings.bottom")
        let caption = L10n.format("Settings.pair.caption", title, position)
        return HStack(spacing: PairColumns.gap) {
            Text(position).font(.system(size: 11, weight: .medium)).frame(width: PairColumns.position)
            CenteredPicker(L10n.format("Settings.itemAt", caption), selection: Binding<PluginID?>(get: { id }, set: { next in
                guard let next else { return }
                if let id, pair != nil {
                    model.change { $0.replace(id, with: next) }
                } else {
                    choose(next, top: top)
                }
            }), options: (id == nil ? [nil] : []) + PluginID.metrics.map(Optional.some), disabled: { value in
                guard let value else { return false }
                return !model.prefs.isEnabled(value) ||
                    (pair == nil && (value == other || model.prefs.pair(for: value) != nil))
            }) { value in
                value.map { option($0, current: id, other: other, draft: pair == nil) } ?? L10n.text("Settings.pair.choose")
            }.frame(minWidth: PairColumns.item, maxWidth: .infinity)
            if let id {
                let style = line(id, writingDraft: pair == nil)
                MetricPickers(id: id, caption: caption, style: style).pair(columns)
                if columns.units {
                    if style.wrappedValue.field.usesByteUnits {
                        MetricUnitPicker(caption: caption, unit: style.unit)
                            .frame(minWidth: PairColumns.unit, maxWidth: .infinity)
                    } else {
                        Text(fixedUnit(style.wrappedValue.field)).frame(minWidth: PairColumns.unit, maxWidth: .infinity)
                            .font(.system(size: 11.5)).foregroundStyle(.secondary)
                    }
                }
                Button { model.reveal(.detail(id)) } label: {
                    let mode: ValueFormat = style.wrappedValue.unit == .compact ? .compact : .full
                    let value = model.readings.string(style.wrappedValue.field, mode: mode)
                    Text(value).monospacedDigit().font(.system(size: 12, weight: .medium, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.67).frame(width: PairColumns.preview, height: 23)
                        .foregroundStyle(Color.accentColor)
                }.buttonStyle(QuietPress()).accessibilityLabel(L10n.format("Settings.pair.namedDetails", caption, id.title))
                    .disabled(!model.prefs.isEnabled(id))
            } else {
                Text("—").frame(minWidth: columns.mark, maxWidth: .infinity).foregroundStyle(.secondary)
                Text("—").frame(minWidth: columns.reading, maxWidth: .infinity).foregroundStyle(.secondary)
                if columns.units { Text("—").frame(minWidth: PairColumns.unit, maxWidth: .infinity).foregroundStyle(.tertiary) }
                Text("—").frame(width: PairColumns.preview).foregroundStyle(.tertiary)
            }
        }.controlSize(.small)
    }

    private func fixedUnit(_ key: Field) -> String {
        if key.isPercentage { return "%" }
        switch key {
        case .cpuTemperature, .batteryTemperature: return "°C"
        case .watts: return "W"
        case .hours: return L10n.text("Settings.pair.hours")
        case .duration, .minutes: return L10n.text("Settings.pair.minutes")
        case .runtime: return L10n.text("Settings.pair.hoursMinutes")
        case .cycles: return L10n.text("Settings.pair.cycles")
        default: return "—"
        }
    }

    private func option(_ id: PluginID, current: PluginID?, other: PluginID?, draft: Bool) -> String {
        if current == id { return id.title }
        if !model.prefs.isEnabled(id) { return id.title + L10n.text("Settings.pair.off") }
        var suffix = ""
        if other == id { suffix = draft ? L10n.text("Settings.pair.selected") : L10n.text("Settings.swapRowsSuffix") }
        else if let index = model.prefs.pairs.firstIndex(where: { $0.contains(id) }) {
            suffix = draft ? L10n.text("Settings.pair.paired") : L10n.format("Settings.pair.swapWith", index + 1)
        }
        if !model.prefs.isShown(id, at: .menu) && (!draft || suffix.isEmpty) { suffix += L10n.text("Settings.pair.showTogether") }
        return id.title + suffix
    }

    private func choose(_ id: PluginID, top: Bool) {
        guard var value = draft, remaining.contains(id), (top ? value.bottom : value.top) != id else { return }
        if top { value.top = id } else { value.bottom = id }
        if let upper = value.top, let lower = value.bottom {
            model.change { prefs in
                guard prefs.pair(upper, lower) else { return }
                for id in [upper, lower] {
                    if let line = value.lines[id] { prefs.lines[id] = line }
                }
            }
            draft = nil
        } else { draft = value }
    }

    private func line(_ id: PluginID, writingDraft: Bool) -> Binding<LineStyle> {
        Binding(get: {
            if writingDraft, let style = draft?.lines[id] { return style }
            return model.prefs.line(id)
        }, set: { value in
            if writingDraft { draft?.lines[id] = value }
            else { model.change { $0.lines[id] = value } }
        })
    }
}
