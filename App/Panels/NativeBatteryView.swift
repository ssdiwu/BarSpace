import AppKit
import BarSpaceCore

/// The fixed controls, moving history and pointer feedback have independent
/// backing stores. A mouse move never rebuilds the controls or the trace.
@available(macOS 26, *) @MainActor final class NativeBatteryView: NSView {
    var renderFailed: (() -> Void)?
    private var keyboardFocus = false
    private let highlight = CALayer()
    private let cursorRule = CALayer()
    private let cursorDot = CALayer()
    private let legend = CALayer()
    private var noteHeight: CGFloat { hint == nil ? 0 : 27 }
    private var pointerDirty = false
    private var sampleDirty = true

    private enum Control: Hashable {
        case back, settings, close, limit, jump
        case tool(PluginID)
        case gear
    }
    private struct Item: Equatable {
        let frame: CGRect
        var label: String
        var control: Control?
        var value: String?
        var help: String?
        var symbol: String?
        var size: CGFloat = 13
        var color: NSColor = .labelColor
    }
    private let model: AppModel
    // Fixed header, three primary values and four metrics precede the
    // charge control and chart. Keep the dynamic fields out of the static key.
    private enum Row {
        static let input = 6
        static let watts = 7
        static let limit = 11
        static let powerSummary = 12
    }
    private var items = [Item]()
    private var nodes = [Node]()
    private var samples = [History.Sample]()
    private var axis: PowerAxis?
    private var cursor: History.Sample?
    private var draft = ChargeDraft()
    private var hover: Control?
    private var down: Control?
    private var focus: Control?
    private var pointer: CGPoint?
    private var plotTracking: NSTrackingArea?
    private var controlTracking = [Control: NSTrackingArea]()
    private var inputHelp: String?
    private var inputTag: NSView.ToolTipTag?
    private var titleTips: [NSView.ToolTipTag: String] = [:]
    private var progress: NSProgressIndicator?
    private var hint: String?
    private var estimate = ""
    private var load = ""
    private let slider = CGRect(x: 18, y: 205, width: 364, height: 30)
    private var plot: CGRect { CGRect(x: 18, y: 303.5 + noteHeight, width: 364, height: 122) }
    private var left: CGFloat { plot.minX + PowerAxis.leading }
    private var right: CGFloat { plot.maxX - PowerAxis.trailing }
    private var state: ChargeLimitState { model.readings.battery.charge }
    private var adjustable: Bool {
        guard let value = state.value else { return false }
        return state.writable && state.supported.count > 1 && state.supported.contains(value)
    }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(model: AppModel) {
        self.model = model
        super.init(frame: CGRect(x: 0, y: 0, width: 400, height: 538))
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(PluginID.battery.title)
        highlight.cornerRadius = 6
        cursorDot.cornerRadius = 3.5
        cursorDot.borderWidth = 1
    }
    required init?(coder: NSCoder) { nil }

