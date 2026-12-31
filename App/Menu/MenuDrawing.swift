import AppKit
import BarSpaceCore

/// The status item and both previews use the same text, sizing and hit boxes.
/// Only missing runtime and explicitly fitted network rates can change column widths.
struct BarDrawing {
    let prefs: Preferences
    private(set) var readings: Readings
    private(set) var history: MenuHistory
    private let columns: [ColumnArt]
    let awakeState: AwakeController.State
    let geometry: MenuGeometry
    let community: [PluginReading]

    init(_ prefs: Preferences, _ readings: Readings, _ history: History, awakeState: AwakeController.State = .idle,
         community: [PluginReading] = []) {
        self.prefs = prefs
        self.awakeState = awakeState
        self.readings = readings
        self.community = community
        var models = prefs.menuColumns
        if !community.isEmpty {
            if models == [.fallback] { models.removeAll() }
            models += community.map { .community($0.id) }
        }
        let entries = models.map { ColumnArt($0, prefs, readings, community) }
        columns = entries
        self.history = MenuHistory(history, rows: entries.lazy.flatMap { $0.rows })
        let fallback = models == [.fallback]
        geometry = MenuGeometry(columns: models, widths: entries.map(\.width),
                                gap: CGFloat(prefs.gap), extra: fallback ? 0 : CGFloat(prefs.extraWidth),
                                edgeInset: fallback ? 0 : 1)
    }

    /// Return whether any pixels can change. Accessibility still reads the
    /// unrounded snapshot, including when compact text stays the same.
    @discardableResult
    mutating func refresh(_ readings: Readings, _ history: History) -> Bool {
        let runtimeChanged = (self.readings[.runtime] == nil) != (readings[.runtime] == nil)
        let fitted = prefs.networkWidth == .fitted
        let fitChanged = fitted && columns.contains { column in
            column.rows.contains { $0.id == .network && $0.textChanged(from: self.readings, to: readings) }
        }
        if runtimeChanged || fitChanged {
            self = BarDrawing(prefs, readings, history, awakeState: awakeState, community: community)
            return true
        }
        let changed = columns.contains { column in
            column.rows.contains { row in
                // The fitted-width pass already checked all network text when we reach here.
                row.changed(from: self.readings, self.history, to: readings, history,
                            checkText: !fitted || row.id != .network)
            }
        }
        self.readings = readings
        self.history.refresh(history)
        return changed
    }

    var description: String {
        lazy var itemSeparator = L10n.text("UI.accessibility.itemSeparator")
        let rowSeparator = L10n.text("UI.accessibility.rowSeparator")
        var text = ""
        var prefix = ""
        func startRow(_ title: String) {
            text += prefix
            text += title
            prefix = rowSeparator
        }
        for column in columns {
            for row in column.rows {
                startRow(row.id?.title ?? L10n.text("UI.overview.title"))
                for key in row.accessibleFields {
                    if key.isRuntime && readings[key] == nil { continue }
                    text += itemSeparator
                    text += key.title
                    text += " "
                    text += readings.menuAccessibilityValue(key)
                }
                if row.runtimeUnavailable { text += itemSeparator + L10n.text("UI.menu.noRuntime") }
                if row.id == .awake { text += itemSeparator + awakeState.label }
            }
        }
        for plugin in community {
            startRow(plugin.name)
            text += " "
            text += plugin.text
        }
        return text
    }

