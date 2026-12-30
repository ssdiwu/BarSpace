import AppKit
import BarSpaceCore
import Observation

/// A battery detail owns only its current observation and visible layers.
/// The controller remains responsible for placement, dismissal and route changes.
@available(macOS 26, *) @MainActor final class NativeBatteryRoot: NSView {
    private lazy var glass = NSGlassEffectView()
    private var frost: WindowFrost?
    private let rim = CAShapeLayer()
    private let clip = CAShapeLayer()
    let battery: NativeBatteryView
    private let model: AppModel
    var heightChanged: ((CGFloat) -> Void)?
    var useStandardPanel: (() -> Void)?
    var tip: CGFloat? { didSet { if oldValue != tip { needsLayout = true } } }
    override var isFlipped: Bool { true }

    init?(model: AppModel, fits: (CGFloat) -> Bool) {
        self.model = model
        battery = NativeBatteryView(model: model)
        super.init(frame: .zero)
        // A read-only, unsupported or oversized panel will use the standard
        // view. Validate it before asking AppKit to create any glass.
        guard refresh(accepting: fits) else { return nil }
        wantsLayer = true
        glass.style = .regular
        glass.cornerRadius = PanelBackdrop.cornerRadius
        glass.wantsLayer = true
        glass.layer?.mask = clip
        addSubview(glass)
        updateFrost()
        rim.fillColor = nil
        rim.masksToBounds = true
        rim.actions = ["path": NSNull()]
        layer?.addSublayer(rim)
        addSubview(battery)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(PluginID.battery.title)
        battery.renderFailed = { [weak self] in Task { @MainActor [weak self] in self?.useStandardPanel?() } }
        frame.size = NSSize(width: 400, height: panelHeight)
    }
    required init?(coder: NSCoder) { nil }

    var panelHeight: CGFloat { battery.frame.height + 7 }

    // A single observation covers changes between samples too, including
    // charge transactions, shortcuts, update badges and background opacity.
    private func refresh(accepting fits: (CGFloat) -> Bool = { _ in true }) -> Bool {
        withObservationTracking {
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
                  battery.refresh(), fits(panelHeight) else {
                return false
            }
            let opacity = CGFloat(model.prefs.panelOpacity) / 100
            if glass.alphaValue != opacity { glass.alphaValue = opacity }
            if rim.opacity != Float(opacity) { rim.opacity = Float(opacity) }
            if glass.superview === self { updateFrost() }
            return true
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.window?.contentView === self else { return }
                let previous = self.panelHeight
                guard self.refresh() else {
                    self.useStandardPanel?()
                    return
                }
                if self.panelHeight != previous {
                    self.heightChanged?(self.panelHeight)
                    self.needsLayout = true
                }
            }
        }
    }

    private func updateFrost() {
        let strength = model.prefs.panelFrost
        guard strength > 0 else {
            frost?.removeFromSuperview()
            frost = nil
            return
        }
        if frost == nil {
            let view = WindowFrost(frame: bounds)
            addSubview(view, positioned: .below, relativeTo: glass)
            frost = view
        }
        frost?.configure(.panel(tip: tip), strength: strength)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        let center = NSWorkspace.shared.notificationCenter
        center.removeObserver(self)
        if newWindow != nil {
            center.addObserver(
                self, selector: #selector(displayChanged),
                name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    @objc private func displayChanged() {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            useStandardPanel?()
        } else {
            battery.invalidateAppearance()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayout = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard !bounds.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        frost?.frame = bounds
        frost?.configure(.panel(tip: tip), strength: model.prefs.panelFrost)
        glass.frame = bounds
        let shape = PanelBackdrop(tip: tip).path(in: bounds).cgPath
        clip.frame = glass.bounds
        var flip = CGAffineTransform(translationX: 0, y: bounds.height).scaledBy(x: 1, y: -1)
        clip.path = glass.isFlipped ? shape : shape.copy(using: &flip)
        rim.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 7 + PanelBackdrop.cornerRadius)
        rim.contentsScale = window?.backingScaleFactor ?? 2
        rim.lineWidth = 1 / rim.contentsScale
        rim.strokeColor =
            NSColor.black.withAlphaComponent(
                effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.38 : 0.21
            ).cgColor
        rim.path = shape
        battery.setFrameOrigin(CGPoint(x: 0, y: 7))
    }
}
