import AppKit
import SwiftUI
import BarSpaceCore

private final class DetailPanel: NSPanel {
    let navigation = SettingsNavigation()
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func sendEvent(_ event: NSEvent) {
        navigation.update(event.type, keyCode: event.type == .keyDown ? event.keyCode : nil)
        super.sendEvent(event)
    }
}

@MainActor final class PanelController {
    private let model: AppModel
    private var window: DetailPanel?
    private let size = PanelSize()
    private var installation = 0
    private var pendingCableResize: Task<Void, Never>?
    private var local: Any?
    private var global: Any?
    private var focus: NSObjectProtocol?
    private(set) var origin: MenuAnchor?
    var isVisible: Bool { window?.isVisible == true }
    // A file drag begins with a press in Finder. Keep its destination available
    // until the user explicitly closes it, switches tools or presses Escape.
    var staysForFileDrop: Bool { model.panel == .detail(.shelf) && model.prefs.isEnabled(.shelf) }
    var onDismiss: (() -> Void)?
    var insideStatus: ((CGPoint) -> Bool)?

    init(_ model: AppModel) { self.model = model }

    func show(_ route: PanelRoute, anchor: MenuAnchor) {
        let panel = prepare(route, anchor: anchor)
        panel.orderFrontRegardless()
        panel.makeKey()
        observeIfNeeded()
    }

    /// Construct, measure and place the content before presenting it or acquiring
    /// any input monitors. This step can also be inspected completely offscreen.
    func prepare(_ route: PanelRoute, anchor: MenuAnchor) -> NSPanel {
        // Release AppKit's temporary layout objects before rendering the
        // first visible frame. Keep the assembled panel owned by the controller.
        autoreleasepool { assemble(route, anchor: anchor) }
    }

    private func assemble(_ route: PanelRoute, anchor: MenuAnchor) -> NSPanel {
        installation &+= 1
        pendingCableResize?.cancel()
        pendingCableResize = nil
        let panel = window ?? makePanel()
        window = panel
        origin = anchor
        model.panel = route
        panel.title = L10n.format("UI.window.title", L10n.text("App.name"), route.title)
        if #available(macOS 26, *), route == .detail(.battery),
           let native = NativeBatteryRoot(model: model, fits: { fits($0, at: anchor) }) {
            native.useStandardPanel = { [weak self, weak native] in
                guard let self, let native, let window = self.window,
                      window.contentView === native, self.model.panel == route else { return }
                self.installStandardPanel(route, in: window)
            }
            native.heightChanged = { [weak self, weak native] height in
                guard let self, let native, self.window?.contentView === native else { return }
                guard let anchor = self.origin, self.fits(height, at: anchor) else {
                    native.useStandardPanel?()
                    return
                }
                self.resize(height)
            }
            resize(native.panelHeight)
            native.tip = size.tip
            panel.contentView = native
            native.layoutSubtreeIfNeeded()
            panel.makeFirstResponder(native.battery)
        } else {
            installStandardPanel(route, in: panel)
        }
        return panel
    }

    private func installStandardPanel(_ route: PanelRoute, in panel: DetailPanel) {
        let installed = installation
        var initialHeight: CGFloat?
        var measuring = true
        let body = PanelView(model: model, size: size, route: route, navigation: panel.navigation) { [weak self] value in
            guard self?.installation == installed, self?.model.panel == route else { return }
            if measuring {
                initialHeight = value
            } else if route == .detail(.cables) {
                // AppKit can synchronously lay out the hosting view during
                // setFrame. Leave SwiftUI's measurement pass before resizing.
                self?.pendingCableResize?.cancel()
                self?.pendingCableResize = Task { @MainActor [weak self] in
                    guard !Task.isCancelled, let self, self.installation == installed,
                          self.model.panel == route else { return }
                    self.pendingCableResize = nil
                    self.resize(value)
                }
            } else {
                self?.resize(value)
            }
        }
        // Measure the real content before ordering the window in. Its geometry
        // callback reports the unconstrained height inside the scroll view.
        let view = NSHostingView(rootView: body)
        view.sizingOptions = []
        resize(size.height)
        panel.contentView = view
        view.layoutSubtreeIfNeeded()
        measuring = false
        if let initialHeight { resize(initialHeight) }
    }

    private func fits(_ height: CGFloat, at anchor: MenuAnchor) -> Bool {
        let desired = CGSize(width: 400, height: height)
        return PopoverPlacement(anchor: anchor.column, panel: desired,
                                visible: anchor.screen.visibleFrame).frame.size == desired
    }

    func reposition(_ anchor: MenuAnchor) {
        origin = anchor
        if #available(macOS 26, *), let native = window?.contentView as? NativeBatteryRoot,
           !fits(native.panelHeight, at: anchor) {
            native.useStandardPanel?()
            return
        }
        resize(size.height)
    }

    private func resize(_ value: CGFloat) {
        guard let panel = window, let origin, value > 20, value.isFinite else { return }
        // Retain the intrinsic height for scrolling. Bound only the cable
        // window, including on a screen change or a new plug while open.
        let viewport = model.panel == .detail(.cables) ? min(value, 560) : value
        let result = PopoverPlacement(anchor: origin.column, panel: .init(width: 400, height: viewport),
                                      visible: origin.screen.visibleFrame)
        let pointer = origin.pointsToItem ? result.arrowX : nil
        if size.tip != pointer { size.tip = pointer }
        if #available(macOS 26, *), let root = panel.contentView as? NativeBatteryRoot {
            root.tip = pointer
        }
        if size.height != value { size.height = value }
        if size.maximum != result.frame.height { size.maximum = result.frame.height }
        if panel.frame != result.frame {
            panel.setFrame(result.frame, display: false)
            panel.invalidateShadow()
        }
    }

    func close() {
        installation &+= 1
        pendingCableResize?.cancel()
        pendingCableResize = nil
        guard let panel = window else { return }
        if let local { NSEvent.removeMonitor(local); self.local = nil }
        if let global { NSEvent.removeMonitor(global); self.global = nil }
        if let focus { NotificationCenter.default.removeObserver(focus); self.focus = nil }
        origin = nil
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
        window = nil
        model.panel = nil
        onDismiss?()
    }

    private func makePanel() -> DetailPanel {
        let window = DetailPanel(contentRect: .init(x: 0, y: 0, width: 400, height: 350),
                                 styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        window.level = .popUpMenu
        window.backgroundColor = .clear
        window.isOpaque = false
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.hasShadow = true
        window.animationBehavior = .none
        window.collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        return window
    }

    func dismissIfOutside(at point: CGPoint) {
        guard !staysForFileDrop, insideStatus?(point) != true else { return }
        close()
    }

    private func observeIfNeeded() {
        guard local == nil else { return }
        local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) {
            [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53, self.window?.isKeyWindow == true {
                    guard !event.isARepeat else { return nil }
                    if #available(macOS 26, *), let root = self.window?.contentView as? NativeBatteryRoot,
                       root.battery.cancelPendingEdit() { return nil }
                    self.close()
                    return nil
                }
            } else if event.window !== self.window {
                self.dismissIfOutside(at: NSEvent.mouseLocation)
            }
            return event
        }
        global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) {
            [weak self] _ in
            self?.dismissIfOutside(at: NSEvent.mouseLocation)
        }
        focus = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
                                                        object: window, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.window?.isKeyWindow == false else { return }
                self.dismissIfOutside(at: NSEvent.mouseLocation)
            }
        }
    }
}