    func image(selected: PluginID? = nil, preview: Bool = false, zoom: CGFloat = 1) -> NSImage {
        let size = CGSize(width: geometry.size.width * zoom, height: geometry.size.height * zoom)
        let result = NSImage(size: size, flipped: true) { bounds in
            guard let gc = NSGraphicsContext.current?.cgContext else { return false }
            gc.saveGState()
            defer { gc.restoreGState() }
            gc.scaleBy(x: zoom, y: zoom)
            let ink = preview ? NSColor.white : NSColor.black
            for (value, cell) in zip(columns, geometry.cells) {
                // Local editing feedback belongs to the preview only. AppKit
                // provides the pressed material for the real status item.
                if preview, let selected, cell.column.members.contains(selected) {
                    let rect = cell.rect(of: selected)
                    let path = NSBezierPath(roundedRect: rect, xRadius: rect.height > 12 ? 5 : 3,
                                           yRadius: rect.height > 12 ? 5 : 3)
                    ink.withAlphaComponent(0.24).setFill()
                    path.fill()
                }
                if let text = value.text, let font = value.font {
                    let size = value.textSize
                    let area = cell.frame.insetBy(dx: 2, dy: 0)
                    let x = prefs.menuAppearance.alignment.origin(in: area, width: size.width)
                    text.draw(at: CGPoint(x: x, y: (area.midY - size.height / 2).halfPixel),
                              withAttributes: [.font: font, .foregroundColor: ink])
                }
                for (index, row) in value.rows.enumerated() {
                    let frame = row.combined
                        ? cell.frame.line(bottom: index == 1, gap: prefs.menuAppearance.lineGap)
                        : cell.frame
                    // Extra width surrounds a standalone mark equally, regardless of text alignment.
                    let alignment: ReadingAlignment = row.fields.isEmpty ? .center : prefs.menuAppearance.alignment
                    let x = alignment.origin(in: frame, width: row.width)
                    let rect = CGRect(x: x, y: frame.minY, width: row.width, height: frame.height)
                    row.paint(in: rect, ink: ink, readings: readings, history: history, awakeState: awakeState)
                }
            }
            return true
        }
        result.cacheMode = .always
        result.isTemplate = !preview
        result.accessibilityDescription = description
        return result
    }
}

/// Keep only the sparkline inputs. Holding the whole history here would
/// force a copy of every rolling series on the next sample.
struct MenuHistory {
    private(set) var table: [(field: Field, samples: [History.Sample])] = []

    fileprivate init(_ history: History, rows: some Sequence<StripRow>) {
        for row in rows where row.mark == .sparkline {
            let field = row.sparkField
            table.append((field, history[field]))
        }
    }

    mutating func refresh(_ history: History) {
        for i in table.indices {
            let field = table[i].field
            table[i].samples = history[field]
        }
    }

    subscript(_ field: Field) -> [History.Sample] {
        table.first { $0.field == field }?.samples ?? []
    }
}

private extension Field {
    var isRuntime: Bool { self == .hours || self == .minutes || self == .runtime || self == .duration }
}

private extension CGFloat {
    var halfPixel: CGFloat { (self * 2).rounded() / 2 }
}

private extension CGRect {
    // The gap belongs to the artwork only. The two hit regions still meet at midY.
    func line(bottom: Bool, gap: Int) -> CGRect {
        let h = (height - CGFloat(gap)) / 2
        return CGRect(x: minX, y: bottom ? maxY - h : minY, width: width, height: h)
    }
}

private extension ReadingAlignment {
    func origin(in rect: CGRect, width: CGFloat) -> CGFloat {
        switch self {
        case .leading: rect.minX
        case .center: (rect.midX - width / 2).halfPixel
        case .trailing: rect.maxX - width
        }
    }
}

private struct ColumnArt {
    let rows: [StripRow]
    let width: CGFloat
    private(set) var font: NSFont?
    private(set) var text: NSString?
    private(set) var textSize: CGSize = .zero
    init(_ column: MenuColumn, _ prefs: Preferences, _ readings: Readings, _ community: [PluginReading]) {
        switch column {
        case .single(let id): rows = [StripRow(id: id, prefs: prefs, combined: false, readings: readings)]
        case .pair(let pair): rows = pair.members.map { StripRow(id: $0, prefs: prefs, combined: true, readings: readings) }
        case .community(let id):
            rows = []
            let line = (community.first { $0.id == id }?.text ?? "") as NSString
            text = line
            let font = prefs.menuAppearance.readingFont(12)
            self.font = font
            textSize = line.size(withAttributes: [.font: font])
            width = ceil(textSize.width) + 4
            return
        case .fallback: rows = [StripRow(id: nil, prefs: prefs, combined: false, readings: readings)]
        }
        width = column == .fallback ? 21 : ceil(rows.map(\.width).max() ?? 17)
    }
}

