import SwiftUI
import BarSpaceCore
import BarSpaceSystem

struct PanelBackdrop: Shape {
    static let cornerRadius: CGFloat = 13
    var tip: CGFloat?
    func path(in rect: CGRect) -> Path {
        let y = rect.minY + 7, xmax = rect.maxX, ymax = rect.maxY
        let radius = Self.cornerRadius
        guard let tip else {
            let body = CGRect(x: rect.minX, y: y, width: rect.width, height: max(0, ymax - y))
            return Path(roundedRect: body, cornerRadius: radius)
        }
        let x = min(rect.maxX - 16, max(16, tip))
        var path = Path()
        path.move(to: CGPoint(x: radius, y: y))
        path.addLine(to: CGPoint(x: x - 8, y: y))
        path.addCurve(to: CGPoint(x: x - 1, y: 0.9), control1: CGPoint(x: x - 5.5, y: y),
                      control2: CGPoint(x: x - 2, y: 1.2))
        path.addQuadCurve(to: CGPoint(x: x + 1, y: 0.9), control: CGPoint(x: x, y: 0.1))
        path.addCurve(to: CGPoint(x: x + 8, y: y), control1: CGPoint(x: x + 2, y: 1.2),
                      control2: CGPoint(x: x + 5.5, y: y))
        path.addLine(to: CGPoint(x: xmax - radius, y: y))
        path.addQuadCurve(to: CGPoint(x: xmax, y: y + radius), control: CGPoint(x: xmax, y: y))
        path.addLine(to: CGPoint(x: xmax, y: ymax - radius))
        path.addQuadCurve(to: CGPoint(x: xmax - radius, y: ymax), control: CGPoint(x: xmax, y: ymax))
        path.addLine(to: CGPoint(x: radius, y: ymax))
        path.addQuadCurve(to: CGPoint(x: 0, y: ymax - radius), control: CGPoint(x: 0, y: ymax))
        path.addLine(to: CGPoint(x: 0, y: y + radius))
        path.addQuadCurve(to: CGPoint(x: radius, y: y), control: CGPoint(x: 0, y: y))
        path.closeSubpath()
        return path
    }
}

@MainActor @Observable final class PanelSize {
    var tip: CGFloat? = 200
    var maximum: CGFloat = 790
    var height: CGFloat = 365
}

struct PanelSeparator: View {
    @Environment(\.pixelLength) private var pixelLength

    var body: some View {
        Color.separator.opacity(0.65)
            .frame(height: pixelLength)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct PanelSurface: ViewModifier {
    let shape: PanelBackdrop
    let opacity: Int
    let frost: Int
    @Environment(\.pixelLength) private var pixel
    @Environment(\.colorScheme) private var scheme
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(Color(nsColor: .windowBackgroundColor), in: shape)
                .clipShape(shape)
                .overlay(shape.stroke(.primary.opacity(0.21), lineWidth: 0.8))
        } else if #available(macOS 26.0, *) {
            content.clipShape(shape).background {
                if frost > 0 {
                    FrostBackground(outline: .panel(tip: shape.tip), strength: frost)
                        .allowsHitTesting(false)
                }
                if opacity > 0 {
                    glass.opacity(Double(opacity) / 100).allowsHitTesting(false)
                }
            }
        } else {
            content.background(.thickMaterial, in: shape)
                .clipShape(shape)
                .overlay(shape.stroke(.primary.opacity(0.21), lineWidth: 0.8))
        }
    }
    // A custom glass path with a tip allocates a large transient graphics
    // surface on macOS 27. Clip one standard glass surface to the same path.
    @available(macOS 26, *)
    @ViewBuilder private var glass: some View {
        if shape.tip == nil {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            Color.clear.glassEffect(.regular, in: .rect(cornerRadius: PanelBackdrop.cornerRadius, style: .circular))
                .clipShape(shape)
                .overlay {
                    // Restore only the rim clipped off along the top edge.
                    shape.stroke(.black.opacity(scheme == .dark ? 0.38 : 0.21), lineWidth: pixel)
                        .offset(y: -pixel / 2)
                        .mask(alignment: .top) { Rectangle().frame(height: 7 + PanelBackdrop.cornerRadius) }
                }
        }
    }
}

