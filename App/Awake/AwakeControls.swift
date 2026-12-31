import BarSpaceCore
import BarSpaceSystem
import SwiftUI

/// Both editors and the island share the draft and the verified session.
struct AwakeControls: View {
    let model: AppModel
    private var service: AwakeController { model.awake }
    private var choice: Binding<Int> {
        Binding(get: {
            let minutes = model.prefs.awakeMinutes
            return model.awakeDraft != nil || !AwakeMode.presets.contains(minutes) ? -1 : minutes
        }, set: { next in
            if next == -1 {
                let saved = model.prefs.awakeMinutes
                model.editAwakeDuration(model.prefs.hasValidAwakeDuration && saved > 0 ? String(saved) : "")
            } else {
                model.chooseAwakeDuration(next)
            }
        })
    }
    private var minutes: Binding<String> {
        Binding(get: {
            model.awakeDraft ?? (model.prefs.hasValidAwakeDuration ? String(model.prefs.awakeMinutes) : "")
        }, set: model.editAwakeDuration)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: service.state.symbol)
                    .foregroundStyle(service.running ? Color.accentColor : Color.secondary)
                    .font(.system(size: 16, weight: .medium)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(service.state.label).font(.system(size: 14, weight: .semibold))
                    if service.running, let session = service.session {
                        if session.deadline != nil {
                            TimelineView(.periodic(from: .now, by: 1)) { _ in
                                Text(service.remaining ?? "").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                            }
                        } else {
                            Text(L10n.text("Awake.manual")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 4)
                Button(action: model.toggleAwake) {
                    Label(service.needsStop ? model.awakeActionHint : L10n.text("Awake.start"),
                          systemImage: service.needsStop ? "stop.fill" : "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .help(model.awakeActionHint)
                .disabled(!model.prefs.isEnabled(.awake) ||
                          (!service.needsStop && (model.nextAwakeMinutes == nil || service.requestingDisplaySleep)))
            }
            if let error = service.failureText, service.issue != .invalidDuration {
                Hint(error, icon: "exclamationmark.circle", warning: true)
            } else if let message = service.message, model.nextAwakeMinutes != nil {
                Hint(message, icon: "checkmark.circle")
            }
            if service.running, let session = service.session {
                Divider()
                HStack {
                    Label(session.mode.title, systemImage: session.mode == .system ? "display" : "sun.max")
                        .font(.system(size: 13, weight: .medium))
                    Spacer()
                    if session.mode == .system {
                        Button(L10n.text("Awake.screenOff")) { service.turnOffDisplay() }
                            .disabled(service.requestingDisplaySleep || model.testing)
                    }
                }
                Hint(session.mode == .system ? L10n.text("Awake.screenOffHint") : session.mode.explanation)
                if service.displayError { Hint(L10n.text("Awake.error.screen"), warning: true) }
            } else if !service.needsStop {
                Divider()
                editor
            }
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "macbook").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(service.lidDescription).font(.system(size: 12.5, weight: .medium))
                    .accessibilityLabel(L10n.text("Awake.lid")).accessibilityValue(service.lidDescription)
                Spacer(minLength: 4)
                SmallIcon(L10n.text("Awake.lid.check"), "arrow.clockwise", size: 11) { service.refresh() }
            }
            Hint(L10n.text("Awake.lid.note"), icon: "info.circle")
        }
        .onAppear { service.refresh() }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(L10n.text("Awake.title"), selection: model.binding(\.awakeMode)) {
                ForEach(AwakeMode.allCases) { mode in Text(mode.title).tag(mode) }
            }.labelsHidden().pickerStyle(.segmented)
            Hint(model.prefs.awakeMode.explanation)
            HStack {
                Label(L10n.text("Awake.duration"), systemImage: "timer").font(.system(size: 12.5))
                Spacer(minLength: 4)
                CenteredPicker(L10n.text("Awake.duration"), selection: choice,
                               options: AwakeMode.presets + [-1], dividerBefore: AwakeMode.presets.count) {
                    $0 == -1 ? L10n.text("Awake.custom") : AwakeMode.duration($0)
                }.frame(width: 156)
            }
            if choice.wrappedValue == -1 {
                HStack(spacing: 6) {
                    if model.nextAwakeMinutes == nil {
                        Hint(L10n.text("Awake.customHint"), warning: true)
                    }
                    Spacer(minLength: 0)
                    TextField(L10n.text("Awake.customValue"), text: minutes, prompt: Text("1–1440"))
                        .labelsHidden().monospacedDigit().multilineTextAlignment(.trailing)
                        .textFieldStyle(.roundedBorder).frame(width: 78)
                        .onSubmit { model.commitAwakeDuration() }
                    Text(L10n.text("Awake.unit")).font(.callout).foregroundStyle(.secondary)
                    if model.awakeDraft != nil {
                        SmallIcon(L10n.text("Awake.apply"), "checkmark.circle", size: 14) {
                            model.commitAwakeDuration()
                        }.disabled(model.nextAwakeMinutes == nil)
                        SmallIcon(L10n.text("Awake.cancel"), "xmark.circle", size: 14) {
                            model.editAwakeDuration(nil)
                        }
                    }
                }
            }
        }
    }
}
