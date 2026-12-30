import SwiftUI
import AppKit
import BarSpaceCore
import Observation

/// Window-local focus and edits survive recreation of the settings content.
/// Leave the normal key-view loop and accessibility focus intact.
@MainActor @Observable final class SettingsNavigation {
    private(set) var usingKeyboard = false
    var presenting = true

    var resetRequested = false
    var recoverRequested = false
    var query = ""
    var filter = PluginFilter.all
    var candidate: PluginCandidate?
    @ObservationIgnored fileprivate var afterImport: (() -> Void)?
    var preparing = false {
        didSet {
            guard oldValue && !preparing else { return }
            afterImport?()
            afterImport = nil
        }
    }
    var zoom = 1.0
    var draft: PairDraft?

    func update(_ type: NSEvent.EventType, keyCode: UInt16? = nil) {
        switch type {
        case .keyDown:
            if let keyCode, [48, 123, 124, 125, 126].contains(keyCode) { usingKeyboard = true }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: usingKeyboard = false
        default: break
        }
    }
}

@MainActor private final class SettingsWindow: NSWindow {
    let navigation = SettingsNavigation()
    override func sendEvent(_ event: NSEvent) {
        navigation.update(event.type, keyCode: event.type == .keyDown ? event.keyCode : nil)
        super.sendEvent(event)
    }
}

@MainActor final class SettingsController: NSObject, NSWindowDelegate {
    let model: AppModel
    let permissionDrag = PermissionDragPanel()
    private var window: SettingsWindow?
    // An open settings window can be minimized or hidden. Neither action closes it.
    private var isOpen = false
    var applyDockPolicy: ((NSApplication.ActivationPolicy) -> Void)?

    func updateDock() {
        applyDockPolicy?(isOpen && model.prefs.dock ? .regular : .accessory)
    }

    private var detachedPairs: [Pair]?
    init(_ model: AppModel) { self.model = model }

    func open() {
        let target = prepare()
        NSApp.activate()
        target.makeKeyAndOrderFront(nil)
    }

    func prepare() -> NSWindow {
        let target = window ?? makeWindow()
        window = target
        isOpen = true
        updateDock()
        target.navigation.afterImport = nil
        target.navigation.presenting = true
        if !(target.contentView is NSHostingView<SettingsRoot>) {
            if let detachedPairs, detachedPairs != model.prefs.pairs { target.navigation.draft = nil }
            self.detachedPairs = nil
            let view = NSHostingView(rootView: SettingsRoot(model: model, navigation: target.navigation))
            view.sizingOptions = []
            target.contentView = view
        }
        if target.isMiniaturized { target.deminiaturize(nil) }
        if !target.isVisible && !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(target.frame) }) {
            target.center()
        }
        return target
    }

    func hide() {
        permissionDrag.dismiss()
        window?.navigation.presenting = false
        window?.orderOut(nil)
        finishClosing()
    }

    func applicationVisibilityChanged(hidden: Bool) {
        guard let window, !window.isMiniaturized, window.attachedSheet == nil else { return }
        if hidden { window.navigation.presenting = false }
        else if window.isVisible { window.navigation.presenting = true }
    }

    func windowDidMiniaturize(_ notification: Notification) { window?.navigation.presenting = false }
    func windowDidDeminiaturize(_ notification: Notification) { window?.navigation.presenting = true }

    private func makeWindow() -> SettingsWindow {
        let frame = NSScreen.main?.visibleFrame ?? .init(x: 0, y: 0, width: 1100, height: 800)
        let size = CGSize(width: min(914, frame.width - 40), height: min(706, frame.height - 46))
        let target = SettingsWindow(contentRect: CGRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        target.delegate = self
        target.title = L10n.text("Settings.window.title")
        target.titleVisibility = .hidden
        target.titlebarAppearsTransparent = true
        target.isMovableByWindowBackground = false
        target.isReleasedWhenClosed = false
        target.contentMinSize = NSSize(width: 768, height: 536)
        target.center()
        if !model.testing { target.setFrameAutosaveName("BarSpaceSettings") }
        return target
    }

    func windowDidBecomeKey(_ notification: Notification) {
        permissionDrag.dismiss()
        model.refreshStatus()
        if model.page == .plugin(.wechat) { model.sharing.maintain() }
    }
    func windowWillClose(_ notification: Notification) {
        window?.navigation.presenting = false
        permissionDrag.dismiss()
        finishClosing()
    }

    private func finishClosing() {
        isOpen = false
        updateDock()
        model.settingsBack = nil
        scheduleUnmount()
        model.flush()
    }

    private func scheduleUnmount() {
        // The close notification arrives before AppKit has ordered the window out.
        Task { @MainActor [weak self] in
            guard let self, let window = self.window, !window.isVisible, !window.isMiniaturized,
                  !window.navigation.presenting, window.contentView is NSHostingView<SettingsRoot> else { return }
            if window.navigation.preparing {
                // The import finishes after the close event. Keep its bindings
                // alive until it either offers a candidate or reports failure.
                window.navigation.afterImport = { [weak self] in self?.scheduleUnmount() }
                return
            }
            guard window.attachedSheet == nil, window.navigation.candidate == nil,
                  !window.navigation.resetRequested, !window.navigation.recoverRequested else { return }
            self.detachedPairs = self.model.prefs.pairs
            window.contentView = nil
        }
    }
}

