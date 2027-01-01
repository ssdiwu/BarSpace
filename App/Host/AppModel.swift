import AppKit
import BarSpaceCore
import BarSpaceSystem
import BarSpaceTransfer
import Observation
import ServiceManagement
import SwiftUI

enum SettingsPage: Hashable {
    case general, menu, island, plugins, plugin(PluginID), about
}

enum PanelRoute: Hashable {
    case overview, detail(PluginID)
    var plugin: PluginID? {
        if case .detail(let id) = self { return id }
        return nil
    }
    var title: String { plugin?.title ?? L10n.text("UI.overview.title") }
}

enum SettingsLink: CaseIterable {
    case battery, sharing, accessibility, inputMonitoring
    var permissionList: String? {
        switch self {
        case .accessibility: L10n.text("UI.permission.accessibility")
        case .inputMonitoring: L10n.text("UI.permission.inputMonitoring")
        case .battery, .sharing: nil
        }
    }

    var deepLink: String {
        switch self {
        case .battery: "x-apple.systempreferences:com.apple.Battery-Settings.extension"
        case .sharing:
            if #available(macOS 15, *) {
                "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.share-services"
            } else {
                "x-apple.systempreferences:com.apple.ExtensionsPreferences?Sharing"
            }
        case .accessibility: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .inputMonitoring: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        }
    }
}

@MainActor protocol AppActions: AnyObject {
    func openSettings()
    func showPermissionDrag(_ destination: String)
    func showPanel(_ route: PanelRoute)
    func showPreview(_ route: PanelRoute, from anchor: MenuAnchor)
    func movePreview(_ route: PanelRoute, to anchor: MenuAnchor)
    func hidePanel()
    func startWipe(_ duration: WipeDuration)
    func didSample()
    func changedPreferences(from previous: Preferences)
    func notice(_ info: IslandNotice)
    func dismissScreenshotFeedback()
    func presentScreenshot(_ item: ShelfItem, from origin: ScreenshotOrigin) -> Bool
}

extension AppActions {
    func dismissScreenshotFeedback() {}
    func presentScreenshot(_ item: ShelfItem, from origin: ScreenshotOrigin) -> Bool { false }
}

@MainActor @Observable final class AppModel {
    private(set) var prefs: Preferences
    private(set) var readings = Readings()
    private(set) var history = History()
    @ObservationIgnored private var usage: NetworkUsage
    @ObservationIgnored private var handoff: Task<Void, Never>?
    private(set) var backgroundStatus = SMAppService.Status.notRegistered
    var backgroundRequested: Bool { backgroundStatus == .enabled || backgroundStatus == .requiresApproval }
    private(set) var usageProblem: NetworkUsage.Problem?
    private var usageAsOf: Date?
    private var clearRevision = 0
    private(set) var busyCharging = false
    private(set) var chargeError: String?
    private(set) var login = SMAppService.Status.notRegistered
    private(set) var permissions = WipePermissions()
    private(set) var recoveryRequired = false
    var errorMessage: String?
    var wipeMessage: String?
    var page: SettingsPage = .menu {
        didSet {
            if page != oldValue { settingsBack = nil }
        }
    }
    var focusCommunity: String?

    func openCommunity(_ id: String) {
        guard community.menu.contains(where: { $0.id == id }) else { return }
        focusCommunity = id
        go(.plugins)
    }
    var settingsBack: SettingsPage?
    var editMetric = PluginID.cpu
    var menuEditor = MenuEditor.order
    var panel: PanelRoute? {
        didSet { if oldValue != panel { syncCables(opening: panel == .detail(.cables)) } }
    }
    var statusConstrained = false
    var islandInfo = L10n.text("UI.island.detecting")
    var islandExpanded = false
    var islandHasNotch = true
    let sharing: SharingService
    let updates = SoftwareUpdates()
    let shelf = ShelfStore()
    @ObservationIgnored lazy var screenshot = ScreenshotController(
        output: self, defaults: testing ? nil : .standard,
        clipboardRevision: { NSPasteboard.general.changeCount },
        storageConfirmation: { [weak self] in self?.shelf.screenshotConfirmation }
    ) { [weak self] in
        self?.openTool(.screenshot, at: .hotKey)
    }

