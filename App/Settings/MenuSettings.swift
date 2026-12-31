import SwiftUI
import BarSpaceCore

enum MenuEditor: String, Identifiable, CaseIterable {
    case order, pairs, individual
    var title: String {
        switch self {
        case .order: L10n.text("Settings.menu.order")
        case .pairs: L10n.text("Settings.menu.pairs")
        case .individual: L10n.text("Settings.menu.individual")
        }
    }
    var id: Self { self }
}

struct ReadingEditorPicker: View {
    let title: String
    @Binding var selection: MenuEditor

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(MenuEditor.allCases) { editor in Text(editor.title).tag(editor) }
        }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 355).padding(.top, 1)
    }
}

struct MenuSettings: View {
    @Bindable var model: AppModel
    @Binding var zoom: Double
    @Binding var draft: PairDraft?

    var body: some View {
        VStack(spacing: 11) {
            MenuPreview(model: model, zoom: $zoom)
                .padding(.horizontal, 25)
            if model.statusConstrained {
                Hint(L10n.format("Settings.menu.overflow", L10n.text("App.name")),
                     icon: "chevron.left.2")
                    .padding(.horizontal, 27)
            }
            ReadingEditorPicker(title: L10n.text("Settings.menu.edit"), selection: $model.menuEditor)
            SettingsScroll {
                switch model.menuEditor {
                case .order: MenuOrder(model: model)
                case .pairs: PairEditor(model: model, draft: $draft)
                case .individual:
                    SingleEditor(model: model) { plugin in
                        draft = PairDraft(first: plugin)
                        model.menuEditor = .pairs
                    }
                }
            }.id(model.menuEditor)
        }
    }
}

/// A preview can be clicked while its actual menu item is inside system overflow.
/// Anchor the preview's popover to the chosen visual column in this window.
@MainActor final class PreviewReference {
    weak var view: NSView?

    func contains(_ point: CGPoint) -> Bool {
        guard let view, let window = view.window, !view.isHiddenOrHasHiddenAncestor else { return false }
        // AppKit may report the whole unclipped parent as visible, including
        // the gap between the two columns. Only this marker is a target.
        let local = view.convert(window.convertPoint(fromScreen: point), from: nil)
        return view.bounds.contains(local) && view.visibleRect.contains(local)
    }

    func anchor(x: CGFloat, width: CGFloat) -> MenuAnchor? {
        guard let view, let window = view.window, let screen = window.screen else { return nil }
        let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
        return MenuAnchor(screen: screen, column: CGRect(x: frame.minX + x, y: frame.minY,
                                                          width: width, height: frame.height),
                          currentPreview: self)
    }
}
struct PreviewMarker: NSViewRepresentable {
    let reference: PreviewReference
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        reference.view = view
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) { reference.view = nsView }
}

struct SettingsPreviewHeader<Detail: View>: View {
    let title: String
    let width: CGFloat
    @Binding var zoom: Double
    @ViewBuilder var detail: Detail

