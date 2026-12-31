import AppKit
import SwiftUI
import BarSpaceCore

private final class IslandPanel: NSPanel {
    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, let island = contentView as? IslandTrackingView,
           island.handleShelfWheel(event, deliveredTo: self, from: event.window, at: event.locationInWindow) { return }
        super.sendEvent(event)
    }

    var acceptKey = false
    override var canBecomeKey: Bool { acceptKey }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

// On a glass panel a wheel gesture can reach the window behind the island.
// Give just the visible list a non-key surface underneath its existing controls.
private final class ShelfBacking: NSPanel {
    init(host: NSWindow, rect: NSRect) {
        super.init(contentRect: rect, styleMask: [.nonactivatingPanel, .borderless],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isRestorable = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        hasShadow = false
        hidesOnDeactivate = false
        level = host.level
        collectionBehavior = host.collectionBehavior
        backgroundColor = .black
        isOpaque = true
        alphaValue = 0.12
        contentView?.setAccessibilityElement(false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, let island = parent?.contentView as? IslandTrackingView,
           island.handleShelfWheel(event, deliveredTo: self, from: event.window, at: event.locationInWindow) { return }
        super.sendEvent(event)
    }
}

/// The unexpanded notch is a single black button. Keep the tracking and drop
/// target attached to the panel when the animated content first replaces it.
private final class IslandTrigger: NSButton {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.setFillColor(NSColor.black.cgColor)
        // Clip the top two corners above the menu bar. The compact shape
        // uses the same radius as IslandView, including its lower edge.
        let r = IslandView.compactNotchRadius
        let rect = CGRect(x: 0, y: -r, width: bounds.width, height: bounds.height + r)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
        context.fillPath()
    }
    override func accessibilityPerformPress() -> Bool {
        isEnabled && sendAction(action, to: target)
    }
}

final class IslandTrackingView: NSView {
    let rootView: IslandView
    private var trigger: IslandTrigger?
    private var hosting: NSHostingView<IslandView>?
    private var expansionSize: CGSize?

    init(rootView: IslandView) {
        self.rootView = rootView
        super.init(frame: .zero)
        wantsLayer = true
        // The compact trigger needs entry events before AppKit's first update.
        installTrackingAreaIfNeeded()
    }
    required init?(coder: NSCoder) { nil }

    func present() {
        guard hosting == nil else { return }
        let state = rootView.state
        if state.geometry?.notched == true && state.phase == .resting && !state.dropActive {
            if trigger == nil {
                let button = IslandTrigger(frame: bounds)
                button.wantsLayer = true
                button.autoresizingMask = [.width, .height]
                button.isBordered = false
                button.title = ""
                button.setAccessibilityLabel(IslandView.expandLabel)
                button.target = self
                button.action = #selector(activate)
                addSubview(button)
                trigger = button
            }
            return
        }
        trigger?.removeFromSuperview()
        trigger = nil
        let content = NSHostingView(rootView: rootView)
        content.sizingOptions = []
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        addSubview(content)
        hosting = content
    }
    @objc private func activate() { rootView.state.trigger?() }

    // Expanded content has a fixed width and a minimum height. During the
    // animation SwiftUI centers this stack inside the smaller window. Move
    // the same stack with the window, without proposing a new size every frame.
    func prepareResize(to size: CGSize, animated: Bool) {
        guard let hosting else { return }
        let state = rootView.state
        if #available(macOS 26, *), animated, state.phase.isOpen, !state.dropActive,
           state.geometry?.notched == true, window?.backingScaleFactor == 2, size.width > bounds.width {
            expansionSize = size
            hosting.autoresizingMask = []
            alignExpansion()
        } else if expansionSize != nil {
            finishExpansion()
        }
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        alignExpansion()
        scheduleShelfLayout()
    }

    private func alignExpansion() {
        guard let size = expansionSize else { return }
        if bounds.width >= size.width {
            finishExpansion()
            return
        }
        let height = max(bounds.height, size.height - IslandGeometry.expandedBottomInset)
        hosting?.frame = CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - height / 2,
                                width: size.width, height: height)
    }

    private func finishExpansion() {
        expansionSize = nil
        hosting?.autoresizingMask = [.width, .height]
        hosting?.frame = bounds
    }