    let cables = CableMonitor()

    private func syncCables(opening: Bool = false) {
        let enabled = !testing && !recoveryRequired && phase == .running && prefs.isEnabled(.cables)
        let notices = enabled && prefs.cableNotices && prefs.action(.cables, at: .island) == .details
        let present: (IslandNotice) -> Void = { [weak self] in self?.actions?.notice($0) }
        cables.configure(active: enabled && (panel == .detail(.cables) || notices),
                         notify: notices ? present : nil, opening: opening)
    }

    private func syncScreenshot() {
        screenshot.enable(!testing && !recoveryRequired && phase == .running && prefs.isEnabled(.screenshot))
    }

    let awake: AwakeController
    /// A draft belongs to all entry points but never to the saved preferences.
    private(set) var awakeDraft: String?
    let testing: Bool
    let community: CommunityPlugins

    @ObservationIgnored weak var actions: AppActions?
    @ObservationIgnored private let repository: PreferencesRepository?
    @ObservationIgnored private let sampler = SystemSampler()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var chargeTask: Task<Void, Never>?
    @ObservationIgnored private var saver: Task<Void, Never>?
    @ObservationIgnored private var pendingSave = false
    @ObservationIgnored private var baseline: BatteryInfo?
    private enum Phase { case idle, running, suspended, stopped }
    @ObservationIgnored private var displayOnly = false
    @ObservationIgnored private var phase: Phase = .idle
    @ObservationIgnored private var transition: Task<Void, Never>?
    @ObservationIgnored private var revision = 0

    private static var isolatedLaunch: Bool {
        #if BARSPACE_NATIVE_TESTS
        true
        #elseif DEBUG
        CommandLine.arguments.contains("--isolated")
        #else
        false
        #endif
    }

    convenience init(sharingService: SharingService? = nil) {
        let testing = Self.isolatedLaunch
        self.init(sharing: sharingService ?? SharingService(testing: testing),
                  testing: testing, storage: testing ? nil : .local)
    }

    #if BARSPACE_NATIVE_TESTS
    convenience init(verificationAwake: AwakeController) {
        self.init(sharing: SharingService(testing: true), testing: true, storage: nil, awake: verificationAwake)
    }

    /// Use the normal persistence lifecycle, without touching this user's settings.
    convenience init(sharing: SharingService, verificationStorage: PreferencesRepository) {
        self.init(sharing: sharing, testing: true, storage: verificationStorage)
    }
    #endif

    private init(sharing: SharingService, testing: Bool, storage: PreferencesRepository?, awake: AwakeController? = nil) {
        self.testing = testing
        self.awake = awake ?? AwakeController(power: testing ? nil : NativeAwakePower())
        self.sharing = sharing
        repository = storage
        community = CommunityPlugins(directory: storage?.directory)
        usage = NetworkUsage(directory: storage?.directory)
        usageProblem = usage.problem
        var initial = Preferences()
        if let storage {
            do { initial = try storage.load() }
            catch { recoveryRequired = true }
        }
        if initial.clipboardRecording == true, storage?.hasClipboardConsent != true {
            initial.clipboardRecording = false
        }
        prefs = initial
        sharing.open(preferences: &initial)
        prefs = initial
        sharing.onNotice = { [weak self] in self?.announce($0) }
        community.onChange = { [weak self] in self?.actions?.didSample() }
        shelf.onChoice = { [weak self] enabled in
            guard let self, prefs.isEnabled(.shelf), !recoveryRequired, phase != .stopped else { return false }
            do { try repository?.authorizeClipboard(enabled) }
            catch {
                errorMessage = L10n.text("UI.settings.saveFailed")
                if enabled { return false }
            }
            change { $0.clipboardRecording = enabled }
            flush()
            return !pendingSave && (repository == nil || repository?.hasClipboardConsent == enabled)
        }
        shelf.configure(initial.clipboardRecording, active: false)
        self.awake.onStateChange = { [weak self] in self?.actions?.didSample() }
        self.awake.validateDuration(initial.hasValidAwakeDuration)
    }

