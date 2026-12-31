import SwiftUI
import BarSpaceCore

struct SingleEditor: View {
    @Bindable var model: AppModel
    let join: (PluginID) -> Void
    private var id: PluginID { model.editMetric }
    private var style: SingleStyle { model.prefs.single(id) }

    // A row can use the shared dial even if the menu bar uses another mark.
    private var fromIslandDial: Bool {
        guard model.settingsBack == .island else { return false }
        let prefs = model.prefs
        return (prefs.leftReadings + prefs.rightReadings).contains {
            $0.plugin == id && $0.selectedMark(in: prefs) == .rings
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Picker(L10n.text("Settings.single.edit"), selection: $model.editMetric) {
                ForEach(PluginID.metrics) { key in
                    Text(key.title).tag(key)
                }
            }.pickerStyle(.segmented).labelsHidden()
            HStack(spacing: 9) {
                let enabled = model.prefs.isEnabled(id)
                Toggle(L10n.format("Settings.show", id.title), isOn: model.shown(id, .menu)).disabled(!enabled)
                    .toggleStyle(.checkbox)
                if !enabled {
                    Button(L10n.text("Settings.single.enable")) { model.page = .plugin(id) }.buttonStyle(.link)
                }
                Spacer()
                if model.prefs.pair(for: id) != nil || model.prefs.pairs.count == 2 {
                    Button(L10n.text("Settings.menu.editPair")) { model.menuEditor = .pairs }
                } else if enabled {
                    Button(L10n.text("Settings.single.pair")) { join(id) }
                }
                Button(L10n.text("Settings.single.details")) { model.reveal(.detail(id)) }.disabled(!enabled)
                SmallIcon(L10n.format("Settings.single.settings", id.title), "slider.horizontal.3") { model.page = .plugin(id) }
            }.controlSize(.small)
            singlePreview
            if model.prefs.paired(id) {
                Hint(L10n.text("Settings.single.paired"), icon: "rectangle.split.1x2")
            }
            if id == .battery || fromIslandDial { dialSettings }
            if id != .battery { ordinaryStyle }
        }
    }

    private var singlePreview: some View {
        let isolated = model.prefs.previewingOnly(id)
        let art = BarDrawing(isolated, model.readings, model.history)
        return HStack(spacing: 12) {
            Text(L10n.text("Settings.single.preview")).font(.system(size: 12, weight: .medium))
            Text(L10n.format("Settings.points", Int(art.geometry.size.width))).foregroundStyle(.secondary).monospacedDigit()
            Spacer()
            Image(nsImage: art.image(preview: true, zoom: 1.65))
                .interpolation(.high).padding(.horizontal, 10).frame(height: 47)
                .background(Color(red: 0.16, green: 0.23, blue: 0.33), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityLabel(art.description)
        }.font(.system(size: 12))
    }

    private var ordinaryStyle: some View {
        VStack(alignment: .leading, spacing: 13) {
            SettingSection {
                SettingLine(id == .network ? L10n.text("Settings.single.direction") : L10n.text("Settings.single.left")) {
                    CenteredPicker(L10n.text("Settings.mark"), selection: binding(\.mark),
                                   options: SingleStyle.marks(id)) { $0.title }.frame(width: 184)
                }
                if id != .network && style.mark != .hidden {
                    Divider()
                    SwitchLine(L10n.text("Settings.single.hideText"), value: binding(\.hideText))
                }
                if !style.hideText {
                    Divider()
                    SettingLine(L10n.text("Settings.single.layout")) {
                        Picker(L10n.text("Settings.single.layout"), selection: binding(\.vertically)) {
                            Text(L10n.text("Settings.oneRow")).tag(false)
                            Text(L10n.text("Settings.twoRows")).tag(true)
                        }.pickerStyle(.segmented).labelsHidden().frame(width: 174)
                    }
                    Divider()
                    let top = style.vertically ? L10n.text("Settings.top") : L10n.text("Settings.single.first")
                    let bottom = style.vertically ? L10n.text("Settings.bottom") : L10n.text("Settings.single.second")
                    SettingLine(top) {
                        if style.second != nil {
                            SmallIcon(L10n.text("Settings.single.swap"), "arrow.up.arrow.down") {
                                model.change { $0.singles[id]?.flip() }
                            }
                        }
                        sample(style.first)
                        CenteredPicker(L10n.format("Settings.readingAt", top), selection: Binding(get: { style.first }, set: { first in
                            model.change { $0.singles[id]?.setFirst(first) }
                        }), options: id.manifest.fields) { $0.title }.frame(width: 184)
                    }
                    Divider()
                    SettingLine(bottom) {
                        if let next = style.second { sample(next) }
                        CenteredPicker(L10n.format("Settings.readingAt", bottom), selection: Binding(get: { style.second }, set: { second in
                            model.change { $0.singles[id]?.setSecond(second, for: id) }
                        }), options: [nil] + id.manifest.fields.map(Optional.some)) {
                            $0?.title ?? L10n.text("Settings.single.hide")
                        }.frame(width: 184)
                    }
                    if id != .cpu {
                        Divider()
                        SettingLine(L10n.text("Settings.single.units")) {
                            Picker(L10n.text("Settings.single.units"), selection: binding(\.unit)) {
                                ForEach(UnitStyle.allCases) { value in Text(value.title).tag(value) }
                            }.pickerStyle(.segmented).labelsHidden().frame(width: 174)
                        }
                    }
                }
            }
            if style.mark == .rings && !fromIslandDial { dialSettings }
            if id == .network {
                Hint(L10n.text("Settings.single.networkNote"))
            }
        }
    }

    private var dialSettings: some View {
        let battery = id == .battery
        let positions = DialPosition.allCases.filter { !$0.isText || battery }
        return SettingSection(battery ? L10n.text("Settings.single.battery") : L10n.text("Settings.single.rings"),
            note: battery ? L10n.text("Settings.single.batteryNote") : nil) {
            ForEach(positions) { pos in
                if pos != positions.first { Divider() }
                let item = style.dial[pos]
                SettingLine(pos.title) {
                    if case .field(let field) = item { sample(field) }
                    if item == .icon {
                        Image(systemName: battery ? model.readings.menuSupply.symbol : id.symbol)
                            .foregroundStyle(.secondary).frame(width: 23)
                    }
                    CenteredPicker(pos.title, selection: Binding(get: { style.dial[pos] }, set: { next in
                        model.change { $0.singles[id]?.dial[pos] = next }
                    }), options: DialStyle.choices(id, pos), disabled: { cannotHide($0, at: pos) }) {
                        $0.name(for: id)
                    }.frame(width: 184)
                }.disabled(pos.isText && style.dial.hideText)
            }
            if battery {
                Divider()
                SwitchLine(L10n.text("Settings.single.hideText"), value: binding(\.dial.hideText)).disabled(!style.dial.hasSymbol)
            }
        }
    }
    private func cannotHide(_ option: DialPart, at position: DialPosition) -> Bool {
        guard option == .hidden else { return false }
        var candidate = style.dial
        candidate[position] = .hidden
        return id == .battery && !candidate.hasSymbol && candidate.textFields.isEmpty
    }
    private func sample(_ field: Field) -> some View {
        Text(model.readings.string(field, mode: .compact)).monospacedDigit()
            .font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
    }
    private func binding<T>(_ key: WritableKeyPath<SingleStyle, T>) -> Binding<T> {
        Binding(get: { style[keyPath: key] },
                set: { value in model.change { $0.singles[id]?[keyPath: key] = value } })
    }
}
