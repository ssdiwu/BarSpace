import AppKit
import BarSpaceCore

extension MenuGeometry {
    /// Use the same image-only cell rect that AppKit draws, including pixel rounding.
    /// During a resize the button can still hold the previous image.
    @MainActor func artwork(in button: NSStatusBarButton) -> CGRect {
        if let rect = button.cell?.imageRect(forBounds: button.bounds), rect.size == size { return rect }
        return CGRect(x: button.bounds.midX - size.width / 2, y: button.bounds.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    func anchor(_ cell: Cell?, in area: CGRect) -> CGRect {
        guard let cell else { return area }
        return cell.frame.offsetBy(dx: area.minX, dy: area.minY)
    }
}

struct MenuAnchor {
    let screen: NSScreen
    let column: CGRect
    var pointsToItem = true
    var previewSlot: IslandSlot?
    var currentPreview: PreviewReference?
    var otherPreview: PreviewReference?

    @MainActor func containsPreview(_ point: CGPoint) -> Bool {
        // A horizontally scrolled preview keeps the full column for its arrow.
        // Only the visible part should keep a detail panel open on mouse-down.
        let current = column.contains(point) && (currentPreview?.contains(point) ?? true)
        return current || otherPreview?.contains(point) == true
    }

    /// macOS can place the hidden status button at a nominal, unusable location.
    /// With no visible trigger, center the panel below the active screen's menu
    /// and omit the pointer rather than aiming at another application's icon.
    @MainActor static func visibleFallback(on screen: NSScreen?) -> Self? {
        guard let screen else { return nil }
        let frame = screen.visibleFrame
        return MenuAnchor(screen: screen,
                          column: CGRect(x: frame.midX - 12, y: frame.maxY, width: 24, height: 1),
                          pointsToItem: false)
    }

    @MainActor static func resolve(constrained: Bool, current: MenuAnchor?, island: MenuAnchor?,
                                   status: @autoclosure () -> MenuAnchor?, screen: NSScreen?) -> Self? {
        if constrained { return current ?? island ?? visibleFallback(on: screen) }
        return status() ?? current ?? visibleFallback(on: screen)
    }
}

@MainActor final class StatusController: NSObject {
    private let model: AppModel
    private let item: NSStatusItem
    private var art: BarDrawing
    private var panelHighlighted = false
    private var lastSize: CGFloat = -1
    private var hasStarted = false
    private var delayedRedraw = false
    private weak var observedWindow: NSWindow?
    #if DEBUG
    private var previousFrame = CGRect.null
    #endif
    var onClick: ((PanelRoute, MenuAnchor) -> Void)?
    var onContextMenu: (() -> Void)?
    var onIsland: (() -> Void)?
    var onLocationChanged: (() -> Void)?

    init(_ model: AppModel) {
        self.model = model
        art = BarDrawing(model.prefs, model.readings, model.history)
        item = NSStatusBar.system.statusItem(withLength: art.geometry.size.width)
        super.init()
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(pressed(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleNone
        button.setAccessibilityLabel(L10n.format("UI.menu.status", L10n.text("App.name")))
        button.setAccessibilityHelp(L10n.text("UI.menu.help"))
        hasStarted = true
        update()
    }

    var width: CGFloat { art.geometry.size.width }
    var screenRect: CGRect? {
        guard let button = item.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(art.geometry.artwork(in: button), to: nil))
    }

    func close() {
        hasStarted = false
        setPanelHighlighted(false)
        NotificationCenter.default.removeObserver(self)
        item.button?.target = nil
        NSStatusBar.system.removeStatusItem(item)
    }

    func setPanelHighlighted(_ active: Bool) {
        panelHighlighted = active
        item.button?.highlight(active)
        // NSButton can end its click tracking after delivering mouseDown.
        // Recheck the live state after it returns, without reviving a closed panel.
        if active {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.hasStarted, self.panelHighlighted else { return }
                self.item.button?.highlight(true)
            }
        }
    }

    func update() {
        guard hasStarted else { return }
        let previous = art.geometry
        let community = model.community.menu
        let changedPrefs = community != art.community || art.prefs != model.prefs || lastSize < 0 || art.awakeState != model.awake.state
        let pixelsChanged: Bool
        if changedPrefs {
            art = BarDrawing(model.prefs, model.readings, model.history, awakeState: model.awake.state, community: community)
            pixelsChanged = true
        } else {
            pixelsChanged = art.refresh(model.readings, model.history)
        }
        let resized = previous != art.geometry
        let changed = changedPrefs || resized
        if let window = item.button?.window, window !== observedWindow {
            if let old = observedWindow {
                NotificationCenter.default.removeObserver(self, name: NSWindow.didMoveNotification, object: old)
            }
            observedWindow = window
            NotificationCenter.default.addObserver(self, selector: #selector(relocated),
                name: NSWindow.didMoveNotification, object: window)
        }
        if changed { redraw() }
        checkLocation()
        if resized { onLocationChanged?() }
        guard !changed else { return }
        if model.statusConstrained {
            delayedRedraw = true
        } else if delayedRedraw || pixelsChanged {
            redraw()
        } else {
            let prefs = model.prefs
            guard prefs.order.contains(where: { prefs.isShown($0, at: .menu) }) else { return }
            let value = art.description
            if item.button?.image?.accessibilityDescription != value {
                item.button?.image?.accessibilityDescription = value
                item.button?.setAccessibilityValue(value)
            }
        }
    }

    @objc private func relocated() {
        guard hasStarted else { return }
        checkLocation()
        if !model.statusConstrained && delayedRedraw { redraw() }
        onLocationChanged?()
    }

    /// macOS can assign a nominal frame in camera space while a status item
    /// is in overflow. This is a placement hint, not a claim to know other apps' menus.
    private func checkLocation() {
        guard let box = screenRect, let screen = item.button?.window?.screen else { return }
        let left = screen.auxiliaryTopLeftArea
        let right = screen.auxiliaryTopRightArea
        let overCamera = (left != nil && right != nil) &&
            box.maxX > (left?.maxX ?? .infinity) && box.minX < (right?.minX ?? -.infinity)
        let issue = !screen.frame.intersects(box) || overCamera
        if issue != model.statusConstrained { model.statusConstrained = issue }
        #if DEBUG
        if model.testing && previousFrame != box {
            previousFrame = box
            print("BarSpace QA · render \(box) · button \(item.button?.bounds ?? .zero) · constrained \(issue)")
        }
        #endif
    }

    private func redraw() {
        guard hasStarted, let button = item.button else { return }
        if abs(lastSize - width) > 0.1 {
            item.length = width
            lastSize = width
        }
        delayedRedraw = false
        let image = art.image()
        button.image = image
        if panelHighlighted && !button.isHighlighted { button.highlight(true) }
        button.setAccessibilityValue(image.accessibilityDescription ?? art.description)
    }

    func anchor(for id: PluginID?, using screen: NSScreen? = nil) -> MenuAnchor? {
        guard let origin = screenRect, let chosen = screen ?? item.button?.window?.screen ?? NSScreen.main else { return nil }
        let desired = art.geometry.anchor(art.geometry.cell(for: id), in: origin)
        return MenuAnchor(screen: chosen, column: desired)
    }

    @objc private func pressed(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            showMenu(sender)
            return
        }
        // On recent macOS the forwarded NSStatusBarButton event can be recentered.
        // Read the screen position synchronously while handling the actual press.
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? sender.window?.screen,
              let area = screenRect else { model.go(.menu); return }
        let mouseEvent = event?.type == .leftMouseDown || event?.type == .leftMouseUp
        // Pointer tolerance only. It adds no width to the status item or its panel anchor.
        guard mouseEvent, area.insetBy(dx: -7, dy: -7).contains(pointer) else {
            showMenu(sender)
            return
        }
        let x = max(0, min(width - 0.01, pointer.x - area.minX))
        let y = max(0, min(area.height - 0.01, area.maxY - pointer.y))
        guard let cell = art.geometry.hit(CGPoint(x: x, y: y)) else { return }
        if case .community(let id) = cell.column { model.openCommunity(id); return }
        let target = cell.plugin(at: y)
        let anchor = art.geometry.anchor(cell, in: area)
        onClick?(target.map(PanelRoute.detail) ?? .overview, MenuAnchor(screen: screen, column: anchor))
    }

    private func showMenu(_ sender: NSStatusBarButton) {
        onContextMenu?()
        let menu = NSMenu(title: L10n.text("App.name"))
        func append(_ title: String, _ symbol: String, _ action: Selector, id: PluginID? = nil, key: String = "") {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            entry.target = self
            entry.representedObject = id?.rawValue
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(entry)
        }
        append(L10n.text("UI.overview.title"), "square.grid.2x2", #selector(overview))
        if model.prefs.island.enabled {
            append(L10n.text("UI.menu.expandIsland"), "rectangle.topthird.inset.filled", #selector(island))
        }
        let active = model.prefs.order.filter { model.prefs.action($0, at: .contextMenu) == .details }
        if !active.isEmpty { menu.addItem(.separator()) }
        for id in active { append(id.title, id.symbol, #selector(detail(_:)), id: id) }
        let tools = model.prefs.tools(at: .contextMenu)
        if !tools.isEmpty { menu.addItem(.separator()) }
        for id in tools {
            let title = id == .awake ? id.title + " · " + model.awake.state.label : id.title
            append(title + "…", id == .awake ? model.awake.state.symbol : id.symbol, #selector(detail(_:)), id: id)
        }
        menu.addItem(.separator())
        append(L10n.text("UI.menu.managePlugins"), "puzzlepiece.extension", #selector(plugins))
        append(L10n.format("UI.menu.appSettings", L10n.text("App.name")), "gearshape", #selector(settings), key: ",")
        if model.updates.enabled {
            append(model.updates.actionTitle, "arrow.triangle.2.circlepath", #selector(checkForUpdates))
        }
        menu.addItem(.separator())
        append(L10n.format("UI.menu.quit", L10n.text("App.name")), "power", #selector(quit), key: "q")
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 3), in: sender)
    }

    @objc private func overview() { model.reveal(.overview) }
    @objc private func island() { onIsland?() }
    @objc private func plugins() { model.go(.plugins) }
    @objc private func settings() { model.directSettings() }
    @objc private func checkForUpdates() { model.updates.check() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func detail(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let id = PluginID(rawValue: key) else { return }
        model.openTool(id, at: .contextMenu)
    }
}