    func refreshClipboard() {
        shelf.configure(prefs.clipboardRecording, active: !testing && !recoveryRequired &&
                        phase == .running && prefs.isEnabled(.shelf) && !updates.preparing && !updates.recoveringClipboard)
    }

    func start() {
        guard phase == .idle else { return }
        phase = .running
        syncScreenshot()
        syncCables()
        refreshClipboard()
        if !testing {
            Task { [weak self] in
                do { try await Task.detached(priority: .utility) { try ShelfStorage.reap() }.value }
                catch { self?.errorMessage = L10n.text("Shelf.store.storage") }
            }
        }
        community.start()
        requestHistory()
        refreshStatus()
        restartSampling()
    }
    func stop() {
        shelf.shutdown()
        awake.stop()
        guard phase != .stopped else { return }
        phase = .stopped
        syncScreenshot()
        syncCables()
        community.stop()
        handoff?.cancel()
        revision &+= 1
        task?.cancel()
        saver?.cancel()
        chargeTask?.cancel()
        sharing.close()
        sampler.stopReports()
        usage.interrupt()
        usageProblem = usage.problem
        flush()
    }
    func suspend(displayOnly: Bool = false) {
        guard phase == .running || (phase == .suspended && self.displayOnly != displayOnly) else { return }
        phase = .suspended
        syncScreenshot()
        syncCables()
        shelf.stopRecording()
        community.stop()
        self.displayOnly = displayOnly
        chargeTask?.cancel()
        baseline = nil
        history = History()
        readings = Readings()
        if displayOnly { usage.flush() } else { usage.interrupt() }
        enqueueTransition { await $0.suspend() }
        restartSampling()
    }
    func resume() {
        guard phase == .suspended else { return }
        phase = .running
        syncScreenshot()
        syncCables()
        refreshClipboard()
        community.start()
        displayOnly = false
        usageProblem = usage.problem
        usageAsOf = nil
        refreshStatus()
        sharing.maintain()
        restartSampling()
    }

