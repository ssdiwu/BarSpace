import SwiftUI
import BarSpaceCore

enum IslandPhase: Equatable {
    case resting, open, pinned, notice(IslandNotice)
    var isOpen: Bool { self == .open || self == .pinned }
}

/// A separate window paints both wings. It is never a key window, receives no
/// pointer events and steps aside near native overflow controls.
struct IslandWings: View {
    let model: AppModel
    let left: [IslandContent]
    let right: [IslandContent]
    let geometry: IslandGeometry

    var body: some View {
        HStack(spacing: 0) {
            side(left, width: geometry.left, leading: true)
            if geometry.notched {
                Color.clear.frame(width: geometry.exclusion.width)
            } else {
                Capsule().fill(.white.opacity(0.65)).frame(width: 22, height: 3)
                    .frame(width: geometry.exclusion.width)
            }
            side(right, width: geometry.right, leading: false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 11, bottomTrailingRadius: 11))
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
    }

    private func side(_ items: [IslandContent], width: CGFloat, leading: Bool) -> some View {
        Group {
            if items.count >= 2 {
                let third = items.count == 3 ? min(51, width * 0.44) : 0
                HStack(spacing: 0) {
                    if leading, third > 0 { reading(items[2], width: third) }
                    VStack(alignment: .leading, spacing: geometry.compact.height >= 30 ? 2 : 0) {
                        row(items[0])
                        row(items[1])
                    }
                    .padding(.horizontal, 4)
                    .frame(width: max(0, width - third))
                    .clipped()
                    .overlay(alignment: leading ? .leading : .trailing) {
                        if third > 0 {
                            Color.white.opacity(0.25).frame(width: 0.5, height: 16)
                                .accessibilityHidden(true)
                        }
                    }
                    if !leading, third > 0 { reading(items[2], width: third) }
                }
            } else if let item = items.first {
                if geometry.notched {
                    reading(item, width: width)
                } else {
                    ViewThatFits(in: .horizontal) {
                        wing(item).fixedSize()
                        reading(item, width: width)
                    }.frame(width: width)
                }
            } else {
                Color.clear
            }
        }
        .frame(width: width).clipped()
    }

    private func row(_ item: IslandContent) -> some View {
        let field = item.field
        let symbol = field.direction.map { $0 == "↑" ? "arrow.up" : "arrow.down" } ?? item.plugin.symbol
        return HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(item.plugin.tint).frame(width: 13)
            Text(model.readings.string(field, mode: .compact))
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.white).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
                .frame(minWidth: 28, alignment: .trailing)
        }
        .frame(height: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.format("UI.island.metric", item.plugin.title, field.title))
        .accessibilityValue(model.readings.menuAccessibilityValue(field))
    }

    private func wing(_ content: IslandContent) -> some View {
        let field = content.field
        return HStack(spacing: 3) {
            Image(systemName: field.direction == nil ? content.plugin.symbol : field.direction == "↑" ? "arrow.up" : "arrow.down")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(content.plugin.tint)
            Text(model.readings.string(field, mode: .compact))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1)
        }
        .padding(.horizontal, 3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.format("UI.island.metric", content.plugin.title, field.title))
        .accessibilityValue(model.readings.menuAccessibilityValue(field))
    }

    private func reading(_ value: IslandContent, width: CGFloat) -> some View {
        let key = value.field
        let name = key.direction.map { $0 == "↑" ? "arrow.up" : "arrow.down" } ?? value.plugin.symbol
        return VStack(spacing: 1) {
            Image(systemName: name).font(.system(size: 9, weight: .semibold))
                .foregroundStyle(value.plugin.tint).frame(height: 11)
            Text(model.readings.string(key, mode: .compact))
                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white).monospacedDigit().lineLimit(1).minimumScaleFactor(width > 32 ? 0.85 : 0.57)
        }
        .padding(.horizontal, 2).frame(width: width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.format("UI.island.metric", value.plugin.title, key.title))
        .accessibilityValue(model.readings.menuAccessibilityValue(key))
    }
}

