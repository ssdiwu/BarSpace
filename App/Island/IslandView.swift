import SwiftUI
import BarSpaceCore
import BarSpaceSystem

enum IslandSide: CaseIterable, Hashable { case left, right }

struct IslandSlot: Hashable {
    let side: IslandSide
    let index: Int
}

enum IslandPhase: Equatable {
    case resting, open, pinned, notice(IslandNotice), screenshot
    var isOpen: Bool { self == .open || self == .pinned }
}

extension IslandContent {
    var followsSpeed: Bool { plugin == .network && field.isSpeed && !iconOnly }

    // Use the same units and direction prefixes as the displayed reading.
    // Only live network rates may resize their column between samples.
    fileprivate func reservation(font: NSFont) -> CGFloat {
        let compact = unit == .compact
        let samples: [String]
        if field.isPercentage {
            samples = ["100%", "888%"]
        } else if field.usesByteUnits {
            let prefix = field == .diskRead ? "R " : field == .diskWrite ? "W " : ""
            let bytes = compact ? "888M" : (field.isSpeed ? "88.8 MB/s" : "88.8 MB")
            samples = [prefix + bytes]
        } else {
            switch field {
            case .supply: samples = Supply.allCases.map(\.compact)
            case .memoryPressure: samples = [MemoryPressure.normal, .warning, .critical].map(\.title)
            case .batteryTemperature, .cpuTemperature: samples = ["188°"]
            case .runtime: samples = ["188h88m"]
            case .hours: samples = ["188h"]
            case .minutes: samples = ["88m"]
            case .duration: samples = ["10080m"]
            case .watts: samples = ["+188.8W"]
            case .cycles: samples = ["88888"]
            default: samples = ["888"]
            }
        }
        return samples.map { measured($0, font: font) }.max() ?? 0
    }
}

private func measured(_ text: String, font: NSFont) -> CGFloat {
    ceil((text as NSString).size(withAttributes: [.font: font]).width)
}

/// Measuring and drawing use identical type, mark bounds and row spacing.
/// The rendered block uses the current strings, so alignment applies to both rows together.
@MainActor private struct IslandColumn {
    struct Row {
        let item: IslandContent
        let art: IslandWingArt
        let mark: CGSize
        let labelFont: NSFont?
        let valueWidth: CGFloat
    }

    let rows: [Row]
    let font: NSFont
    let stacked: Bool
    let gap: CGFloat
    let lineGap: CGFloat
    let rowHeight: CGFloat
    let valueWidth: CGFloat
    let markWidth: CGFloat
    let width: CGFloat

    init(_ items: [IslandContent], model: AppModel, plan: IslandGeometry, reserving: Bool) {
        let prefs = model.prefs
        let appearance = prefs.islandAppearance
        let paired = items.count > 1
        let stack = !paired && plan.notched
        let height = plan.compact.height
        let spacing = paired ? CGFloat(appearance.lineGap) : 0
        let available = paired ? (height - spacing) / 2 : height
        let markGap = CGFloat(prefs.islandSizing.markGap)
        let automatic: CGFloat = paired ? 10 : stack ? 9.5 : 11
        let type = appearance.readingFont(automatic, maxSize: min(12, floor(available / 1.2 * 2) / 2))
        let lineHeight = ceil(type.ascender - type.descender + type.leading)
        let entries = items.map { item -> Row in
            let art = IslandWingArt(item, prefs: prefs, readings: model.readings, history: model.history)
            let hasValue = reserving ? !item.iconOnly : art.value != nil
            let alone = !paired && !hasValue
            let limit = stack && hasValue ? max(1, available - lineHeight - markGap) : available
            var labelFont: NSFont?
            let size: CGSize
            // A missing runtime can temporarily replace hidden text with a power mark.
            // Reserve the configured reading so that change never moves a hit target.
            let hidden = reserving && !item.iconOnly && item.resolvedMark(in: prefs) == .hidden
            switch hidden ? IslandWingArt.Graphic.hidden : art.graphic {
            case .hidden:
                size = .zero
            case .symbol:
                let base: CGFloat = alone ? 15 : paired || stack ? 9 : 10
                let points = appearance.markSize(base, maxSize: limit)
                size = CGSize(width: ceil(points * 1.4), height: points)
            case .text(let label):
                let points = appearance.markSize(paired ? 8 : 9.5, maxSize: limit / 1.2)
                let face = NSFont.systemFont(ofSize: points, weight: appearance.fontWeight)
                labelFont = face
                size = CGSize(width: measured(label, font: face), height: limit)
            case .drawing(let image):
                let base: CGFloat = paired ? 12 : alone ? 20 : 18
                let points = appearance.markSize(base, maxSize: limit)
                size = CGSize(width: ceil(points * image.size.width / image.size.height), height: points)
            }
            let fit = item.followsSpeed && prefs.islandSizing.networkWidth == .fitted
            let value = reserving && hasValue && !fit ? item.reservation(font: type)
                : (art.value.map { measured($0, font: type) } ?? 0)
            return Row(item: item, art: art, mark: size, labelFont: labelFont, valueWidth: value)
        }
        let marks = entries.map(\.mark.width).max() ?? 0
        let values = entries.map(\.valueWidth).max() ?? 0
        rows = entries
        stacked = stack
        font = type
        lineGap = spacing
        let markHeight = entries.map(\.mark.height).max() ?? 0
        rowHeight = paired ? min(available, max(lineHeight, markHeight)) : available
        gap = marks > 0 && values > 0 ? markGap : 0
        markWidth = marks
        valueWidth = values
        width = stack ? max(marks, values) : marks + gap + values
    }
}

