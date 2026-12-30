import SwiftUI
import BarSpaceCore
import ServiceManagement

private struct BackgroundSlider: View {
    let model: AppModel
    let field: WritableKeyPath<Preferences, Int>
    let title: String
    let surface: String
    let identifier: String
    @State private var draft: Double?

    var body: some View {
        let value = Binding<Double>(
            get: { draft ?? Double(model.prefs[keyPath: field]) },
            set: { amount in
                if draft != nil { draft = amount }
                else { model.change { $0[keyPath: field] = Int(amount.rounded()) } }
            })
        let percent = Int(value.wrappedValue.rounded()).formatted(.percent.scale(1))
        SettingLine(title) {
            HStack(spacing: 8) {
                let range = Preferences.panelOpacityRange
                Slider(value: value, in: Double(range.lowerBound)...Double(range.upperBound), step: 1) { editing in
                    if editing {
                        draft = value.wrappedValue
                    } else if let final = draft {
                        draft = nil
                        model.change { $0[keyPath: field] = Int(final.rounded()) }
                    }
                }
                .accessibilityLabel(surface + " · " + title)
                .accessibilityValue(percent)
                .accessibilityIdentifier("BarSpace." + identifier)
                Text(percent).monospacedDigit().frame(width: 52, alignment: .trailing)
                    .accessibilityHidden(true)
            }.frame(width: 244)
        }
    }
}

struct BackgroundSettings: View {
    let model: AppModel
    let reduceTransparency: Bool

    @ViewBuilder
    private func backgroundControls(_ surface: String, id: String,
                                    opacity: WritableKeyPath<Preferences, Int>,
                                    frost: WritableKeyPath<Preferences, Int>) -> some View {
        HStack {
            Text(surface).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
            Spacer()
            Button(L10n.text("Settings.general.clearFrost")) {
                model.change { $0[keyPath: opacity] = 0; $0[keyPath: frost] = 100 }
            }
            .accessibilityLabel(surface + " · " + L10n.text("Settings.general.clearFrost"))
            .accessibilityIdentifier("BarSpace." + id + "ClearFrost")
            Button(L10n.text("Settings.general.restoreGlass")) {
                model.change { $0[keyPath: opacity] = 100; $0[keyPath: frost] = 0 }
            }
            .accessibilityLabel(surface + " · " + L10n.text("Settings.general.restoreGlass"))
            .accessibilityIdentifier("BarSpace." + id + "RestoreGlass")
        }
        .controlSize(.small).padding(.top, 9)
        BackgroundSlider(model: model, field: opacity, title: L10n.text("Settings.general.opacity"),
                         surface: surface, identifier: id + "Opacity")
        BackgroundSlider(model: model, field: frost, title: L10n.text("Settings.general.frost"),
                         surface: surface, identifier: id + "Frost")
    }

    var body: some View {
        SettingSection(L10n.text("Settings.general.background"),
                       note: reduceTransparency ? L10n.text("Settings.general.reduced")
                                                : L10n.text("Settings.general.frostNote")) {
            backgroundControls(L10n.text("Settings.general.panel"), id: "Panel",
                               opacity: \.panelOpacity, frost: \.panelFrost)
            Divider()
            backgroundControls(L10n.text("Settings.general.expandedIsland"), id: "Island",
                               opacity: \.islandOpacity, frost: \.islandFrost)
        }
        .disabled(reduceTransparency)
    }
}

struct GeneralSettings: View {
    let model: AppModel
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        SettingSection(L10n.text("Settings.general.startup")) {
            SwitchLine(L10n.text("Settings.general.login"), note: loginNote, value: Binding(
                get: { model.login == .enabled || model.login == .requiresApproval },
                set: model.setLogin))
            if model.login == .requiresApproval {
                JumpRow(text: L10n.text("Settings.general.loginItems"), symbol: "arrow.up.forward.square") { SMAppService.openSystemSettingsLoginItems() }
                    .padding(.bottom, 6)
            }
            Divider()
            SwitchLine(L10n.format("Settings.general.dock", L10n.text("App.name")),
                       note: L10n.text("Settings.general.dockNote"), value: model.binding(\.dock))
            Divider()
            SettingLine(L10n.text("Settings.general.appearance")) {
                Picker(L10n.text("Settings.general.appearance"), selection: model.binding(\.appearance)) {
                    ForEach(Appearance.allCases) { item in Text(item.title).tag(item) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 244)
            }
        }
        if #available(macOS 26.0, *) {
            BackgroundSettings(model: model, reduceTransparency: reduceTransparency)
        }
        SettingSection(L10n.text("Settings.general.links")) {
            JumpRow(text: L10n.text("Settings.overview"), symbol: "square.grid.2x2", detail: L10n.format("Settings.general.itemCount", model.prefs.overviewItems.count)) {
                model.reveal(.overview)
            }.padding(.vertical, 6)
            Divider()
            JumpRow(text: L10n.text("Settings.general.menuDisplay"), symbol: "menubar.rectangle", detail: L10n.text("Settings.general.menuLayout")) {
                model.page = .menu
            }.padding(.vertical, 6)
            ForEach(PluginCatalog.all.filter { $0.entry(at: .generalSettings)?.action == .settings }) { item in
                Divider()
                JumpRow(text: item.title, symbol: item.symbol, detail: detail(item.id)) {
                    model.page = .plugin(item.id)
                }.padding(.vertical, 6)
            }
        }
        Hint(L10n.text("Settings.general.menuHelp"),
             icon: "cursorarrow.click")
    }
    private func detail(_ id: PluginID) -> String? {
        guard model.prefs.isEnabled(id) else { return L10n.text("Settings.disabled") }
        switch id {
        case .wechat: return L10n.text("Settings.general.sharing")
        case .wipe: return model.prefs.wipeDuration.title
        case .shelf: return model.shelf.countLabel
        case .awake: return model.awake.state.label
        default: return nil
        }
    }

    private var loginNote: String? {
        switch model.login {
        case .requiresApproval: L10n.format("Settings.general.loginApproval", L10n.text("App.name"))
        case .notFound: L10n.text("Settings.general.loginUnavailable")
        default: nil
        }
    }
}