@MainActor @Observable final class IslandPresentation {
    var geometry: IslandGeometry?
    var phase = IslandPhase.resting
    var left: [IslandContent] = []
    var right: [IslandContent] = []
    var visible = false
    var dropActive = false
    var shelfGroup: ShelfGroup?
    var acceptsNotice: Bool { !dropActive && !phase.isOpen }
    func panelFrame(for model: AppModel) -> CGRect? {
        guard let plan = geometry else { return nil }
        if dropActive && !phase.isOpen {
            let height = plan.headerHeight + 60
            return CGRect(x: plan.expanded.minX, y: plan.expanded.maxY - height,
                          width: plan.expanded.width, height: height)
        }
        switch phase {
        case .resting: return plan.trigger
        case .open, .pinned: return plan.expandedFrame(shelf: IslandShelfLayout(model, selection: shelfGroup))
        case .notice: return plan.message
        }
    }

    func beginFileOffer() {
        // Replacing a short-lived notice must not leave its expiry attached to the drop.
        if case .notice = phase { phase = .resting }
        dropActive = true
    }
    @ObservationIgnored var pinShelf: (() -> Void)?
    @ObservationIgnored var resizeShelf: (() -> Void)?
    @ObservationIgnored var trigger: (() -> Void)?
    @ObservationIgnored var dismiss: (() -> Void)?
    @ObservationIgnored var jump: ((PanelRoute) -> Void)?
}

extension IslandGeometry {
    func expandedFrame(shelf: IslandShelfLayout) -> CGRect {
        var frame = expandedSurface
        frame.origin.y -= shelf.height
        frame.size.height += shelf.height
        return frame
    }
}

/// Leave the full camera mask clear even when the localized name is wide.
struct IslandHeaderTitle: View {
    let name: String
    let geometry: IslandGeometry

    var body: some View {
        let label = Label(name, systemImage: "rectangle.grid.1x2.fill")
        Group {
            if geometry.notched {
                let space = geometry.exclusion.minX - geometry.expanded.minX
                    - IslandHeaderTitle.inset - CameraShade.overscan
                ViewThatFits(in: .horizontal) {
                    label.fixedSize()
                    Text(name).lineLimit(1).minimumScaleFactor(0.75)
                }
                .padding(.horizontal, 4)
                .frame(maxWidth: max(0, space), alignment: .leading)
            } else {
                label.padding(.horizontal, 4)
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.white.opacity(0.83))
        .frame(minHeight: 23)
    }

    static let inset: CGFloat = 13
}

enum IslandMetricLayout {
    static let rowHeight: CGFloat = 86
    static let cardHeight: CGFloat = 68
    static let topInset = (rowHeight - cardHeight) / 2
}

struct IslandView: View {
    static let compactNotchRadius: CGFloat = 12
    static var expandLabel: String { L10n.format("UI.island.expand", L10n.text("App.name")) }