extension SettingsPage {
    static let sections: [SettingsPage] = [.general, .menu, .island, .plugins, .about]
    var section: SettingsPage {
        if case .plugin = self { return .plugins }
        return self
    }
    var title: String {
        switch self {
        case .general: L10n.text("Settings.window.general")
        case .menu: L10n.text("Settings.window.menu")
        case .island: L10n.text("Settings.window.island")
        case .plugins: L10n.text("Settings.window.plugins")
        case .plugin(let id): id.title
        case .about: L10n.text("Settings.window.about")
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .menu: "menubar.rectangle"
        case .island: "rectangle.topthird.inset.filled"
        case .plugins: "puzzlepiece.extension"
        case .plugin(let id): id.symbol
        case .about: "info.circle"
        }
    }
}

private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .sidebar
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct SettingsRoot: View {
    @Bindable var model: AppModel
    @Bindable var navigation = SettingsNavigation()
    @State private var hovered: SettingsPage?

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                header
                if model.recoveryRequired {
                    HStack {
                        Hint(L10n.text("Settings.window.unreadable"), icon: "exclamationmark.triangle", warning: true)
                        Button(L10n.text("Settings.window.backupPrompt")) { navigation.recoverRequested = true }
                    }.padding(.horizontal, 23).padding(.bottom, 12)
                }
                if let error = model.errorMessage {
                    HStack {
                        Hint(error, icon: "exclamationmark.circle", warning: true)
                        SmallIcon(L10n.text("Settings.window.dismiss"), "xmark") { model.errorMessage = nil }
                    }.padding(.horizontal, 23).padding(.bottom, 10)
                }
                Group {
                    if navigation.presenting {
                        switch model.page {
                        case .menu: MenuSettings(model: model, zoom: $navigation.zoom, draft: $navigation.draft)
                        case .plugins:
                            PluginList(model: model, query: $navigation.query, filter: $navigation.filter,
                                       candidate: $navigation.candidate, preparing: $navigation.preparing)
                        case .plugin(let id): SettingsScroll { PluginDetail(model: model, id: id) }.id(id)
                        case .general: SettingsScroll { GeneralSettings(model: model) }
                        case .island: SettingsScroll { IslandSettings(model: model) }
                        case .about: SettingsScroll { AboutSettings(updates: model.updates) }
                        }
                    } else {
                        Color.clear
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .ignoresSafeArea(.container, edges: .top)
        .onChange(of: model.page, initial: true) {
            if model.page != .menu { navigation.zoom = 1; navigation.draft = nil }
            model.refreshStatus()
            if model.page == .plugin(.wechat) { model.sharing.maintain() }
        }
        .onChange(of: model.prefs.pairs) { navigation.draft = nil }
        .alert(L10n.text("Settings.window.resetTitle"), isPresented: $navigation.resetRequested) {
            Button(L10n.text("Settings.cancel"), role: .cancel) {}
            Button(L10n.text("Settings.window.reset"), role: .destructive) { model.change { $0.resetMenu() }; model.editMetric = .cpu }
        } message: { Text(L10n.text("Settings.window.resetNote")) }
        .alert(L10n.text("Settings.window.backupTitle"), isPresented: $navigation.recoverRequested) {
            Button(L10n.text("Settings.cancel"), role: .cancel) {}
            Button(L10n.text("Settings.window.backup")) { model.recover() }
        } message: { Text(L10n.format("Settings.window.backupNote", L10n.text("App.name"))) }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 9) {
                Image(nsImage: NSImage.barSpaceIcon)
                    .resizable().interpolation(.high).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.text("App.name")).font(.system(size: 16, weight: .bold))
                    Text(L10n.text("Settings.window.subtitle")).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary)
                }
            }.padding(.leading, 5).padding(.bottom, 17)
            ForEach(SettingsPage.sections, id: \.self) { section in
                let selected = model.page.section == section
                Button {
                    model.settingsBack = nil
                    model.page = section
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: section.symbol).font(.system(size: 14, weight: .medium))
                            .frame(width: 20).foregroundStyle(selected ? .white : Color.accentColor)
                        Text(section.title).font(.system(size: 13, weight: selected ? .medium : .regular))
                        Spacer()
                        if section == .about, let version = model.updates.availableVersion {
                            Text(version).font(.caption).foregroundStyle(selected ? .white : Color.accentColor)
                                .accessibilityLabel(L10n.format("Settings.update.available", version))
                        }
                        if section == .plugins {
                            Text("\(PluginID.allCases.filter(model.prefs.isEnabled).count + model.community.installed.filter(\.enabled).count)")
                                .monospacedDigit().font(.system(size: 11, weight: .medium))
                                .foregroundStyle(selected ? Color.white.opacity(0.8) : .caption)
                                .help(L10n.text("Settings.window.enabledCount"))
                        }
                    }
                    .foregroundStyle(selected ? .white : Color.primary)
                    .padding(.horizontal, 11).frame(height: 33)
                    .background(selected ? Color.accentColor : hovered == section ? Color.subtle : Color.clear,
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled(!navigation.usingKeyboard)
                .accessibilityLabel(section.title).accessibilityAddTraits(selected ? .isSelected : [])
                .onHover { inside in hovered = inside ? section : (hovered == section ? nil : hovered) }
            }
            Spacer()
            Divider().padding(.horizontal, 6).padding(.bottom, 4)
            Button { NSApp.terminate(nil) } label: {
                Label(L10n.format("Settings.window.quit", L10n.text("App.name")), systemImage: "power").font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 11).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            }.buttonStyle(QuietPress()).help(L10n.format("Settings.window.quitHelp", L10n.text("App.name")))
        }
        .padding(.top, 47).padding(.horizontal, 11).padding(.bottom, 13)
        .frame(width: 174).background(SidebarMaterial())
    }

    private var header: some View {
        HStack(spacing: 10) {
            if let back = model.settingsBack {
                SmallIcon(L10n.format("Settings.window.back", back.title), "chevron.left", size: 14) {
                    model.settingsBack = nil
                    model.page = back
                }.keyboardShortcut("[", modifiers: .command)
            } else if case .plugin = model.page {
                SmallIcon(L10n.text("Settings.window.backPlugins"), "chevron.left", size: 14) { model.page = .plugins }
                    .keyboardShortcut("[", modifiers: .command)
            }
            Text(model.page.title).font(.system(size: 20, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if model.page == .menu {
                Button(L10n.text("Settings.window.resetPrompt")) { navigation.resetRequested = true }.controlSize(.small)
            } else if model.page == .island {
                Toggle(L10n.text("Settings.window.enableIsland"), isOn: model.binding(\.island.enabled))
                    .toggleStyle(.switch).controlSize(.small)
            } else if model.page == .plugins {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(L10n.text("Settings.window.search"), text: $navigation.query).textFieldStyle(.plain)
                    if !navigation.query.isEmpty {
                        Button { navigation.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(L10n.text("Settings.window.clearSearch"))
                    }
                }
                .padding(.horizontal, 8).frame(width: 195, height: 27)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .padding(.horizontal, 25).padding(.top, 16).padding(.bottom, 8).frame(height: 64)
    }
}

struct SettingsScroll<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content }
                .frame(maxWidth: 790, alignment: .topLeading)
                .padding(.horizontal, 25).padding(.top, 5).padding(.bottom, 26)
                .frame(maxWidth: .infinity)
        }
    }
}

struct SettingSection<Content: View>: View {
    let title: String?
    let note: String?
    let content: Content
    init(_ title: String? = nil, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title {
                Text(title).font(.system(size: 13, weight: .semibold)).padding(.leading, 2)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 4)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.72),
                            in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.primary.opacity(0.10), lineWidth: 0.75))
            if let note { Hint(note).padding(.horizontal, 3) }
        }
    }
}

struct SettingLine<Control: View>: View {
    let label: String
    let note: String?
    let control: Control
    init(_ label: String, note: String? = nil, @ViewBuilder control: () -> Control) {
        self.label = label
        self.note = note
        self.control = control()
    }
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(.system(size: 13))
                if let note { Hint(note) }
            }
            Spacer(minLength: 5)
            control
        }
        .padding(.vertical, 8).frame(minHeight: 39)
    }
}

struct SwitchLine: View {
    let label: String
    let note: String?
    @Binding var value: Bool
    init(_ label: String, note: String? = nil, value: Binding<Bool>) {
        self.label = label
        self.note = note
        _value = value
    }
    var body: some View {
        SettingLine(label, note: note) {
            Toggle(label, isOn: $value).labelsHidden().toggleStyle(.switch).controlSize(.small)
                .accessibilityLabel(label)
        }
    }
}