    var body: some View {
        HStack(spacing: 9) {
            Text(title).font(.system(size: 12, weight: .medium))
            Text(L10n.format("Settings.points", Int(width)))
                .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
            detail
            Spacer()
            HStack(spacing: 1) {
                ForEach([1.0, 2.0], id: \.self) { value in
                    Button { zoom = value } label: {
                        Text(value == 1 ? "1×" : "2×")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .frame(width: 31, height: 19)
                            .background(.white.opacity(zoom == value ? 0.22 : 0), in: RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityLabel(value == 1 ? L10n.text("Settings.menu.actual") : L10n.text("Settings.menu.double"))
                        .accessibilityAddTraits(zoom == value ? .isSelected : [])
                }
            }.padding(2).background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
        }
        .foregroundStyle(.white.opacity(0.9))
    }
}

extension View {
    func settingsPreviewBackground() -> some View {
        self.background(
            LinearGradient(colors: [Color(red: 0.12, green: 0.21, blue: 0.32),
                                    Color(red: 0.20, green: 0.29, blue: 0.42)],
                           startPoint: .leading, endPoint: .trailing),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        ).environment(\.colorScheme, .dark)
    }
}

struct MenuPreview: View {
    @State private var marker = PreviewReference()
    let model: AppModel
    @Binding var zoom: Double
    var body: some View {
        let art = BarDrawing(model.prefs, model.readings, model.history, awakeState: model.awake.state, community: model.community.menu)
        let size = art.geometry.size
        let showing = model.menuEditor == .individual
        let width = art.geometry.cell(for: model.editMetric)?.frame.width
        VStack(spacing: 0) {
            SettingsPreviewHeader(title: L10n.text("Settings.menu.preview"), width: size.width, zoom: $zoom) {
                if showing, let width {
                    let name = model.prefs.paired(model.editMetric) ? L10n.text("Settings.menu.pairedColumn") : model.editMetric.title
                    Text(L10n.format("Settings.menu.columnWidth", name, Int(width)))
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(.horizontal, 15).padding(.top, 9)
            GeometryReader { proxy in
                ScrollView(.horizontal, showsIndicators: true) {
                    ZStack(alignment: .topLeading) {
                        Image(nsImage: art.image(selected: showing ? model.editMetric : nil, preview: true, zoom: zoom))
                            .interpolation(.high).accessibilityHidden(true)
                        ForEach(art.geometry.cells, id: \.column.id) { cell in
                            if case .community(let id) = cell.column,
                               let item = art.community.first(where: { $0.id == id }) {
                                Button { model.openCommunity(id) } label: {
                                    Color.clear.frame(width: cell.frame.width * zoom, height: cell.frame.height * zoom)
                                        .contentShape(Rectangle())
                                }.buttonStyle(QuietPress()).offset(x: cell.frame.minX * zoom)
                                    .accessibilityLabel(item.name + " " + item.text)
                            } else if cell.column.members.isEmpty {
                                hit(L10n.text("Settings.overview"), cell.frame, route: .overview)
                            } else {
                                ForEach(cell.column.members) { id in
                                    hit(L10n.format("Settings.menu.details", id.title), cell.rect(of: id), route: .detail(id))
                                }
                            }
                        }
                    }.frame(width: size.width * zoom, height: size.height * zoom)
                        .background(PreviewMarker(reference: marker).allowsHitTesting(false))
                        .onGeometryChange(for: CGRect.self) { proxy in
                            proxy.frame(in: .global)
                        } action: { _ in
                            updateAnchor(art.geometry)
                        }
                        .onChange(of: art.geometry) { _, next in updateAnchor(next) }
                        .frame(minWidth: proxy.size.width, minHeight: proxy.size.height)
                }
                .scrollDisabled(size.width * zoom <= proxy.size.width)
            }.frame(height: 54).padding(.horizontal, 12).padding(.bottom, 5)
        }
        .settingsPreviewBackground()
    }
    private func updateAnchor(_ geometry: MenuGeometry) {
        guard let route = model.panel, let cell = geometry.cell(for: route.plugin) else { return }
        let rect = cell.rect(of: route.plugin)
        // Resolve the hosting view after SwiftUI has applied the new frame.
        let scale = zoom
        DispatchQueue.main.async {
            if let anchor = marker.anchor(x: rect.minX * scale, width: rect.width * scale) {
                model.actions?.movePreview(route, to: anchor)
            }
        }
    }
    private func hit(_ label: String, _ rect: CGRect, route: PanelRoute) -> some View {
        Button {
            if let origin = marker.anchor(x: rect.minX * zoom, width: rect.width * zoom) {
                model.actions?.showPreview(route, from: origin)
            } else { model.reveal(route) }
        } label: {
            Color.clear.frame(width: rect.width * zoom, height: rect.height * zoom).contentShape(Rectangle())
        }
        .buttonStyle(QuietPress())
        .offset(x: rect.minX * zoom, y: rect.minY * zoom)
        .help(L10n.format("Settings.menu.open", label)).accessibilityLabel(L10n.format("Settings.menu.previewOpen", label))
    }
}

private struct MenuOrder: View {
    @Bindable var model: AppModel
    var body: some View {
        let prefs = model.prefs
        let geometry = BarDrawing(prefs, model.readings, model.history, community: model.community.menu).geometry
        let minimumOnly = geometry.cells.count == 1 && geometry.cells.first?.column == .fallback
        let blocks = prefs.blocks
        SettingSection(L10n.text("Settings.menu.items"), note: L10n.text("Settings.menu.itemsNote")) {
            ForEach(blocks, id: \.self) { block in
                let isFirst = block == blocks.first
                if !isFirst { Divider() }
                HStack(spacing: 10) {
                    VStack(spacing: 0) {
                        ForEach(block) { id in
                            item(id, member: block.count == 2)
                        }
                    }
                    if let id = block.first {
                        let width = block.reduce(nil as CGFloat?) { $0 ?? geometry.cell(for: $1)?.frame.width }
                        Text(width.map { L10n.format("Settings.points", Int($0)) } ?? "—")
                            .font(.system(size: 11)).monospacedDigit()
                            .foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
                        if block.count == 2 {
                            Button(L10n.text("Settings.menu.editPair")) { model.menuEditor = .pairs }
                                .controlSize(.small).frame(width: 72)
                        } else {
                            Button(L10n.text("Settings.menu.editStyle")) { model.editMetric = id; model.menuEditor = .individual }
                                .controlSize(.small).frame(width: 72)
                        }
                        HStack(spacing: 0) {
                            let label = block.map(\.title).joined(separator: L10n.text("Settings.menu.and"))
                            SmallIcon(L10n.format("Settings.moveUp", label), "chevron.up", size: 11, disabled: isFirst) {
                                model.change { $0.move(id, offset: -1) }
                            }
                            SmallIcon(L10n.format("Settings.moveDown", label), "chevron.down", size: 11, disabled: block == blocks.last) {
                                model.change { $0.move(id, offset: 1) }
                            }
                        }
                    }
                }
                .padding(.vertical, block.count == 2 ? 5 : 1)
            }
        }
        SettingSection(L10n.text("Settings.menu.width"), note: minimumOnly ?
            L10n.text("Settings.menu.allHidden") :
            L10n.text("Settings.menu.spacingNote")) {
            SettingLine(L10n.text("Settings.menu.networkWidth"), note: prefs.networkWidth == .reserved ? L10n.text("Settings.menu.reserved") : L10n.text("Settings.menu.fit")) {
                Picker(L10n.text("Settings.menu.networkWidth"), selection: model.binding(\.networkWidth)) {
                    ForEach(NetworkWidth.allCases, id: \.self) { width in Text(width.title).tag(width) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 222)
            }
            Divider()
            SettingLine(L10n.text("Settings.menu.gap")) {
                Slider(value: double(\.gap), in: 1...9, step: 1).frame(maxWidth: 252)
                    .accessibilityLabel(L10n.text("Settings.menu.gap"))
                Text(L10n.format("Settings.points", prefs.gap)).monospacedDigit().frame(width: 57, alignment: .trailing)
            }
            Divider()
            SettingLine(L10n.text("Settings.menu.markGap")) {
                Slider(value: double(\.markGap), in: 0...8, step: 1).frame(maxWidth: 252)
                    .accessibilityLabel(L10n.text("Settings.menu.markGap"))
                Text(L10n.format("Settings.points", prefs.markGap)).monospacedDigit().frame(width: 57, alignment: .trailing)
            }
            Divider()
            SettingLine(L10n.text("Settings.menu.totalWidth"), note: L10n.format("Settings.menu.minimumWidth", Int(geometry.minimumWidth))) {
                Slider(value: minimumOnly ? .constant(0.0) : double(\.extraWidth), in: 0...144, step: 1)
                    .frame(maxWidth: 252)
                    .accessibilityLabel(L10n.text("Settings.menu.increase"))
                    .accessibilityValue(L10n.format("Settings.menu.pointsSpoken", Int(geometry.size.width)))
                Text(L10n.format("Settings.points", Int(geometry.size.width))).monospacedDigit().frame(width: 57, alignment: .trailing)
                Button(L10n.text("Settings.menu.minimum")) { model.change { $0.extraWidth = 0 } }
                    .controlSize(.small).disabled(prefs.extraWidth == 0)
            }
        }.disabled(minimumOnly)
        ReadingAppearanceSettings(model: model, island: false)
        SettingSection(L10n.text("Settings.menu.tools")) {
            ForEach(PluginCatalog.all.filter { $0.kind == .action && $0.entry(at: .menu) != nil }) { item in
                SwitchLine(L10n.format("Shelf.menu", item.title), value: model.shown(item.id, .menu))
                    .disabled(!prefs.isEnabled(item.id))
            }
        }
    }

    private func double(_ key: WritableKeyPath<Preferences, Int>) -> Binding<Double> {
        Binding(get: { Double(model.prefs[keyPath: key]) },
                set: { value in model.change { $0[keyPath: key] = Int(value.rounded()) } })
    }

    private func item(_ id: PluginID, member: Bool) -> some View {
        let active = model.prefs.isEnabled(id)
        return HStack(spacing: 10) {
            Toggle(L10n.format("Settings.menu.show", id.title), isOn: model.shown(id, .menu)).labelsHidden()
                .toggleStyle(.checkbox).disabled(!active)
            Image(systemName: id.symbol).foregroundStyle(active ? id.tint : .secondary)
                .frame(width: 19).accessibilityHidden(true)
            Text(id.title).font(.system(size: 13, weight: .medium))
            Spacer()
            if !active {
                Button(L10n.text("Settings.disabled")) { model.page = .plugin(id) }.buttonStyle(.link)
            } else if member {
                Button(L10n.text("Settings.menu.individual")) { model.editMetric = id; model.menuEditor = .individual }
                    .buttonStyle(.link).font(.system(size: 11.5))
                    .accessibilityLabel(L10n.format("Settings.menu.itemStyle", id.title))
            } else {
                let config = model.prefs.single(id)
                Text(id == .battery ? L10n.text("Settings.menu.custom") :
                     config.hideText ? L10n.text("Settings.menu.markOnly") : config.second != nil && config.vertically ? L10n.text("Settings.twoRows") : L10n.text("Settings.oneRow"))
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
        }.frame(minHeight: member ? 28 : 39)
    }
}