/// AppKit can request the same menu artwork several times per frame. NSCache
/// synchronizes access across drawing callbacks. Keep immutable built-in text
/// metrics and configured symbols here, never third-party plugin output.
private final class StripResources: @unchecked Sendable {
    static let shared = StripResources()
    private let images = NSCache<NSString, NSImage>()
    private let labels = NSCache<NSArray, Label>()
    private init() {
        images.countLimit = 48
        labels.countLimit = 96
    }

    final class Label {
        let text: NSString
        let font: NSFont
        let width: CGFloat

        init(_ value: String, font: NSFont) {
            text = value as NSString
            self.font = font
            width = text.size(withAttributes: [.font: font]).width
        }
    }

    func label(_ value: String, font: NSFont) -> Label {
        // The descriptor includes the digit feature, design, weight and effective size.
        let key: NSArray = [font.fontDescriptor, value]
        if let cached = labels.object(forKey: key) { return cached }
        let result = Label(value, font: font)
        labels.setObject(result, forKey: key)
        return result
    }

    func icon(_ name: String, pointSize: CGFloat, ink: NSColor) -> NSImage? {
        let key = "\(name):\(pointSize):\(ink == .white)" as NSString
        if let existing = images.object(forKey: key) { return existing }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            .applying(.init(paletteColors: [ink]))
        guard let icon = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        images.setObject(icon, forKey: key)
        return icon
    }
}

private struct StripRow {
    let id: PluginID?
    let combined: Bool
    let mark: Mark
    let fields: [Field]
    let vertical: Bool
    let style: SingleStyle
    let unit: UnitStyle
    let markWidth: CGFloat
    let width: CGFloat
    let appearance: ReadingAppearance
    let font: NSFont
    let markFont: NSFont
    let fieldWidths: [CGFloat]
    let gap: CGFloat
    let runtimeUnavailable: Bool

    init(id: PluginID?, prefs: Preferences, combined: Bool, readings: Readings, markOnly: Mark? = nil) {
        self.id = id
        self.combined = combined
        gap = CGFloat(prefs.markGap)
        let plugin = id ?? .cpu
        var single = prefs.single(plugin)
        var missingRuntime = false
        if id == .battery && !combined && readings[.runtime] == nil {
            for part in [DialPosition.center, .top, .bottom] {
                if case .field(let key) = single.dial[part], key.isRuntime {
                    if !part.isText || !single.dial.hideText { missingRuntime = true }
                    single.dial[part] = .hidden
                }
            }
            if !single.dial.hasSymbol && single.dial.textFields.isEmpty { single.dial.center = .icon }
        }
        style = single
        unit = combined ? prefs.line(plugin).unit : single.unit
        if let markOnly {
            mark = markOnly
            fields = []
            vertical = false
        } else if id?.isMetric != true {
            mark = .icon
            fields = []
            vertical = false
        } else if combined {
            let row = prefs.line(plugin)
            missingRuntime = id == .battery && row.field.isRuntime && readings[row.field] == nil
            mark = missingRuntime && row.mark == .hidden ? .power : row.mark
            fields = missingRuntime ? [] : [row.field]
            vertical = false
        } else if id == .battery {
            mark = single.dial.hasSymbol ? .rings : .hidden
            fields = single.dial.textFields
            vertical = fields.count > 1
        } else {
            mark = single.mark
            fields = single.hideText ? [] : [single.first, single.second].compactMap { $0 }
            vertical = single.vertically && fields.count > 1
        }
        runtimeUnavailable = missingRuntime
        let appearance = markOnly == nil ? prefs.menuAppearance : prefs.islandAppearance
        self.appearance = appearance
        let small = combined || vertical
        let lineHeight = (22 - CGFloat(appearance.lineGap)) / 2
        let automatic: CGFloat = small ? 9.4 : (fields.count > 1 ? 11.3 : 12)
        let font = appearance.readingFont(automatic, maxSize: small ? lineHeight * 0.9 : 12)
        self.font = font
        markFont = mark == .label
            ? appearance.readingFont(combined ? 8 : 9.5, maxSize: combined ? lineHeight * 0.9 : 12)
            : font
        // IslandWingArt supplies a 20 pt source graphic. Its host owns the final size.
        markWidth = switch mark {
        case .icon, .battery, .power: appearance.markSize(combined ? 11 : 16, maxSize: combined ? lineHeight : 20)
        case .label: Self.width(of: Self.abbreviation(plugin), font: markFont)
        case .sparkline: combined ? 21 : 28
        case .rings: markOnly == nil ? appearance.markSize(20) : 20
        case .arrows, .words, .hidden: 0
        }
        var widths: [CGFloat] = []
        for field in fields {
            let fit = prefs.networkWidth == .fitted && id == .network && field.isSpeed
            let v = fit ? readings.string(field, mode: unit == .compact ? .compact : .full)
                        : Self.placeholder(field, compact: unit == .compact)
            let prefix = Self.direction(field, mark)
            widths.append(Self.width(of: prefix + v, font: font) + (prefix.isEmpty ? 0 : gap))
        }
        fieldWidths = widths
        let fieldSpace = vertical ? (widths.max() ?? 0) :
            widths.reduce(0, +) + CGFloat(max(0, widths.count - 1)) * 4
        width = markWidth + (markWidth > 0 && !fields.isEmpty ? gap : 0) + fieldSpace
    }

