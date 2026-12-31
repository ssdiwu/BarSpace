import SwiftUI
import BarSpaceCore

/// One geometry for the header, draft and populated rows. Only the reading
/// column stretches, so the selected strings never decide a column's center.
enum PairColumns {
    static let gap: CGFloat = 4
    static let position: CGFloat = 36
    static let item: CGFloat = 80
    static let mark: CGFloat = 114
    static let unit: CGFloat = 64
    static let preview: CGFloat = 60

    static func header(units: Bool, island: Bool) -> some View {
        HStack(spacing: gap) {
            Text(L10n.text("Settings.pair.position")).frame(width: position)
            Text(L10n.text("Settings.pair.item")).accessibilityIdentifier("Header.pair.item").frame(width: item)
            Text(L10n.text("Settings.mark")).accessibilityIdentifier("Header.mark").frame(width: mark)
            Text(L10n.text("Settings.pair.reading")).accessibilityIdentifier("Header.pair.reading").frame(maxWidth: .infinity)
            if units { Text(L10n.text("Settings.pair.unit")).accessibilityIdentifier("Header.pair.unit").frame(width: unit) }
            if island { Color.clear.frame(width: 25, height: 1) }
            else { Text(L10n.text("Settings.pair.preview")).frame(width: preview) }
        }.font(.system(size: 11)).foregroundStyle(.secondary)
    }
}

/// Both surfaces share the same localized selectors and metric catalog.
/// Nil means following the menu mark or showing just that mark on the island.
struct MetricPickers: View {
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

    var body: some View {
        markPicker.frame(width: PairColumns.mark)
        readingPicker.frame(maxWidth: .infinity)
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
        }.controlSize(.small).frame(width: PairColumns.unit)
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

    // Use one column arrangement across both groups. A row with an implicit
    // unit does not need an interactive unit picker.
    private var showUnits: Bool {
        let active = model.prefs.pairs.flatMap(\.members)
        if active.contains(where: { model.prefs.line($0).field.usesByteUnits }) { return true }
        guard let draft else { return false }
        return [draft.top, draft.bottom].compactMap { $0 }.contains { id in
            (draft.lines[id] ?? model.prefs.line(id)).field.usesByteUnits
        }
    }

    private func group(_ pair: Pair?, index: Int) -> some View {
        let a = pair?.top ?? draft?.top
        let b = pair?.bottom ?? draft?.bottom
        let showUnits = self.showUnits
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
                PairColumns.header(units: showUnits, island: false)
                row(id: a, other: b, top: true, pair: pair, title: label, showUnits: showUnits)
                row(id: b, other: a, top: false, pair: pair, title: label, showUnits: showUnits)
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
                     showUnits: Bool) -> some View {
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
            }.frame(width: PairColumns.item)
            if let id {
                let style = line(id, writingDraft: pair == nil)
                MetricPickers(id: id, caption: caption, style: style)
                if showUnits {
                    if style.wrappedValue.field.usesByteUnits {
                        MetricUnitPicker(caption: caption, unit: style.unit)
                    } else {
                        Text(fixedUnit(style.wrappedValue.field)).frame(width: PairColumns.unit)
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
                Text("—").frame(width: PairColumns.mark).foregroundStyle(.secondary)
                Text("—").frame(maxWidth: .infinity).foregroundStyle(.secondary)
                if showUnits { Text("—").frame(width: PairColumns.unit).foregroundStyle(.tertiary) }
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
