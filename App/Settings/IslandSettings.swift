import SwiftUI
import BarSpaceCore

extension IslandSide {
    var title: String {
        self == .left ? L10n.text("Settings.island.left") : L10n.text("Settings.island.right")
    }
    var key: WritableKeyPath<Preferences, [IslandContent]> {
        self == .left ? \.leftReadings : \.rightReadings
    }
    func caption(index: Int, count: Int) -> String {
        count > 1 ? "\(title) \(index + 1)" : title
    }
}

struct IslandPage: View {
    let model: AppModel
    @Bindable var navigation: SettingsNavigation

    var body: some View {
        VStack(spacing: 11) {
            IslandPreview(model: model, zoom: $navigation.islandZoom)
                .padding(.horizontal, 25)
            ReadingEditorPicker(title: L10n.text("Settings.island.edit"), selection: $navigation.islandEditor)
            SettingsScroll {
                IslandSettings(model: model, navigation: navigation)
            }.id(navigation.islandEditor)
        }
    }
}

struct IslandSettings: View {
    let model: AppModel
    @Bindable var navigation: SettingsNavigation = SettingsNavigation()
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Group {
            switch navigation.islandEditor {
            case .order:
                order
                IslandWidthSettings(model: model)
                ReadingAppearanceSettings(model: model, island: true)
                options
            case .pairs:
                pairs
            case .individual:
                individual
            }
        }.disabled(!model.prefs.island.enabled)
    }

    private var order: some View {
        let plan = IslandPreview.geometry(for: model)
        return SettingSection(L10n.text("Settings.island.collapsed"), note: L10n.text("Settings.island.orderNote")) {
            ForEach(IslandSide.allCases, id: \.self) { side in
                if side == .right { Divider() }
                let items = model.prefs[keyPath: side.key]
                let width = model.prefs.islandReadings(side.key).isEmpty ? nil : (side == .left ? plan.left : plan.right)
                HStack(spacing: 9) {
                    Text(side.title).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        .frame(width: 38, alignment: .leading)
                    if items.isEmpty {
                        Text(L10n.text("Settings.island.blank")).foregroundStyle(.secondary)
                        Spacer()
                        choose(side)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(items.indices, id: \.self) { i in
                                row(side: side, items: items, index: i)
                            }
                        }
                        Text(width.map { L10n.format("Settings.points", Int($0)) } ?? "—")
                            .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                        if items.count == 2 {
                            Button(L10n.text("Settings.menu.editPair")) {
                                navigation.islandSlot = IslandSlot(side: side, index: 0)
                                navigation.islandEditor = .pairs
                            }
                            .accessibilityLabel(L10n.format("Settings.island.editPair", side.title))
                            .controlSize(.small)
                        } else {
                            styleButton(side, 0)
                        }
                    }
                    if items.count == 1 {
                        add(side)
                    } else {
                        Color.clear.frame(width: 25, height: 1)
                    }
                }.frame(minHeight: 44).padding(.vertical, 3)
            }
            Divider()
            HStack {
                Button {
                    model.change { $0.swapIslandSides() }
                } label: {
                    Label(L10n.text("Settings.island.swapSides"), systemImage: "arrow.left.arrow.right")
                }.disabled(model.prefs.leftReadings == model.prefs.rightReadings)
                Spacer()
            }.buttonStyle(.link).controlSize(.small).frame(height: 31)
        }
    }

    private func row(side: IslandSide, items: [IslandContent], index: Int) -> some View {
        let item = items[index]
        let label = side.caption(index: index, count: items.count)
        let title = label + " " + item.plugin.title
        let available = model.prefs.isShown(item.plugin, at: .island)
        let binding = bindingFor(side, items, index)
        return HStack(spacing: 7) {
            Toggle(L10n.format("Settings.island.show", title), isOn: Binding(
                get: { !binding.wrappedValue.isHidden }, set: { binding.wrappedValue.isHidden = !$0 }))
                .labelsHidden().toggleStyle(.checkbox).disabled(!available)
            Image(systemName: item.plugin.symbol).foregroundStyle(available ? item.plugin.tint : .secondary)
                .frame(width: 19).accessibilityHidden(true)
            Text(item.plugin.title).font(.system(size: 13, weight: .medium))
            Text(available ? (item.iconOnly ? L10n.text("Settings.island.iconOnly") : item.field.title)
                           : L10n.text("Settings.island.unavailable"))
                .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            if items.count > 1 {
                Button(L10n.text("Settings.menu.individual")) { edit(side, index) }
                    .font(.system(size: 11.5)).buttonStyle(.link)
                    .accessibilityLabel(L10n.format("Settings.menu.itemStyle", title))
                HStack(spacing: 0) {
                    SmallIcon(L10n.format("Settings.moveUp", title), "chevron.up", size: 11, disabled: index == 0) {
                        reverse(side, items)
                    }
                    SmallIcon(L10n.format("Settings.moveDown", title), "chevron.down", size: 11,
                              disabled: index == items.count - 1) { reverse(side, items) }
                }
            }
        }.frame(minHeight: items.count == 1 ? 39 : 31)
    }

    private func edit(_ side: IslandSide, _ index: Int) {
        navigation.islandSlot = IslandSlot(side: side, index: index)
        navigation.islandEditor = .individual
    }

    private func styleButton(_ side: IslandSide, _ index: Int) -> some View {
        Button(L10n.text("Settings.menu.editStyle")) { edit(side, index) }
            .accessibilityLabel(L10n.format("Settings.menu.itemStyle", side.title)).controlSize(.small)
    }

    private func reverse(_ side: IslandSide, _ items: [IslandContent]) {
        model.change { prefs in
            guard items.count == 2, prefs[keyPath: side.key] == items else { return }
            prefs[keyPath: side.key].swapAt(0, 1)
        }
    }

    private func bindingFor(_ side: IslandSide, _ items: [IslandContent], _ index: Int) -> Binding<IslandContent> {
        let fallback = items[index]
        return Binding(get: { fallback }, set: { next in
            model.change { prefs in
                guard prefs[keyPath: side.key] == items else { return }
                prefs[keyPath: side.key][index] = next
            }
        })
    }

    private func choose(_ side: IslandSide) -> some View {
        Menu {
            ForEach(model.prefs.islandItems) { id in
                Button(id.title) { model.change { prefs in
                    guard prefs[keyPath: side.key].isEmpty else { return }
                    prefs[keyPath: side.key] = [IslandContent(id)]
                } }
            }
        } label: {
            Label(L10n.text("Settings.island.choose"), systemImage: "plus")
        }.controlSize(.small).frame(width: 136)
            .accessibilityLabel(L10n.format("Settings.island.add", side.title))
            .disabled(model.prefs.islandItems.isEmpty)
    }

    private func add(_ side: IslandSide) -> some View {
        SmallIcon(L10n.format("Settings.island.add", side.title), "plus.circle",
                  disabled: model.prefs.islandItems.isEmpty) {
            model.change { prefs in
                let items = prefs[keyPath: side.key]
                guard items.count < IslandPreferences.wingLimit else { return }
                let options = prefs.islandItems.flatMap { id in id.manifest.fields.map { IslandContent(id, field: $0) } }
                if let next = options.first(where: { option in
                    !items.contains { $0.plugin == option.plugin && $0.field == option.field }
                }) {
                    prefs[keyPath: side.key].append(next)
                }
            }
        }
    }

    private var pairs: some View {
        let rows = model.prefs.leftReadings + model.prefs.rightReadings
        let columns = PairColumns(fields: rows.compactMap { $0.iconOnly ? nil : $0.field }, marks: rows.map(\.mark))
        return Group {
            Hint(L10n.text("Settings.island.pairNote"), icon: "rectangle.split.1x2")
            ForEach(IslandSide.allCases, id: \.self) { side in
                let items = model.prefs[keyPath: side.key]
                SettingSection {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.split.1x2").foregroundStyle(Color.accentColor)
                        Text(side.title).font(.system(size: 13, weight: .semibold))
                        Spacer()
                        if items.count == 2 {
                            Button(L10n.text("Settings.pair.swap")) { reverse(side, items) }
                                .accessibilityLabel(L10n.format("Settings.pair.swapNamed", side.title))
                        } else if items.isEmpty {
                            choose(side)
                        } else {
                            add(side)
                        }
                    }.frame(height: 38).controlSize(.small)
                    if !items.isEmpty {
                        Divider()
                        pairRows(side, items, columns: columns)
                    }
                }
            }
        }
    }

    private func picker(_ side: IslandSide, _ items: [IslandContent], _ index: Int) -> some View {
        let value = items[index]
        let label = side.caption(index: index, count: items.count)
        let visible = model.prefs.islandItems
        let options = visible.contains(value.plugin) ? visible : [value.plugin] + visible
        return CenteredPicker(L10n.format("Settings.itemAt", label), selection: Binding(get: { value.plugin }, set: { next in
            model.change { prefs in
                guard prefs[keyPath: side.key] == items, value.plugin != next else { return }
                var replacement = IslandContent(next)
                replacement.isHidden = value.isHidden
                prefs[keyPath: side.key][index] = replacement
            }
        }), options: options) { $0.title }
    }

    private func remove(_ side: IslandSide, _ items: [IslandContent], _ index: Int) -> some View {
        let label = side.caption(index: index, count: items.count)
        return SmallIcon(L10n.format("Settings.island.removeRow", label), "minus.circle") {
            model.change { prefs in
                guard prefs[keyPath: side.key] == items else { return }
                prefs[keyPath: side.key].remove(at: index)
            }
        }
    }

    private func pairRows(_ side: IslandSide, _ items: [IslandContent], columns: PairColumns) -> some View {
        VStack(spacing: 0) {
            columns.header(island: true).frame(height: 26)
            ForEach(items.indices, id: \.self) { index in
                let item = bindingFor(side, items, index)
                let value = items[index]
                let label = side.caption(index: index, count: items.count)
                HStack(spacing: PairColumns.gap) {
                    Text(L10n.text(index == 0 ? "Settings.top" : "Settings.bottom"))
                        .frame(width: PairColumns.position).font(.system(size: 11)).foregroundStyle(.secondary)
                    picker(side, items, index).frame(minWidth: PairColumns.item, maxWidth: .infinity)
                    MetricPickers(caption: label, item: item, prefs: model.prefs).pair(columns)
                    if columns.units {
                        if value.field.usesByteUnits && !value.iconOnly {
                            MetricUnitPicker(caption: label, unit: item.unit)
                                .frame(minWidth: PairColumns.unit, maxWidth: .infinity)
                        } else {
                            Color.clear.frame(height: 1).frame(minWidth: PairColumns.unit, maxWidth: .infinity)
                        }
                    }
                    remove(side, items, index)
                }.controlSize(.small).frame(minHeight: 35)
                if value.isHidden || !model.prefs.isShown(value.plugin, at: .island) {
                    Hint(L10n.format("Settings.island.hidden", label + " " + value.plugin.title))
                }
            }
        }
    }

    private var individual: some View {
        let slots = IslandSide.allCases.flatMap { side in
            model.prefs[keyPath: side.key].indices.map { IslandSlot(side: side, index: $0) }
        }
        return Group {
            if let selected = slots.contains(navigation.islandSlot) ? navigation.islandSlot : slots.first {
                let side = selected.side, index = selected.index
                let items = model.prefs[keyPath: side.key]
                let value = items[index]
                let label = side.caption(index: index, count: items.count)
                let item = bindingFor(side, items, index)
                let choices = MetricPickers(caption: label, item: item, prefs: model.prefs)
                Picker(L10n.text("Settings.single.edit"), selection: Binding(
                    get: { selected }, set: { navigation.islandSlot = $0 })) {
                    ForEach(slots, id: \.self) { slot in
                        let array = model.prefs[keyPath: slot.side.key]
                        Text(slot.side.caption(index: slot.index, count: array.count)).tag(slot)
                    }
                }.pickerStyle(.segmented).labelsHidden()
                SettingSection(note: L10n.text("Settings.island.collapsedNote")) {
                    SettingLine(L10n.text("Settings.pair.item")) {
                        Image(systemName: value.plugin.symbol).foregroundStyle(value.plugin.tint)
                        picker(side, items, index).frame(width: ReadingControls.single)
                    }
                    Divider()
                    SettingLine(L10n.text("Settings.mark")) { choices.markPicker.frame(width: ReadingControls.single) }
                    Divider()
                    SettingLine(L10n.text("Settings.pair.reading")) { choices.readingPicker.frame(width: ReadingControls.single) }
                    if value.field.usesByteUnits && !value.iconOnly {
                        Divider()
                        SettingLine(L10n.text("Settings.pair.unit")) { MetricUnitPicker(caption: label, unit: item.unit).frame(width: ReadingControls.single) }
                    }
                    if value.selectedMark(in: model.prefs) == .rings {
                        Divider()
                        JumpRow(text: L10n.text("Settings.island.dial"), symbol: "circle.circle") {
                            model.go(.menu, edit: value.plugin, back: .island)
                        }.padding(.vertical, 6)
                    }
                }
                HStack {
                    if value.isHidden || !model.prefs.isShown(value.plugin, at: .island) {
                        Text(L10n.format("Settings.island.hidden", label + " " + value.plugin.title))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    remove(side, items, index)
                }
            } else {
                Hint(L10n.text("Settings.island.empty"), icon: "info.circle")
                ForEach(IslandSide.allCases, id: \.self) { side in
                    SettingLine(side.title) { choose(side) }
                }
            }
        }
    }

    private var options: some View {
        Group {
            SettingSection(L10n.text("Settings.island.interaction")) {
                SwitchLine(L10n.text("Settings.island.hover"), note: L10n.text("Settings.island.hoverNote"), value: model.binding(\.island.hover))
                Divider()
                SwitchLine(L10n.text("Settings.island.avoid"), note: L10n.text("Settings.island.avoidNote"),
                           value: model.binding(\.islandAvoidsMenu))
                Divider()
                SwitchLine(L10n.text("Settings.island.haptic"), value: model.binding(\.island.feedback))
                Divider()
                SwitchLine(L10n.text("Settings.island.noNotch"), note: L10n.text("Settings.island.noNotchNote"),
                           value: model.binding(\.island.allowWithoutNotch))
            }
            SettingSection(L10n.text("Settings.island.expanded"), note: L10n.text("Settings.island.expandedNote")) {
                if #available(macOS 26.0, *), model.islandHasNotch {
                    let title = L10n.text("Settings.island.fade")
                    ReadingSegments(title: title,
                                    note: L10n.text(reduceTransparency ? "Settings.island.fadeDisabled" : "Settings.island.fadeNote"),
                                    selection: model.binding(\.islandFadeDepth),
                                    items: Preferences.islandFadeDepthRange.map { ($0, L10n.format("Settings.island.fadeValue", $0)) })
                        .disabled(reduceTransparency)
                    Divider()
                }
                ForEach(model.prefs.island.order) { id in
                    if id != model.prefs.island.order.first { Divider() }
                    HStack(spacing: 10) {
                        Image(systemName: id.symbol).foregroundStyle(id.tint).frame(width: 20)
                        Text(id.title)
                        if !model.prefs.isEnabled(id) { Text(L10n.text("Settings.disabled")).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        let i = model.prefs.island.order.firstIndex(of: id) ?? 0
                        SmallIcon(L10n.format("Settings.moveUp", id.title), "chevron.up", size: 11, disabled: i == 0) { swap(id, -1) }
                        SmallIcon(L10n.format("Settings.moveDown", id.title), "chevron.down", size: 11,
                                  disabled: i == model.prefs.island.order.count - 1) { swap(id, 1) }
                        Toggle(L10n.format("Settings.show", id.title), isOn: model.shown(id, .island))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                            .accessibilityLabel(L10n.format("Settings.island.show", id.title))
                    }.frame(height: 39).disabled(!model.prefs.isEnabled(id))
                }
                ForEach(PluginCatalog.all.filter { $0.kind == .action && $0.entry(at: .island) != nil }) { item in
                    Divider()
                    SwitchLine(L10n.format("Shelf.island", item.title), value: model.shown(item.id, .island))
                        .disabled(!model.prefs.isEnabled(item.id))
                }
            }
            SettingSection(L10n.text("Settings.island.alerts"), note: L10n.text("Settings.island.alertsNote")) {
                if model.prefs.isShown(.battery, at: .island) {
                    SwitchLine(L10n.text("Settings.island.power"), value: model.binding(\.island.onPowerChange))
                    Divider()
                    SwitchLine(L10n.text("Settings.island.limit"), value: model.binding(\.island.onChargeLimit))
                    Divider()
                }
                if model.prefs.isShown(.wechat, at: .island) {
                    SwitchLine(L10n.text("Settings.island.success"), value: model.binding(\.island.onCopySuccess))
                    Divider()
                    SwitchLine(L10n.text("Settings.island.failure"), value: model.binding(\.island.onCopyFailure))
                } else {
                    JumpRow(text: L10n.text("Settings.island.wechat"), symbol: PluginID.wechat.symbol) { model.page = .plugin(.wechat) }
                        .padding(.vertical, 6)
                }
            }
        }
    }

    private func swap(_ id: PluginID, _ change: Int) {
        model.change { prefs in
            guard let i = prefs.island.order.firstIndex(of: id),
                  prefs.island.order.indices.contains(i + change) else { return }
            prefs.island.order.swapAt(i, i + change)
        }
    }
}