struct PanelView: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let model: AppModel
    let size: PanelSize
    let route: PanelRoute
    var navigation = SettingsNavigation()
    let resize: (CGFloat) -> Void

    @Environment(\.pixelLength) private var pixel
    private static let titleHeight: CGFloat = 40
    private static let titleInset: CGFloat = 4
    private static let toolsHeight: CGFloat = 39

    var body: some View {
        let shape = PanelBackdrop(tip: size.tip)
        return Group {
            if route == .detail(.cables) {
                // Keep navigation and shortcuts reachable above and below
                // the independently scrolling port reports.
                VStack(spacing: 0) {
                    titleBar
                    scrolling(details, fixedHeight: Self.titleHeight + Self.titleInset + Self.toolsHeight + pixel)
                    tools
                }
                #if BARSPACE_NATIVE_TESTS
                // The test panel stays offscreen. Expose its controls for
                // accessibility hit-testing without replacing its host.
                .environment(\.accessibilityEnabled, true)
                #endif
            } else {
                scrolling(contents, fixedHeight: 0)
            }
        }
        .padding(.top, 7)
        .modifier(PanelSurface(shape: shape, opacity: model.prefs.panelOpacity,
                               frost: model.prefs.panelFrost, reduceTransparency: reduceTransparency))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(route.title)
    }

    private func scrolling<Content: View>(_ content: Content, fixedHeight: CGFloat) -> some View {
        ScrollView(.vertical) {
            content
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height + fixedHeight } action: {
                    resize(ceil($0) + 7)
                }
        }
        .scrollDisabled(route != .detail(.shelf) && size.height <= size.maximum)
    }

    var contents: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleBar
            details
            tools
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var titleBar: some View {
        HStack(spacing: 7) {
            if let plugin = route.plugin {
                SmallIcon(L10n.text("UI.panel.back"), "chevron.left", size: 13) { model.reveal(.overview) }
                    .focusEffectDisabled(!navigation.usingKeyboard)
                Image(systemName: plugin.symbol).foregroundStyle(plugin.tint)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "square.grid.2x2.fill")
                    .foregroundStyle(.secondary).padding(.leading, 6).accessibilityHidden(true)
            }
            Text(route.title).font(.system(size: 14, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Spacer()
            if let plugin = route.plugin {
                SmallIcon(L10n.format("UI.panel.pluginSettings", plugin.title), "slider.horizontal.3") { model.go(.plugin(plugin)) }
            } else {
                SmallIcon(L10n.text("UI.panel.plugins"), "puzzlepiece.extension") { model.go(.plugins) }
            }
            SmallIcon(L10n.text("UI.panel.close"), "xmark", size: 11) { model.actions?.hidePanel() }
        }.frame(height: Self.titleHeight).padding(.horizontal, 11).padding(.top, Self.titleInset)
    }

    private var details: some View {
        Group {
            switch route {
            case .overview: OverviewView(model: model)
            case .detail(.wipe): WipePicker(model: model)
            case .detail(.shelf): ShelfView(model: model)
            case .detail(.cables): CablePanel(model: model)
            case .detail(.awake): AwakeControls(model: model)
            case .detail(.wechat):
                JumpRow(text: L10n.format("UI.panel.pluginSettings", PluginID.wechat.title), symbol: "doc.on.clipboard") { model.go(.plugin(.wechat)) }
            case .detail(let id): StatusDetails(model: model, id: id)
            }
        }
        .padding(.horizontal, route == .overview ? 14 : 18)
        .padding(.top, route == .overview ? 1 : 7)
        .padding(.bottom, 14)
    }

    @ViewBuilder private var tools: some View {
        PanelSeparator().padding(.horizontal, 18)
        HStack(spacing: 5) {
            ForEach(model.prefs.tools(at: .shortcuts).filter { $0 != route.plugin }) { id in
                Button { model.openTool(id, at: .shortcuts) } label: {
                    let active = id == .awake && model.awake.running
                    Label(id.shortcutTitle,
                          systemImage: id == .awake ? model.awake.state.symbol : id.symbol)
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 5).frame(height: 25)
                        .foregroundStyle(active ? Color.accentColor : .secondary)
                        .accessibilityLabel(id == .awake ? id.title + " · " + model.awake.state.label : id.title)
                }.buttonStyle(QuietPress())
            }
            Spacer()
            Button {
                if let id = route.plugin, id == .battery || !id.isMetric { model.go(.plugin(id)) }
                else { model.go(.menu, edit: route.plugin) }
            } label: {
                Label(L10n.text("UI.panel.settings"), systemImage: "gearshape").padding(.horizontal, 7).frame(height: 25)
                    .overlay(alignment: .topTrailing) {
                        if model.updates.availableVersion != nil {
                            Circle().fill(.red).frame(width: 6, height: 6).accessibilityHidden(true)
                        }
                    }
                    .accessibilityHint(model.updates.availableVersion == nil ? "" : model.updates.actionTitle)
            }.buttonStyle(QuietPress())
        }.font(.system(size: 12)).foregroundStyle(.secondary)
            .padding(.horizontal, 10).frame(height: Self.toolsHeight)
    }
}

struct WipePicker: View {
    let model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text(L10n.text("UI.wipe.choose")).font(.system(size: 15, weight: .semibold))
            HStack(spacing: 9) {
                ForEach(WipeDuration.allCases) { duration in
                    let chosen = duration == model.prefs.wipeDuration
                    Button { model.actions?.startWipe(duration) } label: {
                        Text(duration.title)
                            .foregroundStyle(chosen ? Color.accentColor : .primary)
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity).frame(height: 46)
                            .background(chosen ? Color.accentColor.opacity(0.13) : Color.subtle,
                                        in: RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9)
                                .strokeBorder(chosen ? Color.accentColor.opacity(0.65) : .clear))
                    }.buttonStyle(QuietPress())
                        .disabled(!model.permissions.ready)
                        .accessibilityLabel(chosen
                            ? L10n.format("UI.wipe.startDefault", duration.title)
                            : L10n.format("UI.wipe.start", duration.title))
                }
            }
            Hint(L10n.text("UI.wipe.instructions"), icon: "keyboard")
            if let reason = model.wipeMessage {
                Hint(reason, icon: "exclamationmark.circle", warning: true)
            }
            if !model.permissions.ready {
                Divider()
                Text(model.permissions.explanation).font(.system(size: 12, weight: .medium))
                HStack {
                    Button(L10n.text("UI.wipe.permissions")) { model.go(.plugin(.wipe)) }
                    Button(L10n.text("UI.wipe.recheck")) { model.refreshStatus() }
                }
            }
        }
    }
}