struct AboutSettings: View {
    static let github = URL(string: "https://github.com/ssdiwu")!
    static let x = URL(string: "https://x.com/ssdiwu")!
    static let rednote = URL(string: "https://www.xiaohongshu.com/user/profile/5f82b0c7000000000101fd4b")!

    let updates: SoftwareUpdates
    var body: some View {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        let iteration = info?["BarSpaceBuildIteration"] as? String ?? build
        VStack(spacing: 6) {
            Image(nsImage: NSImage.barSpaceIcon).resizable().frame(width: 83, height: 83)
            Text(L10n.text("Settings.about.heading")).font(.system(size: 20, weight: .semibold))
            HStack(spacing: 8) {
                Text(version).font(.system(size: 14, weight: .medium)).monospacedDigit()
                if let track = updates.enabled ? updates.installed : (info?["BarSpaceBuildTrack"] as? String).flatMap(UpdateTrack.init(rawValue:)) {
                    let tint: Color = track == .stable ? .blue : .purple
                    HStack(spacing: 4) {
                        Image(systemName: track == .stable ? "checkmark.circle.fill" : "sunrise.fill")
                            .accessibilityHidden(true)
                        Text(track.title)
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8).frame(height: 20)
                    .foregroundStyle(tint)
                    .background(tint.opacity(0.12), in: Capsule())
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("BarSpace.InstalledVersion")
            .help(L10n.format("Settings.about.internalBuild", iteration, build))
            HStack(spacing: 12) {
                Text(L10n.text("Settings.about.author")).foregroundStyle(.secondary)
                Divider().frame(height: 12)
                authorLink(L10n.text("Settings.about.github"), to: Self.github)
                authorLink(L10n.text("Settings.about.rednote"), to: Self.rednote)
                authorLink(L10n.text("Settings.about.x"), to: Self.x)
            }
            .font(.system(size: 13))
            .padding(.top, 6)
        }.frame(maxWidth: .infinity).padding(.bottom, 4)
        if updates.enabled {
            SettingSection(L10n.text("Settings.update.title")) {
                SettingLine(L10n.text("Settings.update.track"), note: updates.trackNote) {
                    Picker(L10n.text("Settings.update.track"), selection: Binding(
                        get: { updates.selected }, set: updates.select)) {
                        ForEach(UpdateTrack.allCases, id: \.self) { track in
                            Text(track.title).tag(track)
                        }
                    }
                    .labelsHidden().pickerStyle(.segmented).fixedSize()
                    .accessibilityIdentifier("BarSpace.UpdateTrack")
                    .disabled(updates.preparing)
                }
                .fixedSize(horizontal: false, vertical: true)
                Divider()
                SettingLine(L10n.text("Settings.update.last"),
                            note: updates.lastCheck?.formatted(date: .abbreviated, time: .shortened)
                                ?? L10n.text("Settings.update.never")) {
                    Button(updates.actionTitle) { updates.check() }
                        .accessibilityIdentifier("BarSpace.CheckForUpdates")
                }
                Divider()
                SwitchLine(L10n.text("Settings.update.auto"), note: L10n.text("Settings.update.note"),
                           value: Binding(get: { updates.automatic }, set: updates.setAutomatic))
            }
        } else if let failure = updates.failure {
            SettingSection(L10n.text("Settings.update.title")) { Hint(failure) }
        }
    }

    private func authorLink(_ title: String, to url: URL) -> some View {
        Link(destination: url) {
            HStack(spacing: 3) {
                Text(title)
                Image(systemName: "arrow.up.right").font(.caption2).accessibilityHidden(true)
            }
            .frame(minHeight: 22)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(L10n.format("Settings.about.profile", title))
        .help(url.absoluteString)
    }
}