extension IslandGeometry {
    @MainActor func sizingReadings(_ model: AppModel, left: [IslandContent], right: [IslandContent]) -> Self {
        let sizing = model.prefs.islandSizing
        func desired(_ items: [IslandContent], target: Int?) -> CGFloat {
            guard !items.isEmpty else { return 0 }
            let column = IslandColumn(items, model: model, plan: self, reserving: true)
            let padding = CGFloat(sizing.padding) * 2
            let baseline: CGFloat = items.count > 1 ? 70 : notched ? 32 : 55
            let appearance = model.prefs.islandAppearance
            // Single compact readings historically fit the standard width by scaling.
            // Keep that width for automatic type, including when only alignment changes.
            let compactSingle = items.count == 1 && items[0].unit == .compact &&
                appearance.pointSize == nil && appearance.iconSize == nil &&
                sizing.padding == 4 && sizing.markGap == 3
            let measuredWidth = max(24, column.width + padding)
            let minimum = compactSingle && column.width * 0.8 <= baseline - padding
                ? min(baseline, measuredWidth) : measuredWidth
            if let target { return max(CGFloat(target), minimum) }
            if sizing.networkWidth == .fitted && items.contains(where: \.followsSpeed) { return minimum }
            return max(baseline, minimum)
        }
        return fittingWings(left: desired(left, target: sizing.leftWidth),
                            right: desired(right, target: sizing.rightWidth), equalWidth: sizing.equalWidth)
    }
}

/// The drawing window stays passive. Only the live, interactive rows have
/// separate native buttons. Previews and menu avoidance keep the spoken values.
struct IslandWings: View {
    let model: AppModel
    let left: [IslandContent]
    let right: [IslandContent]
    let geometry: IslandGeometry
    var hasNativeButtons = false

    var body: some View {
        HStack(spacing: 0) {
            side(left, width: geometry.left)
            if geometry.notched {
                Color.clear.frame(width: geometry.exclusion.width)
            } else {
                Capsule().fill(.white.opacity(0.65)).frame(width: 22, height: 3)
                    .frame(width: geometry.exclusion.width)
            }
            side(right, width: geometry.right)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, geometry.compactReach)
        .background(.black, in: IslandOutline(reach: geometry.compactReach, bottomRadius: 11))
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
        .accessibilityHidden(hasNativeButtons)
    }

    private func side(_ items: [IslandContent], width: CGFloat) -> some View {
        let appearance = model.prefs.islandAppearance
        let column = IslandColumn(items, model: model, plan: geometry, reserving: false)
        let available = width - min(width / 2, 2 * CGFloat(model.prefs.islandSizing.padding))
        let scale = min(1, available / max(1, column.width))
        return VStack(alignment: appearance.horizontalAlignment, spacing: column.lineGap) {
            ForEach(column.rows.indices, id: \.self) { index in
                reading(column.rows[index], in: column)
                    .frame(width: column.width, height: column.rowHeight, alignment: appearance.swiftAlignment)
                    .scaleEffect(scale)
                    .frame(width: column.width * scale)
            }
        }
        .frame(width: available, alignment: items.count == 1 && items[0].iconOnly ? .center : appearance.swiftAlignment)
        .frame(width: width, height: geometry.compact.height)
        .clipped()
    }

