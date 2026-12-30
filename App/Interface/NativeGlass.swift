import AppKit
import SwiftUI

@available(macOS 26.0, *)
extension Shape {
    /// Fade only the glass. Hiding the background from accessibility can also
    /// hide the enclosing scroll area on macOS.
    @ViewBuilder func islandGlass(opacity: Int) -> some View {
        if opacity > 0 {
            let fraction = Double(opacity) / 100
            Color.clear.glassEffect(.regular, in: self)
                .opacity(fraction)
                .overlay(fill(.black.opacity(0.61 * fraction)))
                .allowsHitTesting(false)
        } else {
            Color.clear.allowsHitTesting(false)
        }
    }
}

/// A separate material samples the windows behind the host. Never blur the
/// foreground or multiply this layer by the Regular glass opacity.
@available(macOS 26, *)
final class WindowFrost: NSVisualEffectView {
    enum Outline: Equatable {
        case panel(tip: CGFloat?)
        case island(reach: CGFloat)

        func path(in rect: CGRect) -> CGPath {
            switch self {
            case .panel(let tip): PanelBackdrop(tip: tip).path(in: rect).cgPath
            case .island(let reach): IslandOutline(reach: reach).path(in: rect).cgPath
            }
        }
    }

    private(set) var outline: Outline?
    private var maskSize: CGSize = .zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        blendingMode = .behindWindow
        state = .active
        material = .menu
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(_ shape: Outline, strength: Int) {
        let amount = CGFloat(strength) / 100
        if alphaValue != amount { alphaValue = amount }
        guard shape != outline else { return }
        outline = shape
        if case .island = shape { appearance = NSAppearance(named: .darkAqua) }
        else { appearance = nil }
        maskSize = .zero
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard let outline, !bounds.isEmpty, bounds.size != maskSize else { return }
        maskSize = bounds.size
        // Clip the actual behind-window material too, including the popover
        // tip and the concave shoulders at the sides of the camera.
        let path = outline.path(in: CGRect(origin: .zero, size: maskSize))
        maskImage = NSImage(size: maskSize, flipped: true) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.addPath(path)
            cg.setFillColor(NSColor.black.cgColor)
            cg.fillPath()
            return true
        }
    }
}

@available(macOS 26, *)
struct FrostBackground: NSViewRepresentable {
    let outline: WindowFrost.Outline
    let strength: Int

    func makeNSView(context: Context) -> WindowFrost { WindowFrost(frame: .zero) }
    func updateNSView(_ view: WindowFrost, context: Context) {
        view.configure(outline, strength: strength)
    }
}