    private func requestHistory() {
        guard usage.problem == .busy, let repository, phase != .stopped else { return }
        handoff?.cancel()
        handoff = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled && self != nil {
                // Back off before requesting surrender. Once notified, the agent
                // reserves only two seconds for the host to reclaim the writer.
                if attempt >= 40 {
                    do { try await Task.sleep(for: .seconds(10)) } catch { return }
                }
                if !Task.isCancelled, self?.testing == false, (attempt >= 40 || attempt % 5 == 0) {
                    DistributedNotificationCenter.default().postNotificationName(
                        NetworkUsage.hostRequest, object: nil, userInfo: nil, deliverImmediately: true)
                }
                do { try await Task.sleep(for: .milliseconds(100)) }
                catch { return }
                attempt += 1
                guard let self, !Task.isCancelled, self.phase != .stopped else { return }
                let next = NetworkUsage(directory: repository.directory)
                guard next.problem != .busy else { continue }
                self.usage = next
                self.usageProblem = next.problem
                self.usageAsOf = nil
                self.clearRevision &+= 1
                self.restartSampling()
                return
            }
        }
    }

    func usageReport(at now: Date = Date()) -> UsageReport {
        _ = clearRevision
        return usage.report(prefs.usagePeriod, ending: usageAsOf ?? now)
    }

    private func recordUsage(_ sample: NetworkSample) {
        usage.record(sample)
        if phase != .suspended {
            usageAsOf = sample.date
            usageProblem = usage.problem
        }
    }

    func clearUsage() {
        usage.clear()
        clearRevision &+= 1
        usageProblem = usage.problem
        usageAsOf = nil
        // Invalidate any in-flight frame captured before confirmation.
        restartSampling()
    }

    #if BARSPACE_NATIVE_TESTS
    var lastUsageSample: Date? { usage.lastSample }
    func previewUsage(_ sample: NetworkSample) {
        precondition(testing && phase == .idle)
        recordUsage(sample)
    }
    #endif

    func refreshStatus() {
        if prefs.isEnabled(.awake) && (awake.needsStop || page == .plugin(.awake) || panel == .detail(.awake)) {
            awake.refresh()
        }
        if prefs.isEnabled(.wipe) && (page == .plugins || page == .plugin(.wipe) || panel?.plugin == .wipe) {
            checkWipePermissions()
        }
        if page == .plugin(.network) && !testing {
            backgroundStatus = backgroundService.status
            if usage.problem == .busy { requestHistory() }
        }
        if page == .general { login = SMAppService.mainApp.status }
        if page == .plugin(.wechat) || (page == .plugins && prefs.isEnabled(.wechat)) {
            if !sharing.connected { reconnectSharing() }
            sharing.inspectExtension()
        }
        if prefs.isEnabled(.battery) && (panel?.plugin == .battery || page == .plugin(.battery)) {
            refreshBatteryLimit()
        }
    }

    func reconnectSharing() {
        guard !sharing.connected else { sharing.maintain(); return }
        // Re-read the extension's own choices. Never reactivate it from a stale
        // fallback profile when its container was busy during launch.
        let previous = prefs
        var confirmed = prefs
        sharing.open(preferences: &confirmed)
        guard confirmed != previous else { return }
        prefs = confirmed
        actions?.changedPreferences(from: previous)
    }

    func checkWipePermissions() { permissions = WipePermissions.current() }
    func refreshBatteryLimit() { Task { await sampler.refreshLimit() } }

    /// Only an explicit link within Settings has a parent page.
    func go(_ location: SettingsPage, edit: PluginID? = nil, back: SettingsPage? = nil) {
        if let edit, edit.isMetric { editMetric = edit; menuEditor = .individual }
        page = location
        settingsBack = back == location ? nil : back
        actions?.openSettings()
    }

    func directSettings() { go(page) }

    func reveal(_ route: PanelRoute) {
        if let id = route.plugin, !prefs.isEnabled(id) { return }
        actions?.showPanel(route)
    }

    var nextAwakeMinutes: Int? {
        guard let draft = awakeDraft else { return prefs.hasValidAwakeDuration ? prefs.awakeMinutes : nil }
        guard (1...4).contains(draft.utf8.count), draft.utf8.allSatisfy({ (48...57).contains($0) }),
              let minutes = Int(draft), minutes > 0, AwakeMode.durationRange.contains(minutes) else { return nil }
        return minutes
    }

    var awakeActionHint: String {
        if awake.needsStop {
            return awake.running ? L10n.text("Awake.stop") : L10n.text("Awake.retryStop")
        }
        guard let minutes = nextAwakeMinutes else { return L10n.text("Awake.error.invalidDuration") }
        return [L10n.text("Awake.start"), prefs.awakeMode.title, AwakeMode.duration(minutes)]
            .joined(separator: " · ")
    }

    func editAwakeDuration(_ text: String?) {
        guard !awake.needsStop else { return }
        awakeDraft = text
        if nextAwakeMinutes != nil { awake.validateDuration(true) }
    }

    func chooseAwakeDuration(_ value: Int) {
        guard !awake.needsStop, AwakeMode.durationRange.contains(value) else { return }
        awakeDraft = nil
        change { $0.awakeMinutes = value }
        awake.validateDuration(true)
    }

    @discardableResult func commitAwakeDuration() -> Bool {
        guard !awake.needsStop else { return false }
        guard let minutes = nextAwakeMinutes else {
            awake.validateDuration(false)
            return false
        }
        chooseAwakeDuration(minutes)
        return true
    }

    func toggleAwake() {
        guard prefs.isEnabled(.awake) else { return }
        if awake.needsStop { awake.stop(); return }
        guard phase == .running, !awake.requestingDisplaySleep, commitAwakeDuration() else { return }
        awake.start(prefs.awakeMode, minutes: prefs.awakeMinutes)
    }

    func openTool(_ id: PluginID, at surface: PluginSurface) {
        switch prefs.action(id, at: surface) {
        case .details, .chooseDuration, .shelf: reveal(.detail(id))
        case .capture:
            guard phase == .running, !recoveryRequired, !updates.preparing else { return }
            screenshot.capture()
        case .keepAwake: toggleAwake()
        case .settings: go(.plugin(id))
        case .acceptFiles, .notify, .receiveShare, nil: break
        }
    }
    func updateBlocker(unavailable: Bool, canTransfer: Bool = false) -> String? {
        if unavailable || busyCharging || screenshot.updateBusy { return L10n.text("Settings.update.busy") }
        if awake.updateBusy || (!canTransfer && awake.needsStop) { return L10n.text("Settings.update.awake") }
        if shelf.updateBusy || (!canTransfer && shelf.hasContentAtRiskOnUpdate()) {
            return L10n.text("Settings.update.shelf")
        }
        flush()
        usage.flush()
        if pendingSave || recoveryRequired || usage.problem != nil {
            return L10n.text("Settings.update.save")
        }
        return nil
    }

    func backupBeforeUpdate() -> Bool {
        guard !pendingSave, !recoveryRequired else { return false }
        do { try repository?.backupForUpdate(); return true }
        catch { return false }
    }

    enum AgentHandoff { case untouched, pause, blocked }

    static func handoff(status: SMAppService.Status, consent: Bool) -> AgentHandoff {
        switch status {
        case .notRegistered, .requiresApproval:
            // Never register a service the user or the OS has disabled.
            return .untouched
        case .notFound:
            // In particular, macOS can report this for a fresh, unregistered
            // copy outside Applications. A missing active agent needs attention.
            return consent ? .blocked : .untouched
        case .enabled:
            return consent ? .pause : .blocked
        @unknown default: return .blocked
        }
    }

    // Preserve explicit consent independently of the temporary service stop.
    // Persist before unregistering so a crash or a failed install can recover.
    private static let resumeKey = "ResumeUsageAfterSoftwareUpdate"

    func pauseBackgroundForUpdate() -> Bool {
        guard !testing, let repository else { return false }
        let service = backgroundService
        backgroundStatus = service.status
        switch Self.handoff(status: backgroundStatus, consent: repository.hasBackgroundConsent) {
        case .untouched: return true
        case .blocked: return false
        case .pause: guard prefs.isEnabled(.network) else { return false }
        }
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: Self.resumeKey)
        guard defaults.synchronize() else { return false }
        do { try service.unregister() }
        catch { return false }
        backgroundStatus = service.status
        return backgroundStatus == .notRegistered || backgroundStatus == .notFound
    }

    func resumeBackgroundAfterUpdate() {
        let defaults = UserDefaults.standard
        guard !testing, defaults.bool(forKey: Self.resumeKey), let repository else { return }
        guard !recoveryRequired, prefs.isEnabled(.network), repository.hasBackgroundConsent else {
            defaults.removeObject(forKey: Self.resumeKey)
            return
        }
        let service = backgroundService
        do {
            if service.status == .notRegistered || service.status == .notFound { try service.register() }
            backgroundStatus = service.status
            guard backgroundRequested else { throw CocoaError(.featureUnsupported) }
            defaults.removeObject(forKey: Self.resumeKey)
            if backgroundStatus == .requiresApproval { errorMessage = L10n.text("Settings.update.approval") }
        } catch { errorMessage = L10n.text("Settings.update.service") }
    }

    private var backgroundService: SMAppService {
        .agent(plistName: "app.barspace.mac.usage.plist")
    }

    @discardableResult func setBackgroundUsage(_ enabled: Bool) -> Bool {
        guard !updates.preparing else { return false }
        guard !testing, let repository, !enabled || (prefs.isEnabled(.network) && !recoveryRequired) else { return false }
        let service = backgroundService
        backgroundStatus = service.status
        do {
            if enabled {
                try repository.save(prefs)
                try repository.authorizeBackground(true)
                if !backgroundRequested { try service.register() }
            } else {
                try repository.authorizeBackground(false)
                if backgroundRequested { try service.unregister() }
            }
            backgroundStatus = service.status
            guard backgroundRequested == enabled else { throw CocoaError(.featureUnsupported) }
            UserDefaults.standard.removeObject(forKey: Self.resumeKey)
            if !enabled { requestHistory() }
            return true
        } catch {
            backgroundStatus = service.status
            if enabled && !backgroundRequested {
                do { try repository.authorizeBackground(false) }
                catch { errorMessage = L10n.text("UI.settings.saveFailed"); return false }
            }
            errorMessage = L10n.text("UI.usage.serviceFailed")
            return false
        }
    }

    func openBackgroundSettings() {
        if !testing { SMAppService.openSystemSettingsLoginItems() }
    }

    func setLogin(_ value: Bool) {
        guard !testing else { errorMessage = L10n.text("UI.login.isolated"); return }
        let app = SMAppService.mainApp
        do {
            if value { try app.register() } else { try app.unregister() }
        } catch { errorMessage = L10n.text("UI.login.failed") }
        login = app.status
    }
    func open(_ link: SettingsLink) {
        guard let url = URL(string: link.deepLink), NSWorkspace.shared.open(url) else {
            errorMessage = L10n.text("UI.settings.openFailed")
            return
        }
        if let destination = link.permissionList, page == .plugin(.wipe), prefs.isEnabled(.wipe) {
            actions?.showPermissionDrag(destination)
        }
    }

    func status(_ plugin: PluginID) -> PluginStatus {
        guard prefs.isEnabled(plugin) else { return .off }
        if let reason = readings.unavailable[plugin] { return .limited(reason) }
        switch plugin {
        case .cables:
            if cables.failed { return .limited(L10n.text("Cable.unavailable")) }
            if cables.enabled && !cables.monitoring { return .limited(L10n.text("Cable.manual")) }
        case .screenshot: return screenshot.status
        case .awake:
            if let reason = awake.failureText { return .failed(reason) }
        case .wechat:
            if let message = sharing.issue { return .failed(message) }
            if sharing.availability != .available && sharing.availability != .enabled { return .awaiting(sharing.availability.title) }
        case .wipe:
            if !permissions.ready { return .awaiting(permissions.explanation) }
        case .battery:
            if let message = readings.battery.charge.error { return .limited(message) }
        default: break
        }
        return .ready
    }

    func change(_ update: (inout Preferences) -> Void) {
        let previous = prefs
        var value = previous
        update(&value)
        value.normalize()
        guard value != previous else { return }
        if previous.isEnabled(.awake) && !value.isEnabled(.awake) && !awake.stop() {
            errorMessage = awake.failureText
            return
        }
        if !testing && previous.isEnabled(.network) && !value.isEnabled(.network) &&
            !setBackgroundUsage(false) { return }
        let sharingChanged = previous.isEnabled(.wechat) != value.isEnabled(.wechat) || previous.retention != value.retention
        if sharingChanged {
            do { try sharing.configure(value) }
            catch {
                errorMessage = (error as? TransferError)?.localizedDescription ?? L10n.text("UI.settings.copyFailed")
                return
            }
        }
        prefs = value
        syncScreenshot()
        syncCables()
        if !value.isEnabled(.awake) || previous.awakeMinutes != value.awakeMinutes {
            awakeDraft = nil
            awake.validateDuration(value.hasValidAwakeDuration)
        }
        if previous.isEnabled(.wipe) != value.isEnabled(.wipe) ||
            previous.isEnabled(.wechat) != value.isEnabled(.wechat) { refreshStatus() }
        if PluginID.metrics.contains(where: { previous.isEnabled($0) != value.isEnabled($0) }) {
            let removed = Set(PluginID.metrics.filter { previous.isEnabled($0) && !value.isEnabled($0) })
            if !removed.isEmpty {
                for plugin in removed {
                    readings.discard(plugin)
                    history.discard(plugin)
                }
                if removed.contains(.network) {
                    usage.interrupt()
                    usageProblem = usage.problem
                    usageAsOf = nil
                }
                enqueueTransition { await $0.deactivate(removed) }
            }
            if !value.isEnabled(.battery) {
                chargeTask?.cancel()
                baseline = nil
                chargeError = nil
            }
            restartSampling()
        }
        if previous.isEnabled(.shelf) && !value.isEnabled(.shelf) { shelf.shutdown() }
        if previous.isEnabled(.shelf) != value.isEnabled(.shelf) || previous.clipboardRecording != value.clipboardRecording {
            refreshClipboard()
        }
        actions?.changedPreferences(from: previous)
        if repository != nil && !recoveryRequired {
            pendingSave = true
            saver?.cancel()
            saver = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(160))
                if !Task.isCancelled { self?.flush() }
            }
        }
    }

    func binding<T>(_ key: WritableKeyPath<Preferences, T>) -> Binding<T> {
        Binding(get: { self.prefs[keyPath: key] }, set: { setting in self.change { $0[keyPath: key] = setting } })
    }
    func enabled(_ id: PluginID) -> Binding<Bool> {
        Binding(get: { self.prefs.isEnabled(id) }, set: { enabled in self.change { $0.setEnabled(id, enabled) } })
    }
    func shown(_ id: PluginID, _ location: BarSpaceCore.Location) -> Binding<Bool> {
        Binding(get: { self.prefs.plugins[id]?.locations.contains(location) == true },
                set: { value in self.change { $0.show(id, at: location, value) } })
    }
    func recover() {
        guard recoveryRequired, let repository else { return }
        do {
            try repository.recover(prefs)
            recoveryRequired = false
            syncScreenshot()
            syncCables()
            refreshClipboard()
            pendingSave = false
            errorMessage = nil
        } catch { errorMessage = L10n.text("UI.settings.backupFailed") }
    }

    func flush() {
        guard pendingSave && !recoveryRequired, let repository else { return }
        do { try repository.save(prefs); pendingSave = false }
        catch { errorMessage = L10n.text("UI.settings.saveFailed") }
    }

    #if BARSPACE_NATIVE_TESTS
    // Observe intent before the isolated host suppresses all system writes.
    @ObservationIgnored var onChargeSubmission: ((Int, Int) -> Void)?
    #endif

    /// No writes during launch, sample refresh, view recomposition or pointer tracking.
    func commitLimit(_ value: Int, expected: Int) {
        #if BARSPACE_NATIVE_TESTS
        onChargeSubmission?(value, expected)
        #endif
        guard value != expected, !busyCharging, phase == .running, prefs.isEnabled(.battery) else { return }
        guard !testing else {
            #if DEBUG
            print("BarSpace QA · would commit \(expected) → \(value) · blocked")
            #endif
            chargeError = L10n.text("UI.charge.isolated")
            return
        }
        busyCharging = true
        chargeError = nil
        chargeTask = Task {
            defer {
                busyCharging = false
                chargeTask = nil
                if phase == .running && prefs.isEnabled(.battery) { restartSampling() }
            }
            do {
                try Task.checkCancellation()
                _ = try await sampler.commitLimit(value, expected: expected)
                // Publish the verified ceiling with a fresh status and current, never
                // a new limit spliced into a stale "reached limit" classification.
                // The defer above starts this new sample without waiting a full tick.
            } catch {
                if !Task.isCancelled {
                    chargeError = (error as? ChargeError)?.localizedDescription ?? L10n.text("UI.charge.unconfirmed")
                }
            }
        }
    }

    func announce(_ event: IslandNotice) {
        if event.allowed(in: prefs) { actions?.notice(event) }
    }
    /// Do not cancel a sampler teardown when a later preference edit replaces the
    /// polling task. A rapid off/on and a sleep/wake both cross the same barrier.
    private func enqueueTransition(_ action: @escaping @Sendable (SystemSampler) async -> Void) {
        guard phase == .running || phase == .suspended else { return }
        let previous = transition
        let sampler = sampler
        transition = Task {
            await previous?.value
            await action(sampler)
        }
    }
    private func restartSampling() {
        revision &+= 1
        let token = revision
        task?.cancel()
        let background = phase == .suspended && displayOnly && prefs.isEnabled(.network)
        guard phase == .running || background else { return }
        let enabled = prefs.activeMetrics
        let sampler = sampler
        let pending = transition
        task = Task { [weak self] in
            await pending?.value
            guard !Task.isCancelled, self?.revision == token else { return }
            self?.transition = nil
            while !Task.isCancelled {
                if background {
                    let frame = await sampler.networkOnly()
                    guard !Task.isCancelled, self?.revision == token else { return }
                    self?.recordUsage(frame)
                    try? await Task.sleep(for: .seconds(30), tolerance: .seconds(3))
                    continue
                }
                let snapshot = await sampler.sample(enabled)
                guard !Task.isCancelled, self?.revision == token else { return }
                self?.publish(snapshot, enabled: enabled)
                if enabled.isEmpty || self == nil { return }
                try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(90))
            }
        }
    }
    private func publish(_ snapshot: Readings, enabled: Set<PluginID>) {
        guard phase == .running else { return }
        if let event = IslandNotice.power(from: baseline, to: snapshot.battery) { announce(event) }
        baseline = snapshot.battery
        if let frame = snapshot.networkSample { recordUsage(frame) }
        readings = snapshot
        history.add(snapshot, at: ProcessInfo.processInfo.systemUptime, enabled: enabled)
        actions?.didSample()
    }

    #if BARSPACE_NATIVE_TESTS
    /// Render a deterministic battery state without accessing or configuring a power service.
    func setBatteryPreview(_ snapshot: Readings, history series: History, busy: Bool = false, error: String? = nil) {
        precondition(testing && phase == .idle)
        busyCharging = busy
        chargeError = error
        readings = snapshot
        history = series
    }
    #endif
}

