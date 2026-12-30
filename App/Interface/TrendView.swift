import SwiftUI
import BarSpaceCore

/// Extrema of the displayed samples only. A real zero participates, a gap does not.
struct TrendRange {
    let low: Double
    let high: Double
    var peak: Double { max(abs(low), abs(high)) }

    init?(_ samples: [History.Sample]) {
        var values = samples.lazy.compactMap { $0.value }.makeIterator()
        guard let first = values.next() else { return nil }
        var low = first, high = first
        while let value = values.next() {
            if value < low { low = value }
            if value > high { high = value }
        }
        self.low = low
        self.high = high
    }

    func summary(for field: Field) -> String {
        func describe(_ number: Double) -> String {
            if field.isSpeed { return Format.bytes(number, rate: true) }
            if field == .watts { return PowerAxis.reading(number) }
            return Format.whole(number) + "%"
        }
        let minimum = describe(low)
        let maximum = high == low ? minimum : describe(high)
        return L10n.format("UI.trend.range", field.title, minimum, maximum)
    }
}

/// Keep zero centered. At most three intervals per side leave at least 18 pt between labels.
struct PowerAxis {
    let limit: Double
    let ticks: [Double]
    private let samples: [History.Sample]
    let end: TimeInterval
    let latest: History.Sample
    static let leading: CGFloat = 50
    static let trailing: CGFloat = 4
    static let verticalInset: CGFloat = 7

    init?(_ samples: [History.Sample]) {
        guard let last = samples.last, let latest = samples.last(where: { $0.value != nil }) else { return nil }
        self.samples = samples
        end = last.time
        self.latest = latest
        let peak = TrendRange(samples)?.peak ?? 0
        let step = [1.0, 2, 5, 10, 20, 25, 50, 100].first { $0 * 3 >= peak } ?? ceil(peak / 3)
        let count = peak <= step ? 1 : peak <= 2 * step ? 2 : 3
        limit = Double(count) * step
        ticks = (-count...count).map { Double($0) * step }
    }

    static func label(_ watts: Double) -> String {
        let sign = watts > 0 ? "+" : watts < 0 ? "−" : ""
        return sign + Format.whole(abs(watts)) + " W"
    }

    func timeLabel(_ time: TimeInterval) -> String {
        if time == end { return L10n.text("UI.trend.now") }
        return L10n.format("UI.trend.secondsAgo", max(1, Int((end - time).rounded())))
    }

    static func reading(_ watts: Double?) -> String {
        var data = Readings()
        data[.watts] = watts
        return data.string(.watts)
    }

    /// Allow sampling jitter along a line, but never snap across a gap.
    func selection(at age: TimeInterval) -> History.Sample {
        let target = end - age
        let gap = History.Sample(target, nil)
        guard let index = samples.firstIndex(where: { $0.time >= target }) else { return gap }
        let next = samples[index]
        guard index > 0 else { return next.time - target <= 0.5 ? next : gap }
        let prior = samples[index - 1]
        let nearest = target - prior.time < next.time - target ? prior : next
        return next.connects(to: prior) || abs(nearest.time - target) <= 0.5 ? nearest : gap
    }
}

struct TrendView: View {
    let series: [History.Sample]
    let companion: [History.Sample]
    let primary: Field
    let color: Color
    let secondary: Field?
    let secondColor: Color
    let small: Bool
    @State private var hoverAge: TimeInterval?

    init(history: History, primary: Field, color: Color, secondary: Field? = nil,
         secondColor: Color = .download, small: Bool = false) {
        // Retain only the plotted series across refreshes.
        series = history[primary]
        companion = secondary.map { history[$0] } ?? []
        self.primary = primary
        self.color = color
        self.secondary = secondary
        self.secondColor = secondColor
        self.small = small
    }

    /// Match the displayed precision. Unknown or disconnected samples are gaps.
    nonisolated static func zeroSegment(from prior: History.Sample, to next: History.Sample) -> Bool {
        guard next.connects(to: prior), let a = prior.value, let b = next.value else { return false }
        return abs(a) < 0.05 && abs(b) < 0.05
    }