    private func reading(_ row: IslandColumn.Row, in column: IslandColumn) -> some View {
        Group {
            if let value = row.art.value {
                let number = Text(value).font(Font(column.font)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .frame(width: column.valueWidth, alignment: .trailing)
                if column.stacked {
                    VStack(spacing: column.gap) {
                        mark(row)
                        number
                    }
                } else {
                    HStack(spacing: column.gap) {
                        mark(row).frame(width: column.markWidth)
                        number
                    }
                }
            } else {
                mark(row)
            }
        }
        .foregroundStyle(row.item.plugin.tint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.art.accessibilityLabel)
        .accessibilityValue(row.art.accessibilityValue)
    }

    private func mark(_ row: IslandColumn.Row) -> some View {
        Group {
            switch row.art.graphic {
            case .symbol(let name):
                Image(systemName: name).resizable().scaledToFit()
                    .font(Font(model.prefs.islandAppearance.readingFont(10)))
            case .text(let text):
                Text(text).font(row.labelFont.map { Font($0) }).lineLimit(1).minimumScaleFactor(0.5)
            case .drawing(let image):
                Image(nsImage: image).renderingMode(.template).resizable().interpolation(.high).scaledToFit()
            case .hidden:
                EmptyView()
            }
        }
        .frame(width: row.mark.width, height: row.mark.height)
    }
}

@MainActor @Observable final class IslandPresentation {
    var geometry: IslandGeometry?
    var phase = IslandPhase.resting
    var left: [IslandContent] = []
    var right: [IslandContent] = []
    var savedThumbnail: CGImage?
    var savedID: UUID?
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
        case .notice, .screenshot: return plan.message
        }
    }

    func beginFileOffer() {
        // Replacing a short-lived notice must not leave its expiry attached to the drop.
        if !phase.isOpen {
            phase = .resting
            savedThumbnail = nil
            savedID = nil
        }
        dropActive = true
    }
    @ObservationIgnored var pinShelf: (() -> Void)?
    @ObservationIgnored var resizeShelf: (() -> Void)?
    @ObservationIgnored var trigger: (() -> Void)?
    @ObservationIgnored var dismiss: (() -> Void)?
    @ObservationIgnored var jump: ((PanelRoute) -> Void)?
    @ObservationIgnored private(set) var wingAnchor: CGRect?

    func openReading(_ id: PluginID, column: CGRect) {
        wingAnchor = column
        defer { wingAnchor = nil }
        jump?(.detail(id))
    }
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
                } else if state.phase == .screenshot {
                    Button { state.dismiss?() } label: {
                        HStack(spacing: 9) {
                            if let image = state.savedThumbnail, let id = state.savedID,
                               model.shelf.items.contains(where: { $0.id == id && $0.isPinned }) {
                                Image(decorative: image, scale: 1).resizable().scaledToFit()
                                    .frame(width: 36, height: 28).clipShape(RoundedRectangle(cornerRadius: 4))
                            } else {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint)
                            }
                            Text(L10n.text("Shelf.screenshot.saved")).font(.system(size: 13.5, weight: .medium))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.text("Shelf.screenshot.saved"))
                    .padding(.top, geometry.notched ? geometry.headerHeight : 0)
                    .padding(.bottom, 4)
                } else if case .notice(let info) = state.phase {
                    Button {
                        if case .cable = info, info.allowed(in: model.prefs) {
                            state.jump?(.detail(.cables))
                        } else { state.dismiss?() }
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: info.symbol)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(info == .copyFailed ? .orange : .mint)
                            if case .cable(let id) = info,
                               let port = model.cables.ports.first(where: { $0.id == id && $0.detected }),
                               let label = port.positionLabel(in: model.cables.ports, compact: true) {
                                Text(info.title + " · " + label)
                                    .font(.system(size: 13.5, weight: .medium)).monospacedDigit()
                                    .lineLimit(1).minimumScaleFactor(0.8)
                            } else {
                                Text(info.title).font(.system(size: 13.5, weight: .medium)).monospacedDigit()
                            }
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
            if model.prefs.action(.cables, at: .island) == .details {
                SmallIcon(PluginID.cables.title, PluginID.cables.symbol, size: 14) {
                    guard model.prefs.action(.cables, at: .island) == .details else { return }
                    state.jump?(.detail(.cables))
                }.help(PluginID.cables.title)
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
