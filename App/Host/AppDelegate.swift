import AppKit
import BarSpaceCore

/// Display, workstation and login session notifications can overlap. Only the
/// last matching wake should restore the view and restart system sampling.
struct HostSuspension {
    private var reasons: Set<Notification.Name> = []
    var paused: Bool { !reasons.isEmpty }
    @MainActor var displayOnly: Bool { reasons == [NSWorkspace.screensDidSleepNotification] }

    @MainActor mutating func receive(_ name: Notification.Name) {
        switch name {
        case NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
             NSWorkspace.sessionDidResignActiveNotification: reasons.insert(name)
        case NSWorkspace.didWakeNotification: reasons.remove(NSWorkspace.willSleepNotification)
        case NSWorkspace.screensDidWakeNotification: reasons.remove(NSWorkspace.screensDidSleepNotification)
        case NSWorkspace.sessionDidBecomeActiveNotification: reasons.remove(NSWorkspace.sessionDidResignActiveNotification)
        default: break
        }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, AppActions {
    private lazy var model = AppModel()
    private lazy var status = StatusController(model)
    private lazy var panel = PanelController(model)
    private lazy var settings = SettingsController(model)
    private lazy var island = IslandController(model)
    private lazy var wipe = WipeController(model)
    private var suspension = HostSuspension()
    private var asleep: Bool { suspension.paused }
    private var exiting = false
    private var alternateAnchor: MenuAnchor?
    private var previewRoute: PanelRoute?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.actions = self
        model.updates.start(for: model) { [weak self] in
            guard let self else { return true }
            return self.asleep || self.exiting || self.wipe.isRunning
        }
        configureMenu()
        configureConnections()
        configureNotifications()
        settings.updateDock()
        applyAppearance()
        status.update()
        island.layout()
        model.start()
        if CommandLine.arguments.contains("--settings") || model.recoveryRequired {
            openSettings()
        }
        #if DEBUG
        if model.testing {
            debugStart()
        }
        #endif
    }

    private func configureConnections() {
        settings.applyDockPolicy = { target in
            guard NSApp.activationPolicy() != target else { return }
            if target == .regular { NSApp.applicationIconImage = .barSpaceIcon }
            if !NSApp.setActivationPolicy(target) {
                NSLog("BarSpace could not apply activation policy %ld", target.rawValue)
            }
        }
        status.onClick = { [weak self] route, anchor in
            guard let self, !self.wipe.isRunning else { return }
            if self.panel.isVisible && self.model.panel == route && self.alternateAnchor == nil {
                self.hidePanel()
                return
            }
            self.alternateAnchor = nil
            self.previewRoute = nil
            self.displayPanel(route, at: anchor)
        }
        status.onContextMenu = { [weak self] in self?.hidePanel(); self?.island.collapse() }
        status.onLocationChanged = { [weak self] in
            guard let self, self.panel.isVisible, self.alternateAnchor == nil else { return }
            if self.model.statusConstrained { self.hidePanel() }
            else if let anchor = self.status.anchor(for: self.model.panel?.plugin) {
                self.panel.reposition(anchor)
            }
        }
        status.onIsland = { [weak self] in
            guard let self else { return }
            self.hidePanel()
            if !self.island.openPinned() { self.model.go(.island) }
        }
        panel.insideStatus = { [weak self] point in
            self?.status.screenRect?.insetBy(dx: -5, dy: -5).contains(point) == true
        }
        panel.onDismiss = { [weak self] in
            self?.status.setPanelHighlighted(false)
            self?.alternateAnchor = nil
            self?.previewRoute = nil
            self?.island.suppressed = self?.asleep == true || self?.wipe.isRunning == true
        }
        island.jump = { [weak self] route, anchor in
            guard let self else { return }
            self.alternateAnchor = anchor
            self.previewRoute = nil
            self.displayPanel(route, at: anchor)
        }
        wipe.didStart = { [weak self] in
            self?.settings.permissionDrag.dismiss()
            self?.hidePanel()
            self?.island.suppressed = true
        }
        wipe.didEnd = { [weak self] returnToPicker in
            guard let self, !self.asleep, !self.exiting else { return }
            self.island.suppressed = self.panel.isVisible
            if returnToPicker && self.model.prefs.isEnabled(.wipe) && !self.panel.isVisible {
                self.model.reveal(.detail(.wipe))
            }
        }
    }

    private func configureNotifications() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(suspensionChanged(_:)), name: name, object: nil)
        }
        workspace.addObserver(self, selector: #selector(spaceChanged),
                              name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(applicationChanged),
                              name: NSWorkspace.didActivateApplicationNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }
    func applicationDidHide(_ notification: Notification) { settings.applicationVisibilityChanged(hidden: true) }
    func applicationDidUnhide(_ notification: Notification) { settings.applicationVisibilityChanged(hidden: false) }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.updates.allowTermination() ? .terminateNow : .terminateCancel
    }
    func applicationWillTerminate(_ notification: Notification) {
        exiting = true
        model.updates.finishTermination()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        wipe.end(.quit)
        settings.permissionDrag.dismiss()
        hidePanel()
        island.stop()
        status.close()
        model.stop()
    }

    @objc private func suspensionChanged(_ notification: Notification) {
        let previous = asleep, wasDisplayOnly = suspension.displayOnly
        suspension.receive(notification.name)
        guard !exiting else { return }
        if asleep == previous {
            if wasDisplayOnly != suspension.displayOnly { model.suspend(displayOnly: suspension.displayOnly) }
            return
        }
        if !asleep {
            model.resume()
            status.update()
            island.suppressed = wipe.isRunning
            island.layout()
            return
        }
        wipe.end(.sleep)
        settings.permissionDrag.dismiss()
        hidePanel()
        island.suppressed = true
        model.suspend(displayOnly: suspension.displayOnly)
        model.flush()
    }
    @objc private func spaceChanged() {
        hidePanel()
        island.collapse()
        island.scheduleLayout()
    }
    @objc private func screenChanged() {
        wipe.end(.interrupted)
        hidePanel()
        island.scheduleLayout()
    }
    @objc private func applicationChanged() {
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier != "com.apple.systempreferences" {
            settings.permissionDrag.dismiss()
        }
        island.scheduleLayout()
    }

    func showPermissionDrag(_ destination: String) {
        settings.permissionDrag.show(destination: destination)
    }

    func openSettings() {
        guard !wipe.isRunning, !asleep else { return }
        hidePanel()
        island.collapse()
        model.refreshStatus()
        settings.open()
    }

    func showPreview(_ route: PanelRoute, from anchor: MenuAnchor) {
        guard !asleep, !wipe.isRunning else { return }
        if panel.isVisible && model.panel == route { hidePanel(); return }
        alternateAnchor = anchor
        previewRoute = route
        displayPanel(route, at: anchor)
    }

    func movePreview(_ route: PanelRoute, to anchor: MenuAnchor) {
        guard panel.isVisible, previewRoute == route, model.panel == route, alternateAnchor != nil else { return }
        alternateAnchor = anchor
        panel.reposition(anchor)
    }

    func showPanel(_ route: PanelRoute) {
        guard !asleep, !wipe.isRunning else { return }
        let anchor = alternateAnchor ?? MenuAnchor.resolve(
            constrained: model.statusConstrained, current: panel.origin, island: island.anchor,
            status: status.anchor(for: route.plugin), screen: NSScreen.main ?? NSScreen.screens.first)
        guard let anchor else {
            model.go(route.plugin.map(SettingsPage.plugin) ?? .menu)
            return
        }
        if model.statusConstrained || !anchor.pointsToItem { alternateAnchor = anchor }
        displayPanel(route, at: anchor)
    }

    private func displayPanel(_ route: PanelRoute, at anchor: MenuAnchor) {
        if let id = route.plugin, !model.prefs.isEnabled(id) { return }
        if route.plugin == .wipe { model.checkWipePermissions() }
        if route.plugin == .battery { model.refreshBatteryLimit() }
        island.suppressed = true
        status.setPanelHighlighted(alternateAnchor == nil && anchor.pointsToItem)
        panel.show(route, anchor: anchor)
    }

    func hidePanel() { panel.close() }

    func startWipe(_ duration: WipeDuration) { wipe.start(duration) }

    func didSample() {
        guard !asleep && !exiting else { return }
        status.update()
        if model.prefs.island.enabled { island.refresh() }
    }
    func changedPreferences(from previous: Preferences) {
        let current = model.prefs
        if !current.isEnabled(.wipe) {
            settings.permissionDrag.dismiss()
            wipe.end(.interrupted)
        }
        if previous.dock != current.dock { settings.updateDock() }
        if previous.appearance != current.appearance { applyAppearance() }
        if let id = model.panel?.plugin, !current.isEnabled(id) { hidePanel() }
        status.update()
        if panel.isVisible, alternateAnchor == nil, let anchor = status.anchor(for: model.panel?.plugin) {
            panel.reposition(anchor)
        }
        island.layout()
    }
    func notice(_ info: IslandNotice) { island.present(info) }

    private func applyAppearance() {
        switch model.prefs.appearance {
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        case .system: NSApp.appearance = nil
        }
    }

    private func configureMenu() {
        let bar = NSMenu()
        let file = NSMenu(title: L10n.text("App.name"))
        let fileItem = NSMenuItem()
        fileItem.submenu = file
        bar.addItem(fileItem)
        func add(_ title: String, _ selector: Selector, key: String = "") {
            file.addItem(withTitle: title, action: selector, keyEquivalent: key).target = self
        }
        add(L10n.format("UI.menu.about", L10n.text("App.name")), #selector(aboutAction))
        if model.updates.enabled { add(model.updates.actionTitle, #selector(updateAction)) }
        file.addItem(.separator())
        add(L10n.text("UI.menu.settings"), #selector(settingsAction), key: ",")
        add(L10n.text("UI.overview.title"), #selector(overviewAction))
        file.addItem(.separator())
        add(L10n.format("UI.menu.quit", L10n.text("App.name")), #selector(terminateAction), key: "q")
        let edit = NSMenu(title: L10n.text("UI.menu.edit"))
        let editItem = NSMenuItem()
        editItem.submenu = edit
        bar.addItem(editItem)
        for (title, selector, key) in [
            (L10n.text("UI.menu.undo"), "undo:", "z"),
            (L10n.text("UI.menu.redo"), "redo:", "Z"),
            (L10n.text("UI.menu.cut"), "cut:", "x"),
            (L10n.text("UI.menu.copy"), "copy:", "c"),
            (L10n.text("UI.menu.paste"), "paste:", "v"),
            (L10n.text("UI.menu.selectAll"), "selectAll:", "a")
        ] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        let windows = NSMenu(title: L10n.text("UI.menu.window"))
        let winItem = NSMenuItem()
        winItem.submenu = windows
        bar.addItem(winItem)
        windows.addItem(withTitle: L10n.text("UI.menu.closeWindow"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windows.addItem(withTitle: L10n.text("UI.menu.minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.windowsMenu = windows
        NSApp.mainMenu = bar
    }
    @objc private func updateAction() { model.updates.check() }
    @objc private func aboutAction() { model.go(.about) }
    @objc private func settingsAction() { model.directSettings() }
    @objc private func overviewAction() { showPanel(.overview) }
    @objc private func terminateAction() { NSApp.terminate(nil) }

    #if DEBUG
    private func debugStart() {
        print("BarSpace QA · transfer storage \(model.sharing.issue == nil ? "ready" : "unavailable")")
        if CommandLine.arguments.contains("--overview") { showPanel(.overview) }
        if CommandLine.arguments.contains("--island") { _ = island.openPinned() }
    }
    #endif
}