    // Keep the existing flexible layout for missing data, read-only limits,
    // transaction feedback and text that cannot fit the compact controls.
    func refresh() -> Bool {
        let r = model.readings
        let b = r.battery
        if draft.active
            && (!b.present || model.busyCharging || !adjustable || state.value != draft.original
                || state.supported != draft.options)
        {
            draft.cancel()
            down = nil
        }
        guard b.present, adjustable, state.supported.count <= 11, model.chargeError == nil,
            r.unavailable[.battery] == nil
        else { return false }
        hint = model.busyCharging ? nil : b.explanation(watts: r[.watts])
        if let hint, width(hint, 11.5) > 345 { return false }
        let desired = NSSize(width: 400, height: 538 + noteHeight)
        samples = model.history[.watts]
        axis = PowerAxis(samples)
        items.removeAll(keepingCapacity: true)
        let title = PluginID.battery.title
        items.append(
            Item(
                frame: CGRect(x: 11, y: 11.5, width: 25, height: 25), label: L10n.text("UI.panel.back"), control: .back,
                symbol: "chevron.left"))
        items.append(Item(frame: CGRect(x: 73, y: 11, width: 225, height: 26), label: title))
        items.append(
            Item(
                frame: CGRect(x: 332, y: 11.5, width: 25, height: 25),
                label: L10n.format("UI.panel.pluginSettings", title), control: .settings, symbol: "slider.horizontal.3")
        )
        items.append(
            Item(
                frame: CGRect(x: 364, y: 11.5, width: 25, height: 25), label: L10n.text("UI.panel.close"),
                control: .close, symbol: "xmark", size: 11))
        func metric(_ i: Int, _ label: String, _ value: String, _ size: CGFloat, _ help: String? = nil) {
            let frame = CGRect(x: 18 + CGFloat(i) * 122.667, y: 51, width: 118.667, height: 44)
            items.append(
                Item(
                    frame: frame, label: label, value: value, help: help, size: size,
                    color: i == 0 ? .systemGreen : .labelColor))
        }
        metric(0, L10n.text("UI.battery.level"), r.string(.level), 22)
        metric(1, L10n.text("UI.battery.supply"), r.string(.supply), 15)
        let input = PowerInputDisplay(b)
        if let input {
            metric(2, input.label, input.value, 17, input.help)
        } else if b.state == .charging, let m = BatteryInfo.validDuration(b.minutesToFull) {
            metric(2, L10n.text("UI.battery.timeToFull"), Format.duration(m, compact: true), 18)
        } else if b.plugged == true, let n = state.value {
            metric(2, L10n.text("UI.battery.systemLimit"), n == 100 ? L10n.text("UI.charge.unlimited") : "\(n)%", 16)
        } else {
            metric(
                2, L10n.text("UI.battery.timeLeft"),
                r[.runtime] == nil ? L10n.text("UI.battery.noEstimate") : r.string(.runtime, mode: .compact), 18)
        }
        if titleTips.isEmpty {
            for item in items where item.control != nil {
                let tag = addToolTip(item.frame, owner: self, userData: nil)
                titleTips[tag] = item.label
            }
        }
        if inputHelp != input?.help {
            inputHelp = input?.help
            if let inputTag { removeToolTip(inputTag) }
            inputTag = inputHelp.map { _ in addToolTip(items[Row.input].frame, owner: self, userData: nil) }
        }
        for (i, field) in [Field.watts, .batteryTemperature, .health, .cycles].enumerated() {
            let label =
                field == .watts
                ? L10n.text("UI.battery.power")
                : field == .batteryTemperature ? L10n.text("UI.battery.temperature") : field.title
            items.append(
                Item(
                    frame: CGRect(x: 23 + CGFloat(i) * 88.75, y: 120, width: 87.75, height: 34), label: label,
                    value: r.string(field), size: 13.5))
        }
        items.append(
            Item(
                frame: slider, label: L10n.text("UI.charge.systemLimit"),
                control: .limit,
                value: (draft.value ?? state.value).map { "\($0)%" } ?? L10n.text("UI.charge.unreadable"),
                help: model.busyCharging ? L10n.text("UI.charge.confirming") : nil))
        estimate = ""
        if b.state == .charging, input != nil, let m = BatteryInfo.validDuration(b.minutesToFull) {
            estimate = L10n.format("UI.battery.fullEstimate", Format.duration(m, compact: true))
        }
        load = b.loadWatts.map { L10n.format("UI.battery.systemWatts", $0) } ?? ""
        items.append(
            Item(
                frame: CGRect(x: 18, y: 260 + noteHeight, width: 364, height: 18),
                label: [L10n.text("UI.battery.power"), estimate, load].filter { !$0.isEmpty }.joined(separator: " ")))
        items.append(Item(frame: plot, label: L10n.text("UI.trend.label")))
        items.append(
            Item(
                frame: CGRect(x: 18, y: 456.5 + noteHeight, width: 364, height: 28),
                label: L10n.text("UI.battery.settings"), control: .jump, symbol: "arrow.up.forward.square"))
        if let hint { items.append(Item(frame: CGRect(x: 18, y: 248, width: 364, height: 15), label: hint)) }
        let settings = L10n.text("UI.panel.settings")
        let gearWidth = max(62, width(settings, 12) + 34)
        let tools = model.prefs.tools(at: .shortcuts).filter { $0 != .battery }
        var x: CGFloat = 10
        for (i, id) in tools.enumerated() {
            let label = id == .awake ? L10n.text("Awake.short") : id == .shelf ? L10n.text("Shelf.short") : id.title
            let ideal = width(label, 12) + 32
            let w = min(ideal, (390 - gearWidth - x) / CGFloat(tools.count - i) - 5)
            guard w >= ideal * 0.85 else { return false }
            items.append(
                Item(
                    frame: CGRect(x: x, y: 506 + noteHeight, width: w, height: 25), label: label, control: .tool(id),
                    symbol: id == .awake ? model.awake.state.symbol : id.symbol, size: 12,
                    color: id == .awake && model.awake.running ? .controlAccentColor : .secondaryLabelColor))
            x += w + 5
        }
        items.append(
            Item(
                frame: CGRect(x: 390 - gearWidth, y: 506 + noteHeight, width: gearWidth, height: 25), label: settings,
                control: .gear, help: model.updates.availableVersion == nil ? nil : model.updates.actionTitle,
                symbol: "gearshape", size: 12, color: .secondaryLabelColor))
        if model.busyCharging {
            if progress == nil {
                let indicator = NSProgressIndicator()
                indicator.style = .spinning
                indicator.controlSize = .mini
                indicator.isDisplayedWhenStopped = false
                addSubview(indicator)
                indicator.startAnimation(nil)
                progress = indicator
            }
        } else if let progress {
            progress.stopAnimation(nil)
            progress.removeFromSuperview()
            self.progress = nil
        }
        // Entry is the last position reported inside a stationary button.
        // Recheck it in the old coordinate space only when that button moves.
        if let hover, let old = controlTracking[hover], let window,
            old.rect != items.first(where: { $0.control == hover })?.frame
        {
            pointer = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        }
        if frame.size != desired { setFrameSize(desired) }
        syncTracking()
        if let focus, !controls.contains(focus) { self.focus = nil }
        // A stationary pointer can select a different point as history
        // advances. This refresh already draws the new selection below.
        updatePointer(pointer, requestDisplay: false)
        if !nodes.isEmpty { updateNodes() }
        sampleDirty = true
        pointerDirty = true
        // After the first display we own the bitmaps. Requesting another
        // AppKit display pass on every tick also schedules a delayed wake.
        if window != nil, previous != nil, let layer {
            effectiveAppearance.performAsCurrentDrawingAppearance { render(into: layer) }
        } else {
            needsDisplay = true
        }
        return true
    }

    @objc func view(
        _ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?
    ) -> String {
        if tag == inputTag { return inputHelp ?? "" }
        return titleTips[tag] ?? ""
    }