    var sparkField: Field {
        id == .cpu ? .cpuLoad : id == .disk ? .diskRead : .memoryLoad
    }

    var accessibleFields: [Field] {
        // A row has at most two text fields and three dial parts. Keep first occurrence order.
        var keys: [Field] = []
        func include(_ key: Field) {
            if !keys.contains(key) { keys.append(key) }
        }
        for field in fields { include(field) }
        if mark == .sparkline { include(sparkField) }
        if mark == .power { include(.supply) }
        if mark == .rings {
            for part in [style.dial.outer, style.dial.inner, style.dial.center] {
                if case .field(let key) = part { include(key) }
                if part == .icon && id == .battery { include(.supply) }
            }
        }
        return keys
    }

    private static func width(of text: String, font: NSFont) -> CGFloat {
        ceil(StripResources.shared.label(text, font: font).width)
    }

    private static func placeholder(_ key: Field, compact: Bool) -> String {
        if key.isPercentage { return "100%" }
        if key.isSpeed { return compact ? "888M" : "88.8 MB/s" }
        switch key {
        case .batteryTemperature, .cpuTemperature: return "100°"
        case .memoryPressure, .supply: return MemoryPressure.normal.title
        case .hours: return "88h"
        case .minutes: return "88m"
        case .runtime: return "88h88m"
        case .duration: return "888m"
        case .watts: return "+88.8W"
        case .cycles: return "8888"
        default: return compact ? "888M" : "88.8 GB"
        }
    }
    fileprivate static func direction(_ field: Field, _ mark: Mark) -> String {
        if let arrow = field.direction {
            if mark == .arrows { return arrow }
            if mark == .words { return arrow == "↑" ? L10n.text("UI.menu.upload") : L10n.text("UI.menu.download") }
        }
        if field == .diskRead { return "R" }
        if field == .diskWrite { return "W" }
        return ""
    }
    fileprivate static func abbreviation(_ id: PluginID) -> String {
        switch id {
        case .cpu: "CPU"
        case .memory: "MEM"
        case .disk: "SSD"
        case .battery: "BAT"
        case .network: "NET"
        default: id.title
        }
    }

    private var format: ValueFormat { unit == .compact ? .compact : .full }

    func textChanged(from old: Readings, to new: Readings) -> Bool {
        fields.contains { key in
            if key == .supply { return old.menuSupply != new.menuSupply }
            return old[key] != new[key] && old.string(key, mode: format) != new.string(key, mode: format)
        }
    }