    nonisolated static func hasPowerSamples(_ samples: [History.Sample]) -> Bool {
        samples.contains { $0.value != nil }
    }

    var body: some View {
        let power = primary == .watts
        let axis = power && !small ? PowerAxis(series) : nil
        let hasSamples = power ? Self.hasPowerSamples(series) : History.hasLine(series) || History.hasLine(companion)
        // A percentage plot without a line needs neither a dynamic scale nor a spoken range.
        let needsRange = hasSamples || !primary.isPercentage
        let primaryRange = needsRange ? TrendRange(series) : nil
        let secondaryRange = needsRange ? TrendRange(companion) : nil
        let span = axis?.limit ?? (primary.isPercentage ? 100.0 :
            max(1, primaryRange?.peak ?? 0, secondaryRange?.peak ?? 0) * 1.12)
        let end = axis?.end ?? max(series.last?.time ?? 0, companion.last?.time ?? 0)
        let middle = power || secondary != nil
        let height: CGFloat = small ? (middle ? 20 : 36) : (power ? 122 : middle ? 112 : 100)
        let missingPower = power && !series.isEmpty && !hasSamples
        let selection = hoverAge.flatMap { axis?.selection(at: $0) }
        VStack(spacing: 5) {
            if let axis {
                let point = selection ?? axis.latest
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(L10n.text("UI.trend.powerLegend")).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(axis.timeLabel(point.time)).foregroundStyle(.secondary)
                    Text(PowerAxis.reading(point.value))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                }
                .font(.system(size: 11)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85)
            }
            let scale = PlotScale(end: end, span: span, middle: middle, labeled: axis != nil)
            TrendTrace(series: series, companion: companion, color: color, secondColor: secondColor,
                       power: power, small: small, hasSamples: hasSamples, scale: scale)
            .equatable()
            .overlay {
                if let selection, hasSamples {
                    PowerMarker(point: selection, color: color, scale: scale)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background {
                if !small {
                    PlotGrid(limit: axis?.limit, ticks: axis?.ticks ?? [], power: power, middle: middle)
                }
            }
            .frame(height: height).clipped()
            .overlay {
                if axis != nil {
                    GeometryReader { proxy in
                        Color.clear.contentShape(Rectangle())
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let location):
                                    let fraction = location.x / max(1, proxy.size.width)
                                    hoverAge = (1 - min(1, max(0, fraction))) * History.length
                                case .ended: hoverAge = nil
                                }
                            }
                            .onDisappear { hoverAge = nil }
                    }
                    .padding(.leading, PowerAxis.leading)
                    .padding(.trailing, PowerAxis.trailing)
                } else if !small && !hasSamples {
                    Text(missingPower ? L10n.text("UI.trend.noBatteryPower") : L10n.text("UI.trend.collecting"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if !small {
                HStack {
                    Text(L10n.text("UI.trend.start"))
                    Spacer()
                    Text(L10n.text("UI.trend.now"))
                }
                .overlay {
                    if power { Text(L10n.format("UI.trend.secondsAgo", Int(History.length / 2))) }
                }
                .padding(.leading, axis == nil ? 0 : PowerAxis.leading)
                .padding(.trailing, axis == nil ? 0 : PowerAxis.trailing)
                .font(.system(size: power ? 10.5 : 10)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text("UI.trend.label"))
        .accessibilityValue(hasSamples ? trendSummary(primaryRange, field: primary) +
            (axis.map { " · " + L10n.text("UI.trend.powerLegend") + " · " +
                $0.timeLabel($0.latest.time) + " " + PowerAxis.reading($0.latest.value) } ?? "") +
            (secondary.map { L10n.text("UI.accessibility.itemSeparator") + trendSummary(secondaryRange, field: $0) } ?? "")
            : missingPower ? L10n.text("UI.trend.noBatteryPower") : L10n.text("UI.trend.collectingLabel"))
    }

    private func trendSummary(_ range: TrendRange?, field: Field) -> String {
        range?.summary(for: field) ?? L10n.text("UI.trend.empty")
    }
}

/// The trace and the hover marker use the same mapping, including gaps
/// and the rounded zero used by the power legend.
private struct PlotScale: Equatable {
    let end: TimeInterval
    let span: Double
    let middle: Bool
    let labeled: Bool

    func base(_ height: CGFloat) -> CGFloat { middle ? height / 2 : height - 1 }
    func amplitude(_ height: CGFloat) -> CGFloat { max(1, base(height) - (labeled ? PowerAxis.verticalInset : 2)) }
    func right(_ width: CGFloat) -> CGFloat { width - (labeled ? PowerAxis.trailing : 2) }
    func x(_ time: TimeInterval, width: CGFloat) -> CGFloat {
        let left = labeled ? PowerAxis.leading : 1
        return left + max(0, 1 - (end - time) / History.length) * (right(width) - left)
    }
    func y(_ value: Double, height: CGFloat, down: Bool = false) -> CGFloat {
        let plotted = labeled && abs(value) < 0.05 ? 0 : value
        return base(height) + (down ? 1 : -1) * amplitude(height) * max(-1, min(1, plotted / span))
    }
}

private struct PowerMarker: View {
    let point: History.Sample
    let color: Color
    let scale: PlotScale

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let cursor = scale.x(point.time, width: proxy.size.width)
            Path { rule in
                rule.move(to: CGPoint(x: cursor, y: scale.base(height) - scale.amplitude(height)))
                rule.addLine(to: CGPoint(x: cursor, y: scale.base(height) + scale.amplitude(height)))
            }.stroke(.primary.opacity(0.36), lineWidth: 0.8)
            if let value = point.value {
                Circle().fill(color).overlay(Circle().stroke(.primary, lineWidth: 1))
                    .frame(width: 6, height: 6)
                    .position(x: cursor, y: scale.y(value, height: height))
            }
        }
    }
}

/// Moving the cursor changes only the marker and legend. Keep the trace
/// bitmap until its samples, colors, scale or layout change.
private struct TrendTrace: View, Equatable {
    let series: [History.Sample]
    let companion: [History.Sample]
    let color: Color
    let secondColor: Color
    let power: Bool
    let small: Bool
    let hasSamples: Bool
    let scale: PlotScale

    var body: some View {
        TrendPlot { context, size in
            let base = scale.base(size.height)
            let right = scale.right(size.width)
            func draw(_ data: [History.Sample], _ tint: Color, _ down: Bool) {
                var points = [CGPoint]()
                var dashed = false
                func flush() {
                    guard let first = points.first, let last = points.last else { return }
                    defer { points.removeAll(keepingCapacity: true) }
                    if power && points.count == 1 {
                        context.fill(Path(ellipseIn: CGRect(x: first.x - 2, y: first.y - 2, width: 4, height: 4)),
                                     with: .color(tint))
                        return
                    }
                    var edge = Path()
                    edge.addLines(points)
                    if dashed {
                        context.stroke(edge, with: .color(tint), style: StrokeStyle(
                            lineWidth: 1.6, lineCap: .round, dash: [5, 4]))
                        return
                    }
                    var fill = edge
                    fill.addLine(to: CGPoint(x: last.x, y: base))
                    fill.addLine(to: CGPoint(x: first.x, y: base))
                    fill.closeSubpath()
                    let gradient = Gradient(colors: [tint.opacity(0.27), tint.opacity(0.04)])
                    context.fill(fill, with: .linearGradient(gradient,
                        startPoint: CGPoint(x: 0, y: down ? size.height : 0),
                        endPoint: CGPoint(x: 0, y: base)))
                    context.stroke(edge, with: .color(tint), style: StrokeStyle(
                        lineWidth: small ? 1.35 : 1.7, lineCap: .round, lineJoin: .round))
                    if !small && last.x >= right {
                        context.fill(Path(ellipseIn: CGRect(x: last.x - 2, y: last.y - 2, width: 4, height: 4)),
                                     with: .color(tint))
                    }
                }
                var previous: History.Sample?
                for sample in data {
                    guard let value = sample.value else { flush(); previous = nil; continue }
                    if let previous, sample.connects(to: previous) {
                        let zero = power && TrendView.zeroSegment(from: previous, to: sample)
                        if zero != dashed, let joint = points.last {
                            flush()
                            points.append(joint)
                        }
                        dashed = zero
                    } else {
                        flush()
                        dashed = false
                    }
                    points.append(CGPoint(x: scale.x(sample.time, width: size.width), y: scale.y(value, height: size.height, down: down)))
                    previous = sample
                }
                flush()
            }
            if hasSamples {
                draw(series, color, false)
                draw(companion, secondColor, true)
            }
        }
    }
}

/// Keep the original Canvas drawing commands but limit their target to the
/// plot's pixel bounds. Even ImageRenderer.cgImage alone kept a large graphics
/// allocation live on macOS 27. Each layer presents its bitmap without
/// another SwiftUI image surface. The enclosing view owns hover and VoiceOver.
private struct TrendPlot: NSViewRepresentable {
    let draw: (inout GraphicsContext, CGSize) -> Void

    final class PlotView: NSView {
        var render: ((CGSize, CGColorSpace?) -> CGImage?)?

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            needsLayout = true
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            guard let layer, bounds.width > 0, bounds.height > 0 else { return }
            let image = render?(bounds.size, window?.colorSpace?.cgColorSpace)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.contents = image
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> PlotView {
        let view = PlotView(frame: .zero)
        view.layer = CALayer()
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: PlotView, context: Context) {
        let scale = context.environment.displayScale
        let plot = Canvas(renderer: draw).environment(\.self, context.environment)
        view.layer?.contentsScale = scale
        view.render = { size, colorSpace in
            let renderer = ImageRenderer(content: plot)
            renderer.proposedSize = ProposedViewSize(size)
            renderer.scale = scale
            // Match the window so Core Animation can present the image without
            // converting a full sRGB buffer on every sample.
            let rgb = colorSpace?.model == .rgb ? colorSpace : nil
            guard let space = rgb ?? CGColorSpace(name: CGColorSpace.sRGB),
                  let target = CGContext(data: nil, width: Int(ceil(size.width * scale)),
                                         height: Int(ceil(size.height * scale)), bitsPerComponent: 8,
                                         bytesPerRow: 0, space: space,
                                         bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue |
                                            CGImageAlphaInfo.premultipliedFirst.rawValue) else {
                return renderer.cgImage
            }
            target.scaleBy(x: scale, y: scale)
            renderer.render(rasterizationScale: scale) { _, render in render(target) }
            return target.makeImage() ?? renderer.cgImage
        }
        view.needsLayout = true
    }
}

/// No history or hover state here. Redraw the grid when the scale, size,
/// tick labels or appearance change, independently of the moving traces.
private struct PlotGrid: View {
    let limit: Double?
    let ticks: [Double]
    let power: Bool
    let middle: Bool

    var body: some View {
        TrendPlot { context, size in
            if let limit {
                let left = PowerAxis.leading
                let right = size.width - PowerAxis.trailing
                let base = size.height / 2
                func y(_ tick: Double) -> CGFloat { base - max(1, base - PowerAxis.verticalInset) * (tick / limit) }
                for tick in ticks {
                    let zero = tick == 0
                    let label = Text(PowerAxis.label(tick))
                        .font(.system(size: 10.5, weight: zero ? .semibold : .regular))
                        .monospacedDigit().foregroundColor(.primary.opacity(zero ? 0.9 : 0.7))
                    context.draw(label, at: CGPoint(x: left - 8, y: y(tick)), anchor: .trailing)
                    var line = Path()
                    line.move(to: CGPoint(x: left, y: y(tick)))
                    line.addLine(to: CGPoint(x: right, y: y(tick)))
                    context.stroke(line, with: .color(.primary.opacity(zero ? 0.24 : 0.1)),
                                   style: StrokeStyle(lineWidth: zero ? 1 : 0.7, dash: zero ? [] : [3, 3]))
                }
            } else {
                for n in 0...4 where !power || n == 0 || n == 4 {
                    let y = (size.height - 1) * Double(n) / 4.0 + 0.5
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: y))
                    line.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(line, with: .color(.primary.opacity(middle && n == 2 ? 0.19 : 0.08)),
                                   style: StrokeStyle(lineWidth: 0.65, dash: middle && n == 2 ? [] : [3, 3]))
                }
            }
        }
    }
}