extension AppModel: ScreenshotOutput {
    func dismissScreenshotFeedback() { actions?.dismissScreenshotFeedback() }

    func publishScreenshot(png: Data, saveToShelf: Bool) async throws -> ScreenshotReceipt {
        try await deliverScreenshot(png: png, saveToShelf: saveToShelf, submission: nil).receipt
    }

    func deliverScreenshot(png: Data, saveToShelf: Bool, submission: ScreenshotSubmission?) async throws -> ScreenshotDelivery {
        guard !testing, phase == .running, !updates.preparing, prefs.isEnabled(.screenshot), !recoveryRequired else { throw CancellationError() }
        var handled = false
        let receipt = try await shelf.publishScreenshot(png: png, saveToShelf: saveToShelf, board: .general,
            enabled: prefs.isEnabled(.shelf) && !recoveryRequired, submission: submission, didSave: { [weak self] item in
                guard let self, let submission, let origin = submission.origin,
                      self.screenshot.canShowFeedback(for: submission) else { return }
                handled = self.actions?.presentScreenshot(item, from: origin) == true
            }) { [weak self] in
                guard let self else { return false }
                return phase == .running && !updates.preparing && prefs.isEnabled(.screenshot) && !recoveryRequired
            }
        return ScreenshotDelivery(receipt: receipt, feedbackHandled: handled)
    }
}