    func changed(from old: Readings, _ past: MenuHistory, to new: Readings, _ recent: History,
                 checkText: Bool) -> Bool {
        if checkText && textChanged(from: old, to: new) { return true }
        switch mark {
        case .power: return old.menuSupply != new.menuSupply
        case .sparkline: return sparkChanged(from: past, to: recent)
        case .rings:
            func fractionChanged(_ part: DialPart) -> Bool {
                guard case .field(let field) = part else { return false }
                return old.fraction(field) != new.fraction(field)
            }
            if fractionChanged(style.dial.outer) || fractionChanged(style.dial.inner) { return true }
            switch style.dial.center {
            case .field(let field): return old.string(field, mode: .dial) != new.string(field, mode: .dial)
            case .icon: return id == .battery && old.menuSupply != new.menuSupply
            case .hidden: return false
            }
        default: return false
        }
    }

    func symbol(_ readings: Readings, awakeState: AwakeController.State = .idle) -> String {
        if mark == .power { return readings.menuSupply.symbol }
        return id == .awake ? awakeState.symbol : (id?.symbol ?? "rectangle.grid.1x2")
    }

    func paint(in frame: CGRect, ink: NSColor, readings: Readings, history: MenuHistory, awakeState: AwakeController.State) {
        let markFrame = CGRect(x: frame.minX, y: frame.minY, width: markWidth, height: frame.height)
        if markWidth > 0 {
            switch mark {
            case .icon, .power, .battery:
                let s = symbol(readings, awakeState: awakeState)
                let h = combined ? min(markWidth, markFrame.height - 1.2) : min(markWidth + 1, 20)
                Self.icon(s, in: markFrame.insetBy(dx: 0, dy: (markFrame.height - h) / 2), ink: ink)
            case .label:
                Self.text(Self.abbreviation(id ?? .cpu), frame: markFrame, font: markFont, ink: ink)
            case .sparkline: spark(in: markFrame, ink: ink, history: history)
            case .rings: dial(in: markFrame, ink: ink, readings: readings)
            default: break
            }
        }
        var x = frame.minX + markWidth + (markWidth > 0 ? gap : 0)
        let labels = fields.map { readings.string($0, mode: format) }
        let sharedTextWidth = vertical && id == .network ? labels.map {
            Self.width(of: $0, font: font)
        }.max() : nil
        for (index, field) in fields.enumerated() {
            let line = vertical ? frame.line(bottom: index == 1, gap: appearance.lineGap) : frame
            let height = line.height
            let y = line.minY
            let area = CGRect(x: x, y: y, width: vertical ? frame.maxX - x : fieldWidths[index], height: height)
            let text = labels[index]
            let prefix = Self.direction(field, mark)
            if prefix.isEmpty {
                Self.text(text, frame: area, font: font, ink: ink, alignment: appearance.alignment)
            } else {
                let prefixWidth = Self.width(of: prefix, font: font)
                let available = max(0, area.width - prefixWidth - gap)
                let textWidth = min(available, sharedTextWidth ?? Self.width(of: text, font: font))
                let start = appearance.alignment.origin(in: area, width: prefixWidth + gap + textWidth)
                Self.text(prefix, frame: CGRect(x: start, y: y, width: prefixWidth, height: height),
                          font: font, ink: ink)
                Self.text(text, frame: CGRect(x: start + prefixWidth + gap, y: y, width: textWidth, height: height),
                          font: font, ink: ink, alignment: appearance.alignment == .leading ? .leading : .trailing)
            }
            if !vertical { x += area.width + 4 }
        }
    }