    let model: AppModel
    let state: IslandPresentation
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if let geometry = state.geometry {
            let expanded = state.phase.isOpen
            let contentOffset: CGFloat = state.visible ? 0 : -5
            let radius: CGFloat = expanded ? 22 : geometry.notched ? Self.compactNotchRadius : 10
            let shape = UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius,
                                                style: .continuous)
            ZStack(alignment: .top) {
                if #available(macOS 26.0, *), expanded, geometry.notched {
                    NotchedIslandSurface(geometry: geometry, opacity: model.prefs.islandOpacity,
                                         frost: model.prefs.islandFrost, solid: reduceTransparency,
                                         fadeDepth: model.prefs.islandFadeDepth, contentOffset: contentOffset)
                } else if #available(macOS 26.0, *), expanded, !reduceTransparency {
                    if model.prefs.islandFrost > 0 {
                        FrostBackground(outline: .island(reach: 0), strength: model.prefs.islandFrost)
                            .allowsHitTesting(false)
                    }
                    shape.islandGlass(opacity: model.prefs.islandOpacity)
                } else {
                    shape.fill(.black)
                }
                if state.dropActive {
                    Label(L10n.text("Shelf.release"), systemImage: "tray.and.arrow.down.fill")
                        .padding(.top, geometry.headerHeight)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .foregroundStyle(.mint)
                } else if expanded {
                    let shelf = IslandShelfLayout(model, selection: state.shelfGroup)
                    VStack(spacing: 0) {
                        controls(geometry)
                        if !model.prefs.islandItems.isEmpty { metrics.frame(height: IslandMetricLayout.rowHeight) }
                        if shelf.enabled {
                            ShelfView(model: model, island: state)
                        } else {
                            IslandShortcuts(model: model, state: state)
                        }
                    }
                    .frame(width: geometry.expanded.width)
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: shelf.height) {
                        // Resize outside SwiftUI's update, using the latest store and presentation.
                        Task { @MainActor in state.resizeShelf?() }
                    }
                    .opacity(state.visible ? 1 : 0)
                    .offset(y: contentOffset)
                } else if case .notice(let info) = state.phase {
                    Button { state.dismiss?() } label: {
                        HStack(spacing: 9) {
                            Image(systemName: info.symbol)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(info == .copyFailed ? .orange : .mint)
                            Text(info.title).font(.system(size: 13.5, weight: .medium)).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .padding(.top, geometry.notched ? geometry.headerHeight : 0)
                        .padding(.bottom, 4)
                } else {
                    Button { state.trigger?() } label: {
                        HStack(spacing: 0) {
                            if geometry.notched {
                                Color.clear.frame(width: geometry.exclusion.width)
                            } else {
                                Capsule().fill(.white.opacity(0.65)).frame(width: 22, height: 3)
                                    .frame(width: geometry.exclusion.width)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(Self.expandLabel)
                }
            }
            .foregroundStyle(.white).environment(\.colorScheme, .dark)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
    }

    private func controls(_ geometry: IslandGeometry) -> some View {
        HStack(spacing: 0) {
            Button { state.trigger?() } label: {
                IslandHeaderTitle(name: L10n.text("App.name"), geometry: geometry)
            }.buttonStyle(QuietPress()).accessibilityLabel(L10n.format("UI.island.togglePin", L10n.text("App.name")))
            Spacer()
            HStack(spacing: 2) {
                SmallIcon(state.phase == .pinned ? L10n.text("UI.island.unpin") : L10n.text("UI.island.pin"),
                          state.phase == .pinned ? "pin.fill" : "pin", size: 11) { state.trigger?() }
                SmallIcon(L10n.text("UI.island.collapse"), "xmark", size: 11) { state.dismiss?() }
            }.foregroundStyle(.white.opacity(0.78))
        }
        .padding(.horizontal, IslandHeaderTitle.inset)
        .frame(height: geometry.headerHeight)
    }

    private var metrics: some View {
        HStack(spacing: 4) {
            ForEach(model.prefs.islandItems) { id in
                Button { state.jump?(.detail(id)) } label: {
                    VStack(spacing: 5) {
                        HStack(spacing: 4) {
                            Image(systemName: id.symbol).foregroundStyle(id.tint)
                                .font(.system(size: 10.5, weight: .medium))
                            Text(id == .disk ? L10n.text("UI.island.free") : id.title).font(.system(size: 10.5)).lineLimit(1)
                                .foregroundStyle(.white.opacity(0.76))
                        }
                        let field: Field = id == .disk ? .diskFree : id.primary
                        Text((id == .network ? "↓" : "") + model.readings.string(field, mode: .compact))
                            .font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.65)
                        if id == .network {
                            Text("↑" + model.readings.string(.upload, mode: .compact))
                                .font(.system(size: 10.5, weight: .medium, design: .rounded)).monospacedDigit()
                                .foregroundStyle(.white.opacity(0.65)).frame(height: 12)
                        } else {
                            FillMeter(fraction: model.readings.fraction(id == .disk ? .diskRemaining : id.primary), tint: id.tint)
                                .frame(maxWidth: 48).frame(height: 12)
                        }
                    }.frame(maxWidth: .infinity, minHeight: IslandMetricLayout.cardHeight)
                        .padding(.horizontal, 1)
                        .background(Color.white.opacity(0.068), in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                }.buttonStyle(QuietPress())
                    .accessibilityLabel(L10n.format("UI.island.details", id.title))
                    .accessibilityValue(id.islandReading(model.readings))
            }
        }.padding(.horizontal, 13)
    }
}

extension PluginID {
    func islandReading(_ readings: Readings) -> String {
        if self != .network { return readings.string(self == .disk ? .diskFree : primary) }
        return [Field.download, .upload].map { $0.title + " " + readings.string($0) }
            .joined(separator: L10n.text("UI.accessibility.itemSeparator"))
    }
}

struct IslandShortcuts: View {
    let model: AppModel
    let state: IslandPresentation
    var capture: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            if let capture {
                tool(L10n.text(model.shelf.recording == nil ? "Shelf.title" : "Shelf.capture"),
                     symbol: model.shelf.recording == nil ? "clipboard" : "plus.circle.fill", action: capture)
                    .help(L10n.text(model.shelf.recording == nil ? "Shelf.remember" : "Shelf.drag"))
                if let recording = model.shelf.recording {
                    SmallIcon(L10n.text(recording ? "Shelf.pause" : "Shelf.resume"),
                              recording ? "pause.circle" : "play.circle", size: 14) {
                        guard model.prefs.action(.shelf, at: .island) == .shelf else { return }
                        state.pinShelf?()
                        model.shelf.chooseRecording(!recording)
                    }
                    .foregroundStyle(recording ? Color.mint : Color.secondary)
                }
            }
            if model.prefs.action(.wipe, at: .island) == .chooseDuration {
                tool(L10n.text("UI.island.wipe"), symbol: PluginID.wipe.symbol) {
                    guard model.prefs.action(.wipe, at: .island) == .chooseDuration else { return }
                    state.jump?(.detail(.wipe))
                }
                .accessibilityLabel(L10n.text("UI.island.chooseDuration"))
                .help(L10n.text("UI.island.chooseDuration"))
            }
            if model.prefs.action(.awake, at: .island) == .keepAwake {
                let running = model.awake.running
                let retry = model.awake.state == .releasing
                let hint = model.awakeActionHint
                tool(retry ? L10n.text("Awake.retryStop") :
                        (running ? L10n.text("Awake.stopShort") : L10n.text("Awake.short")),
                     symbol: running ? "stop.circle.fill" : model.awake.state.symbol) {
                    guard model.prefs.action(.awake, at: .island) == .keepAwake else { return }
                    model.openTool(.awake, at: .island)
                    if model.awake.issue != nil { state.jump?(.detail(.awake)) }
                }
                .foregroundStyle(retry ? Color.orange : (running ? Color.mint : Color.white.opacity(0.86)))
                .disabled(model.awake.requestingDisplaySleep && !model.awake.needsStop)
                .accessibilityLabel(hint).help(hint)
            }
            Spacer(minLength: 0)
            SmallIcon(L10n.text("UI.island.settings"), "gearshape", size: 13) { model.go(.island) }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white.opacity(0.86))
        .padding(.horizontal, 13)
        .frame(height: 46)
    }

    private func tool(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).accessibilityHidden(true)
                Text(title).lineLimit(1).allowsTightening(true).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 5).frame(height: 28)
        }.buttonStyle(QuietPress())
    }
}