    var movement: ((Bool) -> Void)?
    var offerShelf: (() -> Bool)?
    var receiveFiles: ((NSDraggingInfo) -> Bool)?
    var endOffer: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let plan = rootView.state.geometry, frame.width > plan.expanded.width,
           !plan.interactionFrame(in: frame).contains(point) { return nil }
        return super.hitTest(point)
    }

    private weak var shelfHeader: ShelfMarker?
    private weak var shelfRows: ShelfMarker? {
        didSet {
            if oldValue !== shelfRows {
                retireShelfBacking()
                scheduleShelfLayout()
            }
        }
    }
    private var backing: ShelfBacking?
    private var layoutPending = false
    private var gesture: ShelfGesture?

    private struct ShelfGesture {
        weak var list: NSScrollView?
        let group: ShelfGroup?
        let hit: CGPoint
        let time: TimeInterval
        let fingersEnded: Bool
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if window !== newWindow { retireShelfBacking() }
        super.viewWillMove(toWindow: newWindow)
    }

    func retireShelfBacking() {
        gesture = nil
        guard let plate = backing else { return }
        backing = nil
        plate.parent?.removeChildWindow(plate)
        plate.orderOut(nil)
        plate.close()
    }

    // Wait for SwiftUI to finish installing the document and sizing the clip.
    func scheduleShelfLayout() {
        guard shelfRows != nil, !layoutPending else { return }
        layoutPending = true
        DispatchQueue.main.async { [weak self] in
            self?.layoutPending = false
            self?.syncShelfBacking()
        }
    }

    private func liveShelf() -> (NSWindow, NSScrollView, ShelfGroup)? {
        let state = rootView.state
        guard let window, window.contentView === self, !window.ignoresMouseEvents,
              state.phase.isOpen, state.visible, !state.dropActive, state.geometry != nil,
              let hosting, hosting.superview === self, let rows = shelfRows, let group = rows.group,
              rows.isDescendant(of: hosting), !rows.isHiddenOrHasHiddenAncestor,
              let scroll = rows.enclosingScrollView, scroll.window === window,
              scroll.isDescendant(of: hosting), !scroll.visibleRect.isEmpty,
              IslandShelfLayout.acceptsWheel(rootView.model, selection: state.shelfGroup, rows: group)
        else { return nil }
        return (window, scroll, group)
    }

    private func shelfFrame(_ scroll: NSScrollView, in host: NSWindow) -> CGRect {
        let area = scroll.bounds.intersection(scroll.visibleRect)
        guard !area.isEmpty else { return .zero }
        return host.convertToScreen(scroll.convert(area, to: nil))
    }

    private var offscreenTest: Bool {
        #if BARSPACE_NATIVE_TESTS
        return rootView.model.testing && window?.isVisible == false
        #else
        return false
        #endif
    }

    func syncShelfBacking() {
        guard let (host, scroll, _) = liveShelf(), host.isVisible || offscreenTest,
              !host.isMiniaturized else { retireShelfBacking(); return }
        let rect = shelfFrame(scroll, in: host)
        guard !rect.isEmpty, host.frame.contains(rect) else { retireShelfBacking(); return }
        let plate = backing ?? ShelfBacking(host: host, rect: rect)
        backing = plate
        if plate.frame != rect { plate.setFrame(rect, display: false) }
        guard !offscreenTest else { return }
        if plate.parent == nil { host.addChildWindow(plate, ordered: .below) }
        if !plate.isVisible { plate.order(.below, relativeTo: host.windowNumber) }
    }

    #if BARSPACE_NATIVE_TESTS
    var testShelfBacking: NSWindow? { backing }
    #endif


    // SwiftUI can mount a new group's document before dismantling the old one.
    final class ShelfMarker: NSView {
        var header = false
        var group: ShelfGroup? {
            didSet {
                if oldValue != group, owner?.shelfRows === self {
                    owner?.retireShelfBacking()
                    owner?.scheduleShelfLayout()
                }
            }
        }
        private weak var owner: IslandTrackingView?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard let island = window?.contentView as? IslandTrackingView else { return }
            owner = island
            if header { island.shelfHeader = self }
            else { island.shelfRows = self }
        }

        func detach() {
            if owner?.shelfHeader === self { owner?.shelfHeader = nil }
            if owner?.shelfRows === self { owner?.shelfRows = nil }
            owner = nil
        }
    }

    // Dispatch only between this panel and its own backing. A trackpad sequence
    // can switch windows or lose its source during inertia. Keep its original hit
    // in host coordinates, rechecking the live document and bounds on every step.
    func handleShelfWheel(_ event: NSEvent, deliveredTo recipient: NSWindow? = nil,
                          from source: NSWindow?, at location: NSPoint) -> Bool {
        guard event.type == .scrollWheel else { return false }
        let previous = gesture
        gesture = nil
        guard let (host, scroll, group) = liveShelf(), let plan = rootView.state.geometry,
              host.isVisible || offscreenTest else { return false }
        let target = recipient ?? host
        if target !== host || (source != nil && source !== host) {
            guard let plate = backing, target === host || target === plate,
                  source == nil || source === host || source === plate,
                  offscreenTest || (plate.parent === host && plate.isVisible),
                  plate.frame == shelfFrame(scroll, in: host) else { return false }
        }
        let phase = event.phase, inertia = event.momentumPhase
        let now = event.timestamp > 0 ? event.timestamp : ProcessInfo.processInfo.systemUptime
        let phased = !phase.isEmpty || !inertia.isEmpty
        let cancelled = phase.contains(.cancelled) || inertia.contains(.cancelled)
        let continuing = phased && !phase.contains(.began) && !phase.contains(.mayBegin)
        let point: NSPoint
        if continuing {
            // A changed or momentum event cannot start a new gesture after
            // switching groups, detaching a document, cancelling or timing out.
            guard let previous, previous.list === scroll, previous.group == group,
                  now >= previous.time, now - previous.time < 0.55,
                  !previous.fingersEnded || !inertia.isEmpty else { return false }
            point = previous.hit
        } else if let source {
            point = source === host ? location : host.convertPoint(fromScreen: source.convertPoint(toScreen: location))
        } else { return false }
        guard plan.interactionFrame(in: bounds).contains(convert(point, from: nil)) else { return false }
        func containsPointer(_ view: NSView) -> Bool {
            view.bounds.intersection(view.visibleRect).contains(view.convert(point, from: nil))
        }
        if !containsPointer(scroll) {
            guard continuing || (target === host && source === host), let header = shelfHeader,
                  header.group == group, let hosting, header.isDescendant(of: hosting),
                  !header.isHiddenOrHasHiddenAncestor, containsPointer(header) else { return false }
        }
        if phased && !cancelled && !inertia.contains(.ended) {
            gesture = ShelfGesture(list: scroll, group: group, hit: point, time: now,
                                   fingersEnded: phase.contains(.ended) || !inertia.isEmpty)
        }
        if cancelled { return true }
        // A SwiftUI scroll view can ignore phased events forwarded from sendEvent.
        // Move its existing viewport once per delta, including system momentum.
        // Keep the event here even at a boundary or on a zero-delta phase change.
        let distance = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : scroll.verticalLineScroll)
        guard distance.isFinite, distance != 0 else { return true }
        let clip = scroll.contentView
        var proposed = clip.bounds
        proposed.origin.y += clip.isFlipped ? -distance : distance
        let origin = clip.constrainBoundsRect(proposed).origin
        if origin != clip.bounds.origin {
            clip.scroll(to: origin)
            scroll.reflectScrolledClipView(clip)
        }
        return true
    }

    private func acceptsLocation(_ sender: NSDraggingInfo) -> Bool {
        guard let plan = rootView.state.geometry, bounds.width > plan.expanded.width else { return true }
        return plan.interactionFrame(in: bounds).contains(convert(sender.draggingLocation, from: nil))
    }

    // A drag can cross the decorative margin without leaving the window.
    // AppKit may only send draggingUpdated when it reaches the body again.
    private func updateOffer(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard acceptsLocation(sender), ShelfDrop.supports(sender) else {
            if rootView.state.dropActive { endOffer?() }
            return []
        }
        return rootView.state.dropActive || offerShelf?() == true ? .copy : []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { updateOffer(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { updateOffer(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { endOffer?() }
    override func draggingEnded(_ sender: NSDraggingInfo) { endOffer?() }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard rootView.state.dropActive, acceptsLocation(sender), ShelfDrop.supports(sender) else { endOffer?(); return false }
        return true
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard rootView.state.dropActive, acceptsLocation(sender) else { endOffer?(); return false }
        return receiveFiles?(sender) == true
    }
    private var area: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        installTrackingAreaIfNeeded()
        scheduleShelfLayout()
    }

    private func installTrackingAreaIfNeeded() {
        // inVisibleRect adapts as the panel animates. Replacing this area while
        // the pointer is stationary loses the subsequent mouseExited event.
        guard area == nil else { return }
        let region = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                    owner: self, userInfo: nil)
        area = region
        addTrackingArea(region)
    }
    override func mouseEntered(with event: NSEvent) { movement?(true) }
    override func mouseExited(with event: NSEvent) { movement?(false) }
}

@MainActor final class IslandController {
    var jump: ((PanelRoute, MenuAnchor) -> Void)?
    private let model: AppModel
    private let state = IslandPresentation()
    private var panel: IslandPanel?
    private var targetFrame: CGRect?
    private var wings: IslandPanel?
    private var wingTargets: [IslandPanel] = []
    private(set) var pressedWingRow: IslandSlot?
    var wingColumnsChanged: ((CGRect, CGRect) -> Void)?
    var detailPresented = false {
        didSet { if detailPresented && !oldValue { collapse() } }
    }
    var hoverEnabled: Bool { !detailPresented && model.prefs.island.hover }

    func containsWing(at point: CGPoint) -> Bool {
        wingTargets.contains { !$0.ignoresMouseEvents && $0.frame.contains(point) }
    }

    private var lastWings: IslandGeometry?
    private var lastRates: [String] = []
    private var previousLeft: [IslandContent] = []
    private var previousRight: [IslandContent] = []
    private var display: NSScreen?
    private var waitingForMenu = false
    private var presentationObservation: NSKeyValueObservation?
    var anchor: MenuAnchor? {
        #if BARSPACE_NATIVE_TESTS
        if model.testing, !suppressed, let plan = state.geometry, let screen = NSScreen.screens.first {
            return MenuAnchor(screen: screen, column: state.wingAnchor ?? plan.anchor)
        }
        #endif
        guard !suppressed, model.prefs.island.enabled, panel?.isVisible == true,
              let screen = display, let plan = state.geometry, screen.frame == plan.screen,
              NSScreen.screens.contains(screen) else { return nil }
        return MenuAnchor(screen: screen, column: state.wingAnchor ?? plan.anchor)
    }
    private var delayed: Task<Void, Never>?
    private var hoverGuard: Task<Void, Never>?
    private var relayout: Task<Void, Never>?
    private var removeNotice: Task<Void, Never>?
    private var screenshotTask: Task<Void, Never>?
    private var flight: ScreenshotFlight?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var suppressUntilExit = false
    private var wasMouseInside = false
    var suppressed = false {
        didSet {
            guard oldValue != suppressed else { return }
            if suppressed { hide() } else { layout() }
        }
    }

    init(_ model: AppModel) {
        self.model = model
        state.trigger = { [weak self] in self?.togglePin() }
        state.dismiss = { [weak self] in self?.collapse() }
        state.pinShelf = { [weak self] in
            guard let self, self.state.phase == .open, !self.state.dropActive else { return }
            self.setPhase(.pinned)
        }
        state.resizeShelf = { [weak self] in
            guard let self, self.state.phase.isOpen, !self.state.dropActive,
                  let frame = self.state.panelFrame(for: self.model) else { return }
            if self.targetFrame != frame { self.resize(to: frame, animated: true) }
            (self.panel?.contentView as? IslandTrackingView)?.scheduleShelfLayout()
        }
        state.jump = { [weak self] route in
            guard let self, let anchor = self.anchor else { return }
            self.jump?(route, anchor)
        }
    }

    func scheduleLayout() {
        relayout?.cancel()
        relayout = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(230))
            if !Task.isCancelled { self?.layout() }
        }
    }

    func layout() {
        waitingForMenu = false
        let settings = model.prefs.island
        guard settings.enabled else {
            presentationObservation = nil
            setStatus(L10n.text("UI.island.off"))
            hide()
            return
        }
        guard !suppressed else { hide(); return }
        if presentationObservation == nil {
            // Reading the global presentation options on every sample asks
            // the system about the active app, even on an unchanged desktop.
            presentationObservation = NSApp.observe(\.currentSystemPresentationOptions) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    guard let self, self.presentationObservation != nil, !self.suppressed else { return }
                    self.layout()
                }
            }
        }
        let builtIn = NSScreen.screens.first { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(number.uint32Value) != 0
        }
        guard let screen = builtIn ?? NSScreen.main else { setStatus(L10n.text("UI.island.noDisplay")); hide(); return }
        display = screen
        let options = NSApp.currentSystemPresentationOptions
        if options.contains(.fullScreen) || options.contains(.hideMenuBar) ||
            screen.visibleFrame.maxY >= screen.frame.maxY - 1 {
            waitingForMenu = true
            setStatus(L10n.text("UI.island.paused"))
            hide()
            return
        }
        let left = model.prefs.islandReadings(\.leftReadings)
        let right = model.prefs.islandReadings(\.rightReadings)
        let plan = IslandGeometry(screen: screen.frame, topInset: screen.safeAreaInsets.top,
            leading: screen.auxiliaryTopLeftArea, trailing: screen.auxiliaryTopRightArea,
            leftCount: left.count, rightCount: right.count, showMetrics: !model.prefs.islandItems.isEmpty,
            menuBarBottom: screen.visibleFrame.maxY)
            .sizingReadings(model, left: left, right: right)
        if model.islandHasNotch != plan.notched { model.islandHasNotch = plan.notched }
        guard plan.notched || settings.allowWithoutNotch else {
            setStatus(L10n.text("UI.island.noNotch"))
            hide()
            return
        }
        setStatus(plan.notched ? L10n.text("UI.island.notched") : L10n.text("UI.island.overlay"))
        let shelfEnabled = model.prefs.action(.shelf, at: .islandDrop) == .acceptFiles
        if let content = preparePanel().contentView as? IslandTrackingView {
            if shelfEnabled { content.registerForDraggedTypes([.fileURL]) }
            else {
                content.unregisterDraggedTypes()
                state.dropActive = false
            }
        }
        if state.left != left { state.left = left }
        if state.right != right { state.right = right }
        lastRates = fittedRates()
        if state.geometry != plan {
            if screenshotTask != nil || state.phase == .screenshot { collapse() }
            state.geometry = plan
        }
        if model.prefs.action(.shelf, at: .island) != .shelf,
           screenshotTask != nil || state.phase == .screenshot { collapse() }
        if case .notice(let info) = state.phase, !info.allowed(in: model.prefs) { collapse() }
        if !settings.hover && state.phase == .open { collapse() }
        position(animated: false)
    }

    private func setStatus(_ text: String) { if model.islandInfo != text { model.islandInfo = text } }

    /// Build the panel without ordering it front or changing the key window.
    func preparePanel() -> NSPanel {
        if let panel { return panel }
        let window = IslandPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
                                 backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        window.hasShadow = false
        window.title = L10n.format("UI.window.title", L10n.text("App.name"), L10n.text("UI.island.title"))
        window.acceptsMouseMovedEvents = true
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        let content = IslandTrackingView(rootView: IslandView(model: model, state: state))
        content.movement = { [weak self] entered in self?.moved(entered) }
        content.offerShelf = { [weak self] in
            guard let self, !self.suppressed, !self.detailPresented,
                  self.model.prefs.action(.shelf, at: .islandDrop) == .acceptFiles else { return false }
            self.delayed?.cancel()
            self.removeNotice?.cancel()
            self.cancelScreenshot()
            self.state.beginFileOffer()
            self.position(animated: false)
            return true
        }
        content.endOffer = { [weak self] in
            guard let self, self.state.dropActive else { return }
            self.state.dropActive = false
            self.position(animated: false)
        }
        content.receiveFiles = { [weak self] info in
            guard let self, self.state.dropActive else { return false }
            guard !self.suppressed, self.model.prefs.action(.shelf, at: .islandDrop) == .acceptFiles else {
                self.state.dropActive = false
                self.position(animated: false)
                return false
            }
            let success = ShelfDrop.receive(info, in: self.model.shelf)
            if success { self.state.shelfGroup = .saved }
            self.state.dropActive = false
            // Stay open for the result, including a rejection from the store.
            if self.state.phase == .pinned { self.position(animated: false) }
            else { self.setPhase(.pinned) }
            return success
        }
        window.contentView = content
        panel = window
        return window
    }

    func refresh() {
        guard !suppressed, model.prefs.island.enabled else { return }
        // The menu bar frame can lag behind the presentation change.
        if waitingForMenu {
            if !NSApp.currentSystemPresentationOptions.contains(.fullScreen) { layout() }
            return
        }
        if wings?.isVisible == true || !state.left.isEmpty || !state.right.isEmpty { updateWings() }
    }

    private var interactionFrame: CGRect? {
        guard let panel, let plan = state.geometry else { return nil }
        return plan.interactionFrame(in: panel.frame)
    }

    private func moved(_ entered: Bool) {
        guard !suppressed, !state.dropActive, let panel, panel.isVisible else { return }
        let inside = interactionFrame?.contains(NSEvent.mouseLocation) == true
        if !entered && inside { return }
        wasMouseInside = entered
        if !entered { suppressUntilExit = false }
        delayed?.cancel()
        if entered && hoverEnabled && !suppressUntilExit && state.phase == .resting {
            delayed = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled, let self, self.wasMouseInside,
                      self.interactionFrame?.contains(NSEvent.mouseLocation) == true,
                      self.state.phase == .resting, self.hoverEnabled else { return }
                self.setPhase(.open)
            }
        } else if !entered && state.phase == .open {
            delayed = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(330))
                guard !Task.isCancelled, let self, self.state.phase == .open,
                      self.interactionFrame?.contains(NSEvent.mouseLocation) == false else { return }
                self.collapse()
            }
        }
    }

    @discardableResult func openPinned() -> Bool {
        guard !detailPresented else { return false }
        layout()
        guard panel?.isVisible == true, !suppressed else { return false }
        setPhase(.pinned)
        return true
    }
    private func togglePin() {
        // Shelf detail intentionally survives ordinary outside clicks for file drops.
        if detailPresented { model.actions?.hidePanel() }
        guard !detailPresented, panel?.isVisible == true else { return }
        if state.phase == .pinned {
            if hoverEnabled && interactionFrame?.contains(NSEvent.mouseLocation) == true {
                setPhase(.open)
            } else { collapse() }
        } else { _ = openPinned() }
    }
    func collapse() {
        cancelScreenshot()
        delayed?.cancel()
        removeNotice?.cancel()
        if state.dropActive {
            state.dropActive = false
            position(animated: false)
        }
        guard state.phase != .resting else { return }
        suppressUntilExit = state.geometry?.compact.contains(NSEvent.mouseLocation) == true
        setPhase(.resting)
    }

    /// Never leave a thumbnail in the next capture. Do not disturb a pinned panel or a different notice.
    func dismissScreenshotFeedback() {
        guard state.phase == .screenshot else { return }
        panel?.orderOut(nil)
        setPhase(.resting)
        panel?.contentView?.displayIfNeeded()
    }

    private func cancelScreenshot() {
        screenshotTask?.cancel()
        screenshotTask = nil
        flight?.stop()
        flight = nil
        state.savedThumbnail = nil
        state.savedID = nil
    }

    private func canPresent(_ id: UUID, from origin: ScreenshotOrigin) -> Bool {
        guard !suppressed, !detailPresented, panel?.isVisible == true, !model.updates.preparing,
              model.prefs.island.enabled, model.prefs.action(.shelf, at: .island) == .shelf,
              !state.dropActive, state.phase == .resting || state.phase == .screenshot,
              let display, origin.matches(display), NSScreen.screens.contains(display) else { return false }
        return model.shelf.items.contains { $0.id == id && $0.isPinned && $0.kind == .image }
    }

    /// Return false to leave feedback to the plugin. No clipboard write ever waits for animation.
    func presentScreenshot(_ item: ShelfItem, from origin: ScreenshotOrigin) -> Bool {
        let id = item.id
        guard canPresent(id, from: origin), let plan = state.geometry,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return false }
        dismissScreenshotFeedback()
        // Acknowledge the committed save now, even if the next user action interrupts decoding.
        state.savedID = id
        setPhase(.screenshot)
        let target = CGPoint(x: plan.message.midX, y: plan.message.minY + 23)
        screenshotTask = Task { [weak self] in
            let image = await item.thumbnail()
            guard !Task.isCancelled, let self else { return }
            guard self.canPresent(id, from: origin) else { self.dismissScreenshotFeedback(); return }
            let finish = { [weak self] in
                guard let self else { return }
                self.flight?.stop()
                self.flight = nil
                self.screenshotTask = nil
                guard self.canPresent(id, from: origin) else { self.dismissScreenshotFeedback(); return }
                self.state.savedThumbnail = image
                self.removeNotice = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(1350))
                    guard !Task.isCancelled, let self, self.state.phase == .screenshot else { return }
                    self.collapse()
                }
            }
            guard let image, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { finish(); return }
            let flight = ScreenshotFlight(image: image, path: ScreenshotTrajectory(source: origin.rect, destination: target))
            self.flight = flight
            flight.start(while: { [weak self] in
                guard let self, self.state.savedID == id else { return false }
                return self.model.shelf.items.contains { $0.id == id && $0.isPinned }
            }, arrived: finish)
            // A disconnected display may stop delivering frames entirely.
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled, self.flight === flight { finish() }
        }
        return true
    }

    func present(_ event: IslandNotice) {
        guard !suppressed, !detailPresented, state.acceptsNotice, event.allowed(in: model.prefs),
              panel?.isVisible == true else { return }
        setPhase(.notice(event))
        removeNotice = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2400))
            guard !Task.isCancelled, let self, self.state.acceptsNotice,
                  self.state.phase == .notice(event) else { return }
            self.collapse()
        }
    }

    private func setPhase(_ phase: IslandPhase) {
        guard !suppressed, panel != nil, state.phase != phase else { return }
        if phase != .screenshot { cancelScreenshot() }
        delayed?.cancel()
        removeNotice?.cancel()
        if model.prefs.island.feedback && phase.isOpen && !state.phase.isOpen && !model.testing {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        let wasOpen = state.phase.isOpen
        state.phase = phase
        if !phase.isOpen { state.dropActive = false; state.shelfGroup = nil }
        model.islandExpanded = phase.isOpen
        hoverGuard?.cancel()
        if phase == .open { monitorOpenHover() }
        if !phase.isOpen { state.visible = false }
        position(animated: true)
        if phase.isOpen && !wasOpen {
            let ease = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            withAnimation(ease ? nil : .easeOut(duration: 0.17).delay(0.04)) { state.visible = true }
        }
    }

    /// A direct jump from the physical camera to another window can skip an exit
    /// during a resize. Limit this check to the lifetime of an unpinned expansion.
    private func monitorOpenHover() {
        hoverGuard = Task { [weak self] in
            var outsideSince: TimeInterval?
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(115), tolerance: .milliseconds(15))
                guard !Task.isCancelled, let self, self.state.phase == .open, !self.suppressed,
                      let window = self.panel, window.isVisible else { return }
                if self.state.dropActive ||
                    self.interactionFrame?.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation) == true {
                    outsideSince = nil
                } else {
                    let now = ProcessInfo.processInfo.systemUptime
                    if let since = outsideSince, now - since >= 0.32 {
                        self.collapse()
                        return
                    }
                    if outsideSince == nil { outsideSince = now }
                }
            }
        }
    }

    private func position(animated: Bool) {
        guard let panel, !suppressed, let frame = state.panelFrame(for: model) else { return }
        let content = panel.contentView as? IslandTrackingView
        if !state.phase.isOpen || state.dropActive { content?.retireShelfBacking() }
        content?.present()
        resize(to: frame, animated: animated)
        panel.hasShadow = state.phase.isOpen
        panel.acceptKey = state.phase == .pinned
        if !panel.isVisible { panel.orderFrontRegardless() }
        content?.scheduleShelfLayout()
        if panel.acceptKey { panel.makeKey() }
        else if panel.isKeyWindow { panel.resignKey() }
        if state.phase.isOpen { observe() } else { removeMonitors() }
        updateWings()
    }

    private func resize(to frame: CGRect, animated: Bool) {
        guard let panel, !suppressed else { return }
        targetFrame = frame
        let animate = animated && panel.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        (panel.contentView as? IslandTrackingView)?.prepareResize(to: frame.size, animated: animate)
        if panel.frame != frame {
            if animate {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = state.phase == .resting ? 0.14 : 0.2
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().setFrame(frame, display: true)
                } completionHandler: { [weak panel] in
                    Task { @MainActor [weak panel] in
                        (panel?.contentView as? IslandTrackingView)?.scheduleShelfLayout()
                    }
                }
            } else { panel.setFrame(frame, display: true) }
        }
    }

    private func updateWings() {
        guard panel?.isVisible == true else { hideWings(); return }
        for window in prepareWings(at: NSEvent.mouseLocation) where !window.isVisible {
            window.orderFrontRegardless()
        }
    }

    private func fittedRates() -> [String] {
        guard model.prefs.islandSizing.networkWidth == .fitted else { return [] }
        return (state.left + state.right).compactMap { item in
            guard item.followsSpeed else { return nil }
            return model.readings.string(item.field, mode: item.unit == .compact ? .compact : .full)
        }
    }

    /// Prepare without ordering windows or sampling the pointer in interactive mode.
    func prepareWings(at cursor: @autoclosure () -> CGPoint) -> [NSPanel] {
        guard var region = state.geometry, !suppressed, !state.dropActive, state.phase == .resting,
              model.prefs.island.enabled, !state.left.isEmpty || !state.right.isEmpty else {
            hideWings()
            return []
        }
        // Reuse the display plan. Sampling must not query the frontmost app,
        // change the centre panel, or interrupt an expanded island or notice.
        let rates = fittedRates()
        if rates != lastRates {
            lastRates = rates
            region = region.sizingReadings(model, left: state.left, right: state.right)
            if state.geometry != region { state.geometry = region }
        }
        let avoids = model.prefs.islandAvoidsMenu
        if avoids {
            let point = cursor()
            if region.compactSurface.insetBy(dx: -10, dy: -4).contains(point) && !region.trigger.contains(point) {
                hideWings()
                return []
            }
        }
        let window = wings ?? wingPanel(frame: region.compactSurface, passive: true)
        wings = window
        let rebuild = previousLeft != state.left || previousRight != state.right ||
            lastWings?.trigger != region.trigger || avoids != wingTargets.isEmpty
        if rebuild || lastWings != region {
            let view = IslandWings(model: model, left: state.left, right: state.right,
                                   geometry: region, hasNativeButtons: !avoids)
            if let host = window.contentView as? NSHostingView<IslandWings> {
                host.rootView = view
            } else {
                let host = NSHostingView(rootView: view)
                host.sizingOptions = []
                window.contentView = host
            }
            window.setFrame(region.compactSurface, display: true)
            if rebuild { retireTargets() }
            if !avoids {
                let left = CGRect(x: region.compact.minX, y: region.compact.minY,
                                  width: region.left, height: region.compact.height)
                let right = CGRect(x: region.trigger.maxX, y: region.compact.minY,
                                   width: region.right, height: region.compact.height)
                if rebuild {
                    addTargets(state.left, column: left, key: \.leftReadings)
                    addTargets(state.right, column: right, key: \.rightReadings)
                } else {
                    // A rate changed width. Preserve the hovered/pressed native row.
                    if !state.left.isEmpty { wingTargets.first?.setFrame(left, display: true) }
                    if !state.right.isEmpty { wingTargets.last?.setFrame(right, display: true) }
                }
                if detailPresented { wingColumnsChanged?(left, right) }
            }
            lastWings = region
            previousLeft = state.left
            previousRight = state.right
        }
        return [window] + wingTargets
    }

    private func wingPanel(frame: CGRect, passive: Bool) -> IslandPanel {
        let window = IslandPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        window.title = L10n.format("UI.window.title", L10n.text("App.name"), L10n.text("UI.island.readings"))
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = passive
        window.level = passive ? .statusBar : .init(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        return window
    }

    // A transparent view returning nil from hitTest cannot forward clicks to
    // another app. Keep the centre, empty sides and decorative arcs physically
    // outside the two input windows. AppKit's y axis runs from bottom to top.
    private func addTargets(_ items: [IslandContent], column: CGRect, key: KeyPath<Preferences, [IslandContent]>) {
        guard !items.isEmpty, !column.isEmpty else { return }
        let window = wingPanel(frame: column, passive: false)
        let height = column.height / CGFloat(items.count)
        for (index, item) in items.enumerated() {
            let rect = CGRect(x: 0, y: CGFloat(items.count - 1 - index) * height, width: column.width, height: height)
            let button = IslandWingButton(frame: rect, model: model, item: item) { [weak self, weak window] in
                guard let self, let window, !self.suppressed, !self.state.dropActive, self.state.phase == .resting,
                      !self.model.prefs.islandAvoidsMenu, self.model.prefs.islandReadings(key) == items else { return false }
                // Network readings can resize a window between presses on the same row.
                self.pressedWingRow = IslandSlot(side: key == \.leftReadings ? .left : .right, index: index)
                defer { self.pressedWingRow = nil }
                self.state.openReading(item.plugin, column: window.frame)
                return true
            }
            button.autoresizingMask = [.width]
            window.contentView?.addSubview(button)
        }
        wingTargets.append(window)
    }

    private func retireTargets() {
        for target in wingTargets {
            target.ignoresMouseEvents = true
            target.contentView = nil
            target.close()
        }
        wingTargets.removeAll()
    }

    private func hideWings() {
        // A mode switch may hide the drawing before it can restore its AX labels.
        if !wingTargets.isEmpty { lastWings = nil }
        retireTargets()
        if wings?.isVisible == true { wings?.orderOut(nil) }
    }

    private func observe() {
        guard localMonitor == nil else { return }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) {
            [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 { self.collapse(); return nil }
            } else if event.window !== self.panel &&
                        !(event.window is ShelfBacking && event.window?.parent === self.panel) {
                self.collapse()
            }
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in self?.collapse()
        }
    }
    private func removeMonitors() {
        if let localMonitor { NSEvent.removeMonitor(localMonitor); self.localMonitor = nil }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor); self.globalMonitor = nil }
    }

    private func hide() {
        cancelScreenshot()
        hoverGuard?.cancel()
        delayed?.cancel()
        removeNotice?.cancel()
        removeMonitors()
        state.visible = false
        state.dropActive = false
        state.phase = .resting
        model.islandExpanded = false
        wasMouseInside = false
        hideWings()
        (panel?.contentView as? IslandTrackingView)?.retireShelfBacking()
        panel?.orderOut(nil)
        targetFrame = nil
        display = nil
        state.geometry = nil
        state.left = []
        state.right = []
        lastWings = nil
        wings?.contentView = nil
    }
    func stop() {
        presentationObservation = nil
        relayout?.cancel()
        hide()
        wings?.close()
        wings = nil
        panel?.close()
        panel = nil
    }
}