    private static func text(_ text: String, frame: CGRect, font: NSFont, ink: NSColor,
                             alignment: ReadingAlignment = .center) {
        guard frame.width > 0 else { return }
        let label = StripResources.shared.label(text, font: font)
        // Scale the measured glyph run as a whole, even for long localized supply labels.
        let scale = min(1, frame.width / max(1, label.width))
        let x = alignment.origin(in: frame, width: label.width * scale)
        let y = (frame.midY - (label.font.ascender - label.font.descender) * scale / 2).halfPixel
        guard let gc = NSGraphicsContext.current?.cgContext else { return }
        gc.saveGState()
        gc.translateBy(x: x, y: y)
        gc.scaleBy(x: scale, y: scale)
        label.text.draw(at: .zero, withAttributes: [.font: label.font, .foregroundColor: ink])
        gc.restoreGState()
    }

    private static func icon(_ name: String, in rect: CGRect, ink: NSColor) {
        guard let icon = StripResources.shared.icon(name, pointSize: min(15, rect.height), ink: ink),
              icon.size.width > 0 && icon.size.height > 0 else { return }
        let scale = min(rect.width / icon.size.width, rect.height / icon.size.height)
        let size = CGSize(width: icon.size.width * scale, height: icon.size.height * scale)
        let dest = CGRect(x: (rect.midX - size.width / 2).halfPixel, y: (rect.midY - size.height / 2).halfPixel,
                          width: size.width, height: size.height)
        icon.draw(in: dest, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private func dial(in rect: CGRect, ink: NSColor, readings: Readings) {
        guard let gc = NSGraphicsContext.current?.cgContext else { return }
        gc.saveGState()
        defer { gc.restoreGState() }
        gc.translateBy(x: rect.midX, y: rect.midY)
        let scale = min(rect.width, rect.height) / 20
        gc.scaleBy(x: scale, y: scale)
        let center = NSPoint.zero
        let model = style.dial
        let nested = model.outer != .hidden && model.inner != .hidden
        for pos: DialPosition in [.outer, .inner] {
            guard case .field(let key) = model[pos] else { continue }
            let inner = pos == .inner && nested
            let radius: CGFloat = inner ? 6.7 : 9.1
            let ring = NSBezierPath(ovalIn: CGRect(x: center.x - radius, y: center.y - radius,
                                                   width: radius * 2, height: radius * 2))
            ring.lineWidth = inner ? 1.2 : 1.65
            ink.withAlphaComponent(0.25).setStroke()
            ring.stroke()
            guard let fraction = readings.fraction(key), fraction > 0 else { continue }
            let front = NSBezierPath()
            front.appendArc(withCenter: center, radius: radius, startAngle: -90,
                            endAngle: -90 + 360 * fraction, clockwise: false)
            front.lineWidth = ring.lineWidth
            front.lineCapStyle = .round
            ink.setStroke()
            front.stroke()
        }
        let inside = nested ? 10.6 : (model.outer == .hidden && model.inner == .hidden ? 19 : 14)
        let frame = CGRect(x: center.x - inside / 2, y: center.y - inside / 2, width: inside, height: inside)
        switch model.center {
        case .hidden: break
        case .field(let key): Self.text(readings.string(key, mode: .dial), frame: frame,
                                         font: appearance.readingFont(11, maxSize: min(11, inside * 0.76)), ink: ink)
        case .icon: Self.icon(id == .battery ? readings.menuSupply.symbol : id?.symbol ?? "cpu",
                              in: frame.insetBy(dx: 0.4, dy: 0.4), ink: ink)
        }
    }

    private func sparkSamples(_ samples: [History.Sample]) -> ArraySlice<History.Sample> {
        let entries = samples.suffix(22)
        guard let latest = entries.last, let prior = entries.dropLast().last, latest.connects(to: prior) else {
            return []
        }
        return entries
    }

    // Slots are spaced by index. Time only changes the image when it changes
    // a connection. Still compare every displayed value, including gaps.
    private func sparkChanged(from past: MenuHistory, to recent: History) -> Bool {
        let a = sparkSamples(past[sparkField]), b = sparkSamples(recent[sparkField])
        guard a.count == b.count else { return true }
        for (i, j) in zip(a.indices, b.indices) {
            if a[i].value != b[j].value { return true }
            if i > a.startIndex, a[i].connects(to: a[i - 1]) != b[j].connects(to: b[j - 1]) { return true }
        }
        return false
    }

    private func spark(in rect: CGRect, ink: NSColor, history: MenuHistory) {
        let field = sparkField
        let entries = sparkSamples(history[sparkField])
        let area = rect.insetBy(dx: 0.5, dy: combined ? 1.25 : 3.5)
        guard !entries.isEmpty else {
            Self.text("—", frame: rect, font: appearance.readingFont(9, maxSize: rect.height * 0.9), ink: ink)
            return
        }
        let maxValue = field.isPercentage ? 100 : max(1, entries.compactMap(\.value).max() ?? 1)
        let path = NSBezierPath()
        var previous: History.Sample?
        for (i, sample) in entries.enumerated() {
            guard let value = sample.value else { previous = nil; continue }
            let point = CGPoint(x: area.minX + area.width * CGFloat(i + 22 - entries.count) / 21,
                                y: area.maxY - area.height * min(1, max(0, value / maxValue)))
            if let previous, sample.connects(to: previous) { path.line(to: point) }
            else { path.move(to: point) }
            previous = sample
        }
        path.lineWidth = 1.15
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        ink.setStroke()
        path.stroke()
    }
}

/// The wings own their text and spacing. Render only the chosen mark from
/// the menu row, including its runtime filtering and actual single-item dial.
struct IslandWingArt {
    enum Graphic {
        case symbol(String), text(String), drawing(NSImage), hidden
    }

    let graphic: Graphic
    let value: String?
    let accessibilityLabel: String
    let accessibilityValue: String

    init(_ item: IslandContent, prefs: Preferences, readings: Readings, history: @autoclosure () -> History) {
        let id = item.plugin
        let key = item.field
        let missing = key.isRuntime && readings[key] == nil
        let showValue = !item.iconOnly && !missing
        var mark = item.resolvedMark(in: prefs)
        if !showValue && mark == .hidden { mark = LineStyle(id: id).mark }
        let row = StripRow(id: id, prefs: prefs, combined: false, readings: readings, markOnly: mark)
        if showValue {
            let text = readings.string(key, mode: item.unit == .compact ? .compact : .full)
            let prefix = id == .disk ? StripRow.direction(key, mark) : ""
            value = prefix.isEmpty ? text : prefix + " " + text
        } else {
            value = nil
        }

        var spoken = row.accessibleFields
        switch mark {
        case .hidden:
            graphic = .hidden
        case .rings where !row.style.dial.hasSymbol:
            // A text-only battery dial provides no mark. Avoid an empty wing.
            if showValue {
                graphic = .hidden
            } else {
                graphic = .symbol(readings.menuSupply.symbol)
                spoken.append(.supply)
            }
        case .icon, .power, .battery:
            graphic = .symbol(row.symbol(readings))
        case .arrows:
            graphic = .symbol(key.direction == "↑" ? "arrow.up" : "arrow.down")
        case .words:
            graphic = .text(StripRow.direction(key, mark))
        case .label:
            graphic = .text(StripRow.abbreviation(id))
        case .rings, .sparkline:
            let past = MenuHistory(mark == .sparkline ? history() : History(), rows: [row])
            let size = CGSize(width: row.markWidth, height: 20)
            let image = NSImage(size: size, flipped: true) { bounds in
                row.paint(in: bounds, ink: .white, readings: readings, history: past, awakeState: .idle)
                return true
            }
            image.isTemplate = true
            graphic = .drawing(image)
        }

        let primary = item.iconOnly ? spoken.first ?? key : key
        accessibilityLabel = L10n.format("UI.island.metric", id.title, primary.title)
        var parts = [primary.isRuntime && readings[primary] == nil
            ? L10n.text("UI.menu.noRuntime") : readings.menuAccessibilityValue(primary)]
        for field in spoken where field != primary {
            parts.append(field.title + " " + readings.menuAccessibilityValue(field))
        }
        accessibilityValue = parts.joined(separator: L10n.text("UI.accessibility.itemSeparator"))
    }
}