    // Resolve colors at draw time so geometry can be reused across destinations.
    private struct RunKey: Hashable {
        let text: String
        let font: NSFont
    }
    private struct Run {
        let line: CTLine
        let width: CGFloat
    }
    private var runs = [RunKey: Run]()
    private func run(_ s: String, font: NSFont) -> Run {
        let key = RunKey(text: s, font: font)
        if let cached = runs[key] { return cached }
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: s, attributes: [
                .font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
            ]))
        let measured = Run(line: line, width: CTLineGetTypographicBounds(line, nil, nil, nil))
        if runs.count >= 64 { runs.removeAll(keepingCapacity: true) }
        runs[key] = measured
        return measured
    }
    private func width(_ s: String, _ size: CGFloat) -> CGFloat {
        s.isEmpty ? 0 : ceil(run(s, font: font(size, .regular)).width)
    }

    private struct FontKey: Hashable {
        let size: CGFloat
        let weight: CGFloat
        let rounded, digits: Bool
    }
    private var fonts = [FontKey: NSFont]()
    private func font(
        _ size: CGFloat, _ weight: NSFont.Weight, rounded: Bool = false, digits: Bool = false
    ) -> NSFont {
        let key = FontKey(size: size, weight: weight.rawValue, rounded: rounded, digits: digits)
        var font: NSFont
        if let cached = fonts[key] {
            font = cached
        } else {
            font =
                rounded || digits
                ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
                : NSFont.systemFont(ofSize: size, weight: weight)
            if rounded, let d = font.fontDescriptor.withDesign(.rounded) {
                font = NSFont(descriptor: d, size: size) ?? font
            }
            fonts[key] = font
        }
        return font
    }

    private func text(
        _ s: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ size: CGFloat, _ color: NSColor = .labelColor,
        _ weight: NSFont.Weight = .regular, _ align: NSTextAlignment = .center, rounded: Bool = false,
        digits: Bool = false
    ) {
        guard w > 0, !s.isEmpty, let c = NSGraphicsContext.current?.cgContext else { return }
        var font = font(size, weight, rounded: rounded, digits: digits)
        var row = run(s, font: font)
        if row.width > w {
            font = NSFont(descriptor: font.fontDescriptor, size: max(size * 0.62, size * w / row.width)) ?? font
            row = run(s, font: font)
        }
        if row.width > w {
            let ellipsis = run("…", font: font)
            guard let shortened = CTLineCreateTruncatedLine(row.line, w, .end, ellipsis.line) else { return }
            row = Run(line: shortened, width: CTLineGetTypographicBounds(shortened, nil, nil, nil))
        }
        let width = row.width
        let dx = align == .left ? 0 : (align == .right ? 1 : 0.5) * max(0, w - width)
        c.saveGState()
        c.translateBy(x: x + dx, y: y + (font.ascender + font.descender) / 2)
        c.scaleBy(x: 1, y: -1)
        c.textMatrix = .identity
        c.textPosition = .zero
        c.setFillColor(color.cgColor)
        CTLineDraw(row.line, c)
        c.restoreGState()
    }

    // Store the mask, never the tint. Multiple states of the same control
    // can use the same symbol until the backing or appearance changes.
    private struct Symbol: Hashable {
        let name: String
        let size: CGFloat
    }
    private var masks = [Symbol: (image: CGImage, size: CGSize)]()
    private func icon(_ name: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: NSColor) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let key = Symbol(name: name, size: size)
        if masks[key] == nil {
            autoreleasepool {
                let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
                guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                    .withSymbolConfiguration(config) else {
                    renderFailed?()
                    return
                }
                let s = image.size
                var rect = CGRect(x: x - s.width / 2, y: y - s.height / 2, width: s.width, height: s.height)
                guard let bitmap = image.cgImage(forProposedRect: &rect, context: NSGraphicsContext.current, hints: nil)
                else {
                    renderFailed?()
                    return
                }
                masks[key] = (bitmap, s)
            }
        }
        guard let mask = masks[key] else { return }
        c.saveGState()
        c.translateBy(x: x - mask.size.width / 2, y: y + mask.size.height / 2)
        c.scaleBy(x: 1, y: -1)
        let area = CGRect(origin: .zero, size: mask.size)
        c.clip(to: area, mask: mask.image)
        c.setFillColor(color.cgColor)
        c.fill(area)
        c.restoreGState()
    }

    private func pill(_ rect: CGRect, _ radius: CGFloat, _ color: NSColor) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.setFillColor(color.cgColor)
        c.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        c.fillPath()
    }

    // MARK: - Backing stores
    private struct Mode: Equatable {
        let list: [Item]
        let charge: ChargeLimitState
        let draft: ChargeDraft
        let limit: Double?
        let busy: Bool
        let tint: NSAppearance
        let backing: CGFloat
        let space: NSColorSpace?
        let focused: Bool
        let control: Control?
    }
    private var previous: Mode?
    private let lower = CALayer()
    private let transient = CALayer()
    private var baseOnly = false
    override var wantsUpdateLayer: Bool { true }

    func invalidateAppearance() {
        // Resolve fonts again, but keep bounded, uncolored runs. A different
        // font descriptor cannot hit an old run because the font is in the key.
        masks.removeAll()
        fonts.removeAll()
        invalidateImages()
    }
    private func invalidateImages() {
        previous = nil
        times.removeAll()
        powers.removeAll()
        recent.removeAll()
        sampleDirty = true
        pointerDirty = true
        needsDisplay = true
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // Text runs take their fill from the drawing context. A theme switch
        // keeps their metrics while symbols and colored images are rebuilt.
        masks.removeAll()
        invalidateImages()
    }

    private var colorObservation: NSKeyValueObservation?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        colorObservation = window?.observe(\.colorSpace) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.alignBacking() }
        }
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        alignBacking()
    }

    // Repaint all stores in the new destination space together, before
    // Core Animation converts and retains the old images at transaction commit.
    private func alignBacking() {
        guard let window, let layer, let previous else { return }
        guard previous.backing != window.backingScaleFactor || previous.space != window.colorSpace else { return }
        if previous.backing != window.backingScaleFactor { invalidateAppearance() }
        else { invalidateImages() }
        effectiveAppearance.performAsCurrentDrawingAppearance { render(into: layer) }
    }
    // Dispose of each temporary bitmap context before allocating the next.
    // The immutable image remains attached to its layer.
    private func raster(_ rect: CGRect, _ paint: (CGContext) -> Void) -> CGImage? {
        autoreleasepool {
            let scale = window?.backingScaleFactor ?? 2
            let rgb = window?.colorSpace?.cgColorSpace
            guard let color = (rgb?.model == .rgb ? rgb : nil) ?? CGColorSpace(name: CGColorSpace.sRGB),
                let target = CGContext(
                    data: nil, width: Int(ceil(rect.width * scale)), height: Int(ceil(rect.height * scale)),
                    bitsPerComponent: 8, bytesPerRow: 0, space: color,
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
            else { return nil }
            target.translateBy(x: -rect.minX * scale, y: rect.maxY * scale)
            target.scaleBy(x: scale, y: -scale)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: target, flipped: true)
            effectiveAppearance.performAsCurrentDrawingAppearance { paint(target) }
            NSGraphicsContext.restoreGraphicsState()
            return target.makeImage()
        }
    }
    override func updateLayer() {
        guard let layer else { return }
        render(into: layer)
    }

    private func render(into layer: CALayer) {
        guard !items.isEmpty else { return }
        let scale = window?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if transient.superlayer == nil {
            layer.insertSublayer(lower, at: 0)
            for part in [transient, highlight, legend, cursorRule, cursorDot] { layer.addSublayer(part) }
            // The view is flipped. Keep the header aligned to its minimum Y.
            layer.contentsGravity = .bottom
        }
        if pointerDirty {
            updateLegend(scale: scale)
            pointerDirty = false
        }
        guard
            sampleDirty || previous == nil || draft != previous?.draft
                || previous?.focused
                    != (keyboardFocus && window?.firstResponder === self && window?.isKeyWindow == true)
                || (keyboardFocus && focus != previous?.control)
        else { return }
        var key = items
        key[Row.watts].value = nil
        key[Row.powerSummary].label = ""
        let mode = Mode(
            list: key, charge: state, draft: draft, limit: axis?.limit, busy: model.busyCharging,
            tint: effectiveAppearance, backing: scale, space: window?.colorSpace,
            focused: keyboardFocus && window?.firstResponder === self && window?.isKeyWindow == true,
            control: keyboardFocus ? focus : nil)
        if previous != mode || layer.contents == nil || lower.contents == nil {
            // Each half releases its drawing buffer before the next is created.
            // Split in the empty gap between the metrics and the charge control.
            let (top, bottom) = bounds.divided(atDistance: 172, from: .minYEdge)
            baseOnly = true
            defer { baseOnly = false }
            guard let header = raster(top, { _ in paint(top) }),
                  let footer = raster(bottom, { _ in paint(bottom) }) else {
                renderFailed?()
                return
            }
            layer.contentsScale = scale
            layer.contents = header
            lower.contentsScale = scale
            lower.frame = bottom
            lower.contents = footer
            previous = mode
            updateHighlight()
        }
        guard sampleDirty else { return }
        sampleDirty = false
        transient.contentsScale = scale
        let rect = CGRect(x: 16, y: 110, width: 368, height: 318 + noteHeight)
        transient.frame = rect
        guard
            let image = raster(
                rect,
                { target in
                    let item = items[Row.watts]
                    text(
                        item.value ?? "", item.frame.minX, 128.5, item.frame.width, item.size, item.color, .semibold,
                        rounded: true)
                    let loadWidth = min(116, width(load, 11) + 2)
                    text(
                        load, 382 - loadWidth, 269 + noteHeight, loadWidth, 11, .secondaryLabelColor, .regular, .right,
                        digits: true)
                    text(
                        estimate, 130, 269 + noteHeight, 244 - loadWidth, 11, .secondaryLabelColor, .regular, .right,
                        digits: true)
                    drawPower(target, plot)
                })
        else {
            renderFailed?()
            return
        }
        transient.contents = image
    }

    // Measure the actual rounded semibold run once. Fitting it to the width
    // of a different font could shrink it twice and replace the W with "…".
    private struct LegendLine {
        let line: CTLine
        let width: CGFloat
        let baseline: CGFloat

        init(_ text: String, font: NSFont, color: NSColor) {
            line = CTLineCreateWithAttributedString(
                NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]))
            width = CTLineGetTypographicBounds(line, nil, nil, nil)
            baseline = (font.ascender + font.descender) / 2
        }

        func draw(in context: CGContext, right: CGFloat, center: CGFloat, available: CGFloat) {
            let fit = min(1, available / max(1, width))
            context.saveGState()
            context.translateBy(x: right - width * fit, y: center + baseline * fit)
            context.scaleBy(x: fit, y: -fit)
            context.textMatrix = .identity
            context.textPosition = .zero
            CTLineDraw(line, context)
            context.restoreGState()
        }
    }

    private struct LegendImage {
        let time: String
        let power: String
        let image: CGImage
    }
    // The timeline is short. Bound both caches independently of sampling
    // duration and retain only the two most recent complete bitmaps.
    private var times = [String: LegendLine]()
    private var powers = [String: LegendLine]()
    private var recent = [LegendImage]()

    private func legendImage(time: String, power: String, rect: CGRect) -> CGImage? {
        // During normal monitoring the preceding second is obsolete. Keep a
        // second image only for pointer moves between recent selections.
        if sampleDirty && cursor == nil {
            recent.removeAll { $0.time != time || $0.power != power }
        }
        if let hit = recent.first(where: { $0.time == time && $0.power == power }) {
            return hit.image
        }
        if times[time] == nil {
            if times.count >= 64 { times.removeAll(keepingCapacity: true) }
            times[time] = LegendLine(time, font: font(11, .regular, digits: true), color: .secondaryLabelColor)
        }
        if powers[power] == nil {
            if powers.count >= 32 { powers.removeAll(keepingCapacity: true) }
            powers[power] = LegendLine(power, font: font(12, .semibold, rounded: true), color: .labelColor)
        }
        guard let age = times[time], let watts = powers[power] else { return nil }
        let gap: CGFloat = 10
        let span = min(92, ceil(watts.width))
        guard let image = raster(rect, { c in
            age.draw(in: c, right: rect.maxX - span - gap, center: rect.midY, available: 64)
            watts.draw(in: c, right: rect.maxX, center: rect.midY, available: span)
        }) else { return nil }
        if recent.count == 2 { recent.removeFirst() }
        recent.append(LegendImage(time: time, power: power, image: image))
        return image
    }

    private func updateLegend(scale: CGFloat) {
        legend.isHidden = axis == nil
        cursorRule.isHidden = cursor == nil
        cursorDot.isHidden = cursor?.value == nil
        guard let axis else { return }
        let rect = CGRect(x: 216, y: 280 + noteHeight, width: 166, height: 23)
        legend.frame = rect
        legend.contentsScale = scale
        let point = cursor ?? axis.latest
        guard let image = legendImage(
            time: axis.timeLabel(point.time), power: PowerAxis.reading(point.value), rect: rect)
        else {
            renderFailed?()
            return
        }
        if (legend.contents as AnyObject?) !== image { legend.contents = image }
        if let cursor {
            let xx = x(cursor.time, axis)
            let top = y(axis.limit, axis)
            cursorRule.frame = CGRect(x: xx - 0.4, y: top, width: 0.8, height: y(-axis.limit, axis) - top)
            cursorRule.backgroundColor = NSColor.labelColor.withAlphaComponent(0.36).cgColor
            if let value = cursor.value {
                cursorDot.frame = CGRect(x: xx - 3.5, y: y(value, axis) - 3.5, width: 7, height: 7)
                cursorDot.backgroundColor = NSColor.systemGreen.cgColor
                cursorDot.borderColor = NSColor.labelColor.cgColor
            }
        }
    }

    // MARK: - Fixed controls and power graph
    private func paint(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let label = NSColor.labelColor
        let secondary = NSColor.secondaryLabelColor
        let pixel = 1 / (window?.backingScaleFactor ?? 2)
        if dirtyRect.minY < 172 {
            icon(PluginID.battery.symbol, 54, 24, 13, .systemGreen)
            text(items[1].label, 72, 23.5, 225, 14, label, .semibold, .left)
            pill(CGRect(x: 18, y: 108, width: 364, height: 58), 10, label.withAlphaComponent(0.043))
            for i in 4...10 {
                let item = items[i]
                let rect = item.frame
                let valueY: CGFloat = i < 7 ? 63.5 : 128
                let captionY: CGFloat = i == 4 ? 87.5 : i < 7 ? 84 : 146.5
                if i != Row.watts {
                    text(
                        item.value ?? "", rect.minX, valueY, rect.width, item.size, item.color, .semibold, rounded: true
                    )
                }
                text(item.label, rect.minX, captionY, rect.width, 11, secondary)
            }
        }
        if model.readings.battery.present {
            if dirtyRect.intersects(CGRect(x: 0, y: 173, width: 400, height: 105)) {
                drawLimit(context)
                pill(
                    CGRect(x: 18, y: 248 + noteHeight, width: 364, height: pixel), 0,
                    NSColor.separatorColor.withAlphaComponent(NSColor.separatorColor.alphaComponent * 0.65))
                text(L10n.text("UI.battery.power"), 18, 269 + noteHeight, 110, 12, label, .medium, .left)
            }
            if dirtyRect.intersects(CGRect(x: 18, y: 280, width: 364, height: 165)) { drawPower(context, dirtyRect) }
        }
        if let hint, dirtyRect.minY < 260, dirtyRect.maxY >= 248 {
            icon("info.circle", 24.5, 255, 11.5, secondary)
            text(hint, 37, 255, 345, 11.5, secondary, .regular, .left)
        }
        if dirtyRect.maxY >= 498 {
            pill(
                CGRect(x: 18, y: 498.5 + noteHeight, width: 364, height: pixel), 0,
                NSColor.separatorColor.withAlphaComponent(NSColor.separatorColor.alphaComponent * 0.65))
        }
        for item in items where item.frame.intersects(dirtyRect) {
            guard let control = item.control, let symbol = item.symbol else { continue }
            let rect = item.frame
            switch control {
            case .back, .close, .settings: icon(symbol, rect.midX, rect.midY, item.size, item.color)
            case .jump:
                icon(symbol, rect.minX + 14.5, rect.midY, 13, label)
                text(item.label, rect.minX + 32, rect.midY, rect.width - 56, 13, label, .regular, .left)
                icon("chevron.right", rect.maxX - 10, rect.midY, 10, .tertiaryLabelColor)
            case .gear, .tool:
                icon(symbol, rect.minX + 13, rect.midY, 12, item.color)
                text(item.label, rect.minX + 22, rect.midY - 1, rect.width - 28, 12, item.color)
                if control == .gear && item.help != nil {
                    pill(CGRect(x: rect.maxX - 6, y: rect.minY, width: 6, height: 6), 3, .systemRed)
                }
            case .limit: break
            }
        }
        if keyboardFocus, let focus, window?.firstResponder === self, window?.isKeyWindow == true,
            let item = items.first(where: { $0.control == focus })
        {
            let radius: CGFloat = focus == .limit ? 17 : 7
            let ring = NSBezierPath(roundedRect: item.frame.insetBy(dx: -2, dy: -2), xRadius: radius, yRadius: radius)
            NSColor.keyboardFocusIndicatorColor.setStroke()
            ring.lineWidth = 2
            ring.stroke()
        }
    }

    private func drawLimit(_ context: CGContext) {
        let current = draft.value ?? state.value
        icon("battery.100percent", 29, 188, 13, .labelColor)
        text(Field.limit.title, 49, 188, 150, 13, .labelColor, .medium, .left)
        let number = current.map { $0 == 100 ? L10n.format("UI.charge.noLimit", $0) : "\($0)%" } ?? "—"
        let valueWidth = min(135, width(number, 14) + 8)
        text(
            number, 382 - valueWidth, 188, valueWidth, 14, draft.active ? .controlAccentColor : .labelColor, .semibold,
            .right, rounded: true)
        if draft.active || model.busyCharging {
            let caption = L10n.text(draft.active ? "UI.charge.preview" : "UI.charge.confirming")
            let space = 194 - valueWidth
            let width = min(space, width(caption, 11))
            progress?.frame = CGRect(x: 181 + space - width - 18, y: 182, width: 12, height: 12)
            text(caption, 181, 188, space, 11, .secondaryLabelColor, .regular, .right)
        }
        guard adjustable else {
            text(
                state.error ?? L10n.text("UI.charge.reading"), 18, slider.midY, slider.width, 11, .secondaryLabelColor,
                .regular, .left)
            return
        }
        context.saveGState()
        defer { context.restoreGState() }

        if model.busyCharging { context.setAlpha(0.65) }
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        pill(slider, 15, dark ? NSColor.black.withAlphaComponent(0.32) : NSColor.labelColor.withAlphaComponent(0.075))
        let steps = state.supported
        let w = (slider.width - 4) / CGFloat(steps.count)
        for (i, n) in steps.enumerated() {
            let x = slider.minX + 2 + w * CGFloat(i)
            let selected = n == current
            if selected {
                context.saveGState()
                context.setShadow(
                    offset: CGSize(width: 0, height: -1), blur: 3, color: NSColor.black.withAlphaComponent(0.16).cgColor
                )
                pill(CGRect(x: x, y: slider.minY + 2, width: w, height: 26), 13, .white)
                context.restoreGState()
            }
            let blue = NSColor(srgbRed: 0.04, green: 0.31, blue: 0.71, alpha: 1)
            text(
                String(n), x, slider.midY, w, 12, selected ? blue : .labelColor, selected ? .semibold : .medium,
                digits: true)
        }
    }

    private func x(_ time: TimeInterval, _ scale: PowerAxis) -> CGFloat {
        left + max(0, 1 - (scale.end - time) / History.length) * (right - left)
    }
    private func y(_ watts: Double, _ scale: PowerAxis) -> CGFloat {
        let fraction = abs(watts) < 0.05 ? 0 : min(1, max(-1, watts / scale.limit))
        return plot.midY - (plot.height / 2 - PowerAxis.verticalInset) * fraction
    }

    private func drawPower(_ c: CGContext, _ dirty: CGRect) {
        let label = NSColor.labelColor
        let gray = NSColor.secondaryLabelColor
        let green = NSColor.systemGreen
        let leading = axis == nil ? plot.minX : left
        let trailing = axis == nil ? plot.maxX : right
        // Time labels live entirely below the moving layer.
        if baseOnly && dirty.maxY >= plot.maxY {
            text(L10n.text("UI.trend.start"), leading, 437 + noteHeight, 94, 10.5, gray, .regular, .left)
            text(
                L10n.format("UI.trend.secondsAgo", Int(History.length / 2)), (leading + trailing) / 2 - 50,
                437 + noteHeight, 100, 10.5, gray)
            text(L10n.text("UI.trend.now"), trailing - 70, 437 + noteHeight, 70, 10.5, gray, .regular, .right)
        }
        c.saveGState()
        defer { c.restoreGState() }
        func line(_ a: CGPoint, _ b: CGPoint, _ alpha: CGFloat, _ width: CGFloat, dash: Bool = false) {
            c.setLineDash(phase: 0, lengths: dash ? [3, 3] : [])
            c.setLineWidth(width)
            c.setStrokeColor(label.withAlphaComponent(alpha).cgColor)
            c.strokeLineSegments(between: [a, b])
        }
        guard let axis else {
            // Empty history can turn into a gap without changing the scale.
            // Draw its message once, only on the live layer.
            guard !baseOnly else { return }
            for yy in [plot.minY + 0.5, plot.maxY - 0.5] {
                line(CGPoint(x: leading, y: yy), CGPoint(x: trailing, y: yy), 0.08, 0.65, dash: true)
            }
            text(
                L10n.text(samples.isEmpty ? "UI.trend.collecting" : "UI.trend.noBatteryPower"), 18, plot.midY, 364, 11,
                gray)
            return
        }
        if baseOnly { text(L10n.text("UI.trend.powerLegend"), 18, 291.5 + noteHeight, 198, 11, gray, .regular, .left) }
        guard dirty.intersects(plot) else { return }
        c.clip(to: plot)
        if baseOnly {
            for tick in axis.ticks {
                let zero = tick == 0
                let yy = y(tick, axis)
                text(
                    PowerAxis.label(tick), plot.minX, yy, PowerAxis.leading - 8, 10.5,
                    label.withAlphaComponent(zero ? 0.9 : 0.7), zero ? .semibold : .regular, .right, digits: true)
                line(CGPoint(x: left, y: yy), CGPoint(x: right, y: yy), zero ? 0.24 : 0.10, zero ? 1 : 0.7, dash: !zero)
            }
            return
        }
        let colors = [green.withAlphaComponent(0.27).cgColor, green.withAlphaComponent(0.04).cgColor]
        let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil)
        var points = [CGPoint]()
        var dashed = false
        func dot(_ p: CGPoint, _ radius: CGFloat, outline: Bool = false) {
            let rect = CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
            c.setFillColor(green.cgColor)
            c.fillEllipse(in: rect)
            if outline {
                c.setLineWidth(1)
                c.setStrokeColor(label.cgColor)
                c.strokeEllipse(in: rect)
            }
        }
        func flush() {
            guard let a = points.first, let b = points.last else { return }
            defer { points.removeAll(keepingCapacity: true) }
            guard points.count > 1 else {
                dot(a, 2)
                return
            }
            if !dashed, let gradient {
                c.saveGState()
                c.addLines(between: points)
                c.addLine(to: CGPoint(x: b.x, y: plot.midY))
                c.addLine(to: CGPoint(x: a.x, y: plot.midY))
                c.closePath()
                c.clip()
                c.drawLinearGradient(
                    gradient, start: CGPoint(x: 0, y: plot.minY), end: CGPoint(x: 0, y: plot.midY),
                    options: .drawsAfterEndLocation)
                c.restoreGState()
            }
            c.setStrokeColor(green.cgColor)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            c.setLineWidth(dashed ? 1.6 : 1.7)
            c.setLineDash(phase: 0, lengths: dashed ? [5, 4] : [])
            c.addLines(between: points)
            c.strokePath()
            if !dashed && b.x >= right { dot(b, 2) }
        }
        var previous: History.Sample?
        for sample in samples {
            guard let value = sample.value else {
                flush()
                previous = nil
                continue
            }
            if let previous, sample.connects(to: previous) {
                let zero = TrendView.zeroSegment(from: previous, to: sample)
                if zero != dashed, let joint = points.last {
                    flush()
                    points.append(joint)
                }
                dashed = zero
            } else {
                flush()
                dashed = false
            }
            points.append(CGPoint(x: x(sample.time, axis), y: y(value, axis)))
            previous = sample
        }
        flush()
    }

    // MARK: - Pointer and keyboard

    private var controls: [Control] { items.compactMap(\.control) }
    private func hit(_ p: CGPoint) -> Control? { items.first { $0.control != nil && $0.frame.contains(p) }?.control }
    private func updatePointer(_ p: CGPoint?, requestDisplay: Bool = true) {
        pointer = p
        let old = hover
        hover = p.flatMap(hit)
        if old != hover { updateHighlight() }
        var next: History.Sample?
        if let p, let axis, p.x >= left, p.x <= right, p.y >= plot.minY, p.y <= plot.maxY {
            next = axis.selection(at: (right - p.x) / (right - left) * History.length)
        }
        // Crossings within the same snapped sample need no drawing at all.
        if cursor != next {
            cursor = next
            pointerDirty = true
            if requestDisplay { needsDisplay = true }
        }
    }
    private func updateHighlight() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let active = down ?? hover, active != .limit,
            let rect = items.first(where: { $0.control == active })?.frame
        else {
            highlight.isHidden = true
            return
        }
        highlight.isHidden = false
        highlight.frame = rect
        highlight.backgroundColor = NSColor.labelColor.withAlphaComponent(down == nil ? 0.075 : 0.14).cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        syncTracking()
    }

    // Only the actual trace needs positions between crossings. Buttons need
    // entry and exit, and the slider receives its own drag events.
    private func syncTracking() {
        guard window != nil, !items.isEmpty else { return }
        let options: NSTrackingArea.Options = [.activeAlways, .mouseEnteredAndExited, .enabledDuringMouseDrag]
        // The curve includes both end points. Give them an interior pixel
        // at 2x even though a tracking rect excludes its maximum edges.
        let trace = CGRect(x: left, y: plot.minY, width: right - left, height: plot.height)
            .insetBy(dx: -0.5, dy: -0.5)
        if plotTracking?.rect != trace {
            if let plotTracking { removeTrackingArea(plotTracking) }
            let area = NSTrackingArea(rect: trace, options: options.union(.mouseMoved), owner: self, userInfo: nil)
            plotTracking = area
            addTrackingArea(area)
        }
        for (control, area) in controlTracking where !items.contains(where: { $0.control == control }) {
            removeTrackingArea(area)
            controlTracking[control] = nil
        }
        for item in items {
            guard let control = item.control, control != .limit else { continue }
            let old = controlTracking[control]
            guard old?.rect != item.frame else { continue }
            if let old { removeTrackingArea(old) }
            let area = NSTrackingArea(rect: item.frame, options: options, owner: self, userInfo: nil)
            controlTracking[control] = area
            addTrackingArea(area)
        }
    }

    override func mouseEntered(with event: NSEvent) {
        updatePointer(convert(event.locationInWindow, from: nil))
    }
    override func mouseExited(with event: NSEvent) {
        // AppKit can deliver entry to the next area before exit from the old one.
        if let area = event.trackingArea {
            guard area === plotTracking || controlTracking.values.contains(where: { $0 === area }) else { return }
            if let pointer, !area.rect.contains(pointer) { return }
        }
        updatePointer(nil)
    }
    override func mouseMoved(with event: NSEvent) { updatePointer(convert(event.locationInWindow, from: nil)) }

    private func edit(_ phase: ChargeWindowProbe.Phase, _ p: CGPoint) {
        guard adjustable, !model.busyCharging else {
            cancelEdit()
            return
        }
        let result = draft.track(phase, fraction: (p.x - slider.minX) / slider.width, state: state)
        submit(result)
    }
    private func submit(_ result: ChargeDraft.Submission?) {
        if let result, window != nil, !model.busyCharging, adjustable, state.value == result.expected,
            state.supported.contains(result.target)
        {
            model.commitLimit(result.target, expected: result.expected)
        }
        if items.indices.contains(Row.limit), items[Row.limit].control == .limit {
            items[Row.limit].value = (draft.value ?? state.value).map { "\($0)%" }
        }
        if !nodes.isEmpty { updateNodes() }
        setNeedsDisplay(CGRect(x: 10, y: 174, width: 380, height: 84))
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        updatePointer(p)
        cancelEdit()
        guard let control = hit(p), control != .limit || !model.busyCharging else {
            focus = nil
            needsDisplay = true
            return
        }
        keyboardFocus = false
        window?.makeFirstResponder(self)
        focus = control
        down = control
        updateHighlight()
        needsDisplay = true
        if control == .limit { edit(.began, p) }
    }
    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        updatePointer(p)
        if down == .limit { edit(.moved, p) }
    }
    override func mouseUp(with event: NSEvent) {
        guard let control = down else { return }
        down = nil
        updateHighlight()
        let p = convert(event.locationInWindow, from: nil)
        updatePointer(p)
        needsDisplay = true
        if control == .limit { edit(.ended, p) } else if hit(p) == control { activate(control) }
    }

    private func activate(_ control: Control) {
        switch control {
        case .back: model.reveal(.overview)
        case .settings, .gear: model.go(.plugin(.battery))
        case .close: model.actions?.hidePanel()
        case .jump: model.open(.battery)
        case .tool(let id): model.openTool(id, at: .shortcuts)
        case .limit: break
        }
    }

    @discardableResult func cancelPendingEdit() -> Bool {
        guard draft.active || down != nil else { return false }
        cancelEdit()
        return true
    }
    private func cancelEdit() {
        down = nil
        updateHighlight()
        draft.cancel()
        submit(nil)
    }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        if let window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
            NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: window)
            cancelEdit()
            updatePointer(nil)
        }
        super.viewWillMove(toWindow: newWindow)
        if let newWindow {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(interrupted(_:)), name: NSWorkspace.willSleepNotification, object: nil)
            for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification] {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(interrupted(_:)), name: name, object: newWindow)
            }
        }
    }
    @objc private func interrupted(_ note: Notification) {
        cancelEdit()
        focus = nil
        needsDisplay = true
    }
    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        needsDisplay = true
        return true
    }
    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        cancelEdit()
        focus = nil
        needsDisplay = true
        return true
    }
    override func cancelOperation(_ sender: Any?) {
        if draft.active || down != nil {
            cancelEdit()
            needsDisplay = true
        } else {
            activate(.close)
        }
    }
    private func arrow(_ event: NSEvent) -> ChargeDraft.Arrow? {
        switch event.keyCode {
        case 123: .left
        case 124: .right
        case 125: .down
        case 126: .up
        default: nil
        }
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            cancelOperation(nil)
            return
        }
        if !event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
            if draft.keyboardActive { cancelEdit() }
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 48 {
            cancelEdit()
            keyboardFocus = true
            let list = controls
            let backwards = event.modifierFlags.contains(.shift)
            let index = focus.flatMap { list.firstIndex(of: $0) } ?? (backwards ? 0 : -1)
            focus = list[(index + list.count + (backwards ? -1 : 1)) % list.count]
            if let item = items.first(where: { $0.control == focus }) {
                scrollToVisible(item.frame.insetBy(dx: -3, dy: -3))
            }
            needsDisplay = true
        } else if focus == .limit, let key = arrow(event), !model.busyCharging {
            keyboardFocus = true
            draft.press(key, repeating: event.isARepeat, in: state)
            submit(nil)
        } else if let focus, [36, 49, 76].contains(event.keyCode) {
            if !event.isARepeat { activate(focus) }
        } else {
            super.keyDown(with: event)
        }
    }
    override func keyUp(with event: NSEvent) {
        guard focus == .limit, let key = arrow(event) else {
            super.keyUp(with: event)
            return
        }
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else {
            cancelEdit()
            return
        }
        guard state.value == draft.original, state.supported == draft.options else {
            cancelEdit()
            return
        }
        let result = draft.release(key)
        submit(result)
    }

    // MARK: - Virtual accessibility children, created only when queried

    private final class Node: NSAccessibilityElement {
        weak var owner: NativeBatteryView?
        var rect: CGRect = .zero
        var control: Control?
        override func accessibilityFrame() -> NSRect {
            guard Thread.isMainThread else { return .zero }
            return MainActor.assumeIsolated { [owner, rect] in
                guard let owner, let window = owner.window else { return .zero }
                return window.convertToScreen(owner.convert(rect, to: nil))
            }
        }
        override func accessibilityPerformPress() -> Bool {
            guard Thread.isMainThread else { return false }
            return MainActor.assumeIsolated { [owner, control] in
                guard let owner, owner.window != nil, let control, control != .limit, owner.controls.contains(control)
                else { return false }
                owner.activate(control)
                return true
            }
        }
        override func accessibilityPerformIncrement() -> Bool {
            guard Thread.isMainThread else { return false }
            return MainActor.assumeIsolated { [owner, control] in control == .limit && owner?.step(1) == true }
        }
        override func accessibilityPerformDecrement() -> Bool {
            guard Thread.isMainThread else { return false }
            return MainActor.assumeIsolated { [owner, control] in control == .limit && owner?.step(-1) == true }
        }
        override func setAccessibilityFocused(_ focused: Bool) {
            guard Thread.isMainThread else { return }
            MainActor.assumeIsolated { [owner, rect, control] in
                guard let owner, owner.window != nil else { return }
                // Virtual controls share a single first responder. Losing one
                // virtual focus must end a draft before a late key/mouse up.
                if focused {
                    if owner.focus != control { owner.cancelPendingEdit() }
                    owner.focus = control
                    owner.keyboardFocus = control != nil
                    owner.window?.makeFirstResponder(owner)
                    owner.scrollToVisible(rect)
                } else if let control, owner.focus == control {
                    owner.cancelPendingEdit()
                    owner.focus = nil
                }
                owner.needsDisplay = true
            }
            super.setAccessibilityFocused(focused)
        }
    }
    private func step(_ direction: Int) -> Bool {
        guard window != nil, !draft.active, adjustable, !model.busyCharging else { return false }
        draft.begin(state)
        draft.step(direction)
        let result = draft.finish()
        submit(result)
        return result != nil
    }

    private func updateNodes() {
        if nodes.count != items.count || zip(nodes, items).contains(where: { $0.control != $1.control }) {
            // Keep the identity of focusable controls when a status note or
            // a shortcut appears. Invalidate controls which actually left.
            var remaining = nodes
            nodes = items.map { item in
                if let i = remaining.firstIndex(where: { $0.control == item.control }) {
                    return remaining.remove(at: i)
                }
                let node = Node()
                node.owner = self
                node.setAccessibilityParent(self)
                return node
            }
            for node in remaining { node.owner = nil }
        }
        for (i, item) in items.enumerated() {
            let node = nodes[i]
            node.rect = item.frame
            node.control = item.control
            node.setAccessibilityRole(
                item.control == .limit
                    ? .slider
                    : item.control != nil ? .button : i == 1 ? NSAccessibility.Role(rawValue: "AXHeading") : .staticText
            )
            node.setAccessibilityEnabled(item.control != .limit || !model.busyCharging)
            node.setAccessibilityIdentifier(item.control == .limit ? "BarSpace.ChargeLimit" : nil)
            var label = item.label
            var value = item.value
            if i == Row.input, let input = PowerInputDisplay(model.readings.battery) {
                label = input.spoken
                value = nil
            } else if case .tool(let id) = item.control {
                label = id == .awake ? id.title + " · " + model.awake.state.label : id.title
            } else if item.frame == plot {
                let values = samples.compactMap(\.value)
                if let axis, let low = values.min(), let high = values.max() {
                    let range = L10n.format(
                        "UI.trend.range", Field.watts.title, PowerAxis.reading(low), PowerAxis.reading(high))
                    value = [
                        range, L10n.text("UI.trend.powerLegend"), axis.timeLabel(axis.latest.time),
                        PowerAxis.reading(axis.latest.value),
                    ].joined(separator: " · ")
                } else {
                    value = L10n.text(samples.isEmpty ? "UI.trend.collectingLabel" : "UI.trend.noBatteryPower")
                }
            }
            node.setAccessibilityLabel(label)
            node.setAccessibilityValue(value)
            node.setAccessibilityHelp(item.help)
        }
    }
    override func accessibilityChildren() -> [Any]? {
        if nodes.isEmpty { updateNodes() }
        return nodes
    }
    // AppKit's override is nonisolated. This value is created and unwrapped
    // synchronously on the main thread, never sent to a worker.
    private struct Hit: @unchecked Sendable { let node: Node? }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        guard Thread.isMainThread else { return nil }
        let hit = MainActor.assumeIsolated {
            if nodes.isEmpty { updateNodes() }
            return Hit(node: nodes.first { $0.accessibilityFrame().contains(point) })
        }
        if let node = hit.node { return node }
        return self
    }
}
