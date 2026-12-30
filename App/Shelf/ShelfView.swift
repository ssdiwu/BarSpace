import SwiftUI
import AppKit
import BarSpaceCore

extension ShelfItem.Kind {
    var symbol: String {
        switch self {
        case .file: "doc"
        case .text: "text.alignleft"
        case .image: "photo"
        }
    }
}

/// Accept the drag pasteboard only at drop time. Never consult the general
/// clipboard merely because the user hovered over a target.
@MainActor enum ShelfDrop {
    static func supports(_ info: NSDraggingInfo) -> Bool {
        info.draggingSourceOperationMask.contains(.copy) &&
            info.draggingSource == nil &&
            info.draggingPasteboard.availableType(from: [.fileURL]) != nil
    }

    static func receive(_ info: NSDraggingInfo, in store: ShelfStore) -> Bool {
        guard supports(info) else { return false }
        return store.capture(from: info.draggingPasteboard, filesOnly: true)
    }
}

private struct ShelfDropZone: NSViewRepresentable {
    let model: AppModel
    @Binding var targeted: Bool

    final class Receiver: NSView {
        var owner: ShelfDropZone?
        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            guard let owner, owner.model.prefs.isEnabled(.shelf), ShelfDrop.supports(sender) else { return [] }
            owner.targeted = true
            return .copy
        }
        override func draggingExited(_ sender: NSDraggingInfo?) { owner?.targeted = false }
        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            owner?.targeted = false
            guard let owner, owner.model.prefs.isEnabled(.shelf) else { return false }
            return ShelfDrop.receive(sender, in: owner.model.shelf)
        }
    }

    func makeNSView(context: Context) -> Receiver {
        let view = Receiver()
        view.registerForDraggedTypes([.fileURL])
        return view
    }
    func updateNSView(_ view: Receiver, context: Context) { view.owner = self }
}

/// Use the live AppKit frames without overlaying the controls or searching
/// SwiftUI's private hierarchy. The rows marker lives inside the scroll document.
private struct IslandShelfMarker: NSViewRepresentable {
    let header: Bool
    let group: ShelfGroup

    func makeNSView(context: Context) -> IslandTrackingView.ShelfMarker {
        let view = IslandTrackingView.ShelfMarker()
        view.header = header
        view.group = group
        view.setAccessibilityElement(false)
        return view
    }
    func updateNSView(_ view: IslandTrackingView.ShelfMarker, context: Context) { view.group = group }
    static func dismantleNSView(_ view: IslandTrackingView.ShelfMarker, coordinator: ()) { view.detach() }
}

private struct ShelfDragHandle: NSViewRepresentable {
    let item: ShelfItem
    var begin: (() -> Void)?
    final class Source: NSView, NSDraggingSource {
        var item: ShelfItem?
        var begin: (() -> Void)?
        private var origin: NSPoint?
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(bounds, cursor: .openHand)
        }
        override func mouseDown(with event: NSEvent) { origin = event.locationInWindow }
        override func mouseUp(with event: NSEvent) { origin = nil }
        override func mouseDragged(with event: NSEvent) {
            let pos = event.locationInWindow
            guard let origin, hypot(pos.x - origin.x, pos.y - origin.y) > 3 else { return }
            self.origin = nil
            begin?()
            guard let item, let writer = item.dragWriter() else { return }
            let image = NSImage(systemSymbolName: item.kind.symbol, accessibilityDescription: nil)
                ?? NSImage.barSpaceIcon
            let payload = NSDraggingItem(pasteboardWriter: writer)
            let point = convert(pos, from: nil)
            payload.setDraggingFrame(CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24),
                                     contents: image)
            beginDraggingSession(with: [payload], event: event, source: self)
        }
        func draggingSession(_ session: NSDraggingSession,
                             sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? .copy : []
        }
    }
    func makeNSView(context: Context) -> Source { Source() }
    func updateNSView(_ view: Source, context: Context) {
        view.item = item
        view.begin = begin
    }
}

/// Match the selected group in the island view and its AppKit panel.
/// The top stays anchored when the first three rows appear or disappear.
struct IslandShelfLayout {
    let enabled: Bool
    let listHeight: CGFloat
    let messageHeight: CGFloat
    let progressHeight: CGFloat
    var headerHeight: CGFloat { listHeight > 0 ? 32 : 0 }
    var height: CGFloat {
        let content = headerHeight + messageHeight + listHeight + progressHeight
        return content > 0 ? content + 8 : 0
    }

    static let rowHeight: CGFloat = 58
    static let visibleRows = 3
    let group: ShelfGroup
    let entries: [ShelfItem]

    private struct ShelfSelection {
        let items: [ShelfItem]
        let preferred: ShelfGroup

        @MainActor init(_ model: AppModel, selection: ShelfGroup?, enabled: Bool) {
            items = enabled ? model.shelf.items : []
            preferred = selection ?? (model.shelf.recording == true ? .history : .saved)
        }

        func group(hasMatches: Bool) -> ShelfGroup {
            hasMatches ? preferred : (preferred == .saved ? .history : .saved)
        }
    }

    @MainActor private static func isEnabled(_ model: AppModel) -> Bool {
        model.prefs.action(.shelf, at: .island) == .shelf
    }

    // Recheck the live group without building the filtered list for every wheel event.
    @MainActor static func acceptsWheel(_ model: AppModel, selection: ShelfGroup?, rows: ShelfGroup?) -> Bool {
        guard let rows, isEnabled(model) else { return false }
        let source = ShelfSelection(model, selection: selection, enabled: true)
        guard !source.items.isEmpty else { return false }
        let matches = source.items.contains { $0.belongs(to: source.preferred) }
        return rows == source.group(hasMatches: matches)
    }

    @MainActor init(_ model: AppModel, selection: ShelfGroup? = nil) {
        enabled = Self.isEnabled(model)
        let source = ShelfSelection(model, selection: selection, enabled: enabled)
        let filtered = source.items.filter { $0.belongs(to: source.preferred) }
        group = source.group(hasMatches: !filtered.isEmpty)
        entries = filtered.isEmpty ? source.items : filtered
        listHeight = CGFloat(min(Self.visibleRows, entries.count)) * Self.rowHeight
        messageHeight = enabled && model.shelf.message != nil ? 36 : 0
        progressHeight = enabled && model.shelf.pinningID != nil ? 28 : 0
    }
}

private struct ShelfThumbnail: View {
    let item: ShelfItem
    @State private var preview: CGImage?

    var body: some View {
        Group {
            if let preview {
                Image(decorative: preview, scale: 2).resizable().scaledToFit()
            } else {
                Image(systemName: item.kind.symbol).foregroundStyle(.secondary)
            }
        }
        .task(id: item.id) {
            let image = await item.thumbnail()
            if !Task.isCancelled { preview = image }
        }
        .accessibilityLabel(item.title)
    }
}

private extension ShelfGroup {
    var title: String { L10n.text(self == .history ? "Shelf.history" : "Shelf.storage") }
}

private struct ShelfClearRequest: Equatable {
    let historyOnly: Bool
    let ids: [UUID]
}

struct ShelfView: View {
    let model: AppModel
    var island: IslandPresentation?
    @State private var targeted = false
    @State private var feedback: String?
    @State private var confirmation: ShelfClearRequest?
    @State private var reset: Task<Void, Never>?
    @State private var capturing = false
    @State private var topItem: UUID?

    private var shelf: ShelfStore { model.shelf }
    private var available: Bool {
        island == nil ? model.prefs.isEnabled(.shelf) : model.prefs.action(.shelf, at: .island) == .shelf
    }
    private var history: [ShelfItem] { shelf.items.filter(\.isRecent) }
    private var saved: [ShelfItem] { shelf.items.filter(\.isPinned) }
    private func flash(_ label: String) {
        reset?.cancel()
        feedback = label
        reset = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1250))
            if !Task.isCancelled { feedback = nil }
        }
    }

    private func capture() {
        guard available, !capturing else { return }
        guard shelf.recording != nil else {
            island?.jump?(.detail(.shelf))
            return
        }
        guard !model.testing else { return }
        island?.pinShelf?()
        confirmation = nil
        feedback = nil
        capturing = true
        Task { @MainActor in
            defer { capturing = false }
            guard available else { return }
            if await shelf.captureCurrent(from: .general), available {
                island?.shelfGroup = .saved
                topItem = saved.first?.id
                flash(L10n.text("Shelf.saved"))
            }
        }
    }

    var body: some View {
        Group {
            if let island {
                let layout = IslandShelfLayout(model, selection: island.shelfGroup)
                VStack(spacing: 0) {
                    IslandShortcuts(model: model, state: island, capture: capture)
                    if layout.height > 0 {
                        VStack(spacing: 0) {
                            if layout.listHeight > 0 {
                                inlineHeader(layout.group).frame(height: layout.headerHeight).padding(.horizontal, 7)
                                    .background { IslandShelfMarker(header: true, group: layout.group).allowsHitTesting(false) }
                            }
                            if let note = shelf.message { warning(note).frame(height: layout.messageHeight) }
                            if shelf.pinningID != nil { progress.frame(height: layout.progressHeight) }
                            if layout.listHeight > 0 {
                                islandList(layout)
                            }
                        }
                        .padding(.horizontal, 8)
                        .frame(height: layout.height, alignment: .top)
                    }
                }
            } else {
                standalone
            }
        }
        .font(.system(size: 12))
        .onChange(of: shelf.message) { _, message in
            if message != nil { confirmation = nil; feedback = nil }
        }
        .onChange(of: shelf.items.map(\.id)) { _, ids in
            confirmation = nil
            if ids.isEmpty { feedback = nil; island?.shelfGroup = nil; topItem = nil }
        }
        .onChange(of: saved.map(\.id)) { confirmation = nil }
        .onChange(of: history.map(\.id)) { confirmation = nil }
        .onDisappear { reset?.cancel(); feedback = nil; confirmation = nil }
    }

    @ViewBuilder private func inlineHeader(_ group: ShelfGroup) -> some View {
        if confirmation != nil { confirmClear }
        else {
            HStack(spacing: 4) {
                if history.isEmpty || saved.isEmpty {
                    Text(group.title).fontWeight(.medium)
                } else {
                    Picker(L10n.text("Shelf.title"), selection: Binding(
                        get: { group }, set: { island?.pinShelf?(); island?.shelfGroup = $0; topItem = nil }
                    )) {
                        Text(ShelfGroup.history.title).tag(ShelfGroup.history)
                        Text(ShelfGroup.saved.title).tag(ShelfGroup.saved)
                    }.pickerStyle(.segmented).labelsHidden().controlSize(.small).frame(maxWidth: 174)
                }
                Spacer(minLength: 0)
                if let feedback { Text(feedback).foregroundStyle(.mint) }
                else {
                    let count = group == .history ? history.count : saved.count
                    Text(count == 1 ? L10n.text("Shelf.oneItem") : L10n.format("Shelf.count", count))
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                clearButton(historyOnly: group == .history)
            }.lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private var standalone: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let recording = shelf.recording {
                HStack(spacing: 8) {
                    Button(action: capture) {
                        Label(L10n.text("Shelf.capture"), systemImage: "plus.circle.fill")
                            .padding(.horizontal, 4).frame(height: 26)
                    }.buttonStyle(QuietPress()).disabled(capturing)
                    Spacer(minLength: 0)
                    Toggle(L10n.text("Shelf.recording"), isOn: Binding(
                        get: { recording }, set: { if available { shelf.chooseRecording($0) } }
                    )).toggleStyle(.switch).controlSize(.small)
                }
            } else {
                guidance
            }
            if confirmation != nil { confirmClear }
            if let note = shelf.message { warning(note) }
            dropZone
            HStack {
                Text(L10n.format("Shelf.usage", shelf.items.count,
                                 ByteCountFormatter.string(fromByteCount: Int64(shelf.usedBytes), countStyle: .decimal)))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                Spacer(minLength: 2)
                if !shelf.items.isEmpty { clearButton(historyOnly: false) }
            }
            if !history.isEmpty { section(.history, items: history) }
            if !saved.isEmpty { section(.saved, items: saved) }
            if shelf.items.isEmpty {
                Text(L10n.text("Shelf.empty")).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var guidance: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(L10n.text("Shelf.remember"), systemImage: "clock.arrow.circlepath")
                .font(.headline).accessibilityAddTraits(.isHeader)
            Text(L10n.text("Shelf.guide")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(L10n.text("Shelf.enable")) { if available { shelf.chooseRecording(true) } }
                    .buttonStyle(.borderedProminent)
                Button(L10n.text("Shelf.manual")) { if available { shelf.chooseRecording(false) } }
            }.controlSize(.small)
        }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
    }

    private var progress: some View {
        HStack(spacing: 6) {
            ProgressView(value: shelf.pinProgress).progressViewStyle(.linear)
                .accessibilityLabel(L10n.text("Shelf.backup"))
            Text(shelf.pinProgress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            Button(L10n.text("Shelf.cancel")) { shelf.cancelPin() }.controlSize(.small)
        }.padding(.horizontal, 6)
    }

    private func request(historyOnly: Bool) -> ShelfClearRequest {
        ShelfClearRequest(historyOnly: historyOnly, ids: shelf.clearableIDs(historyOnly: historyOnly))
    }

    private func clearButton(historyOnly: Bool) -> some View {
        Button(L10n.text(historyOnly ? "Shelf.clearHistory" : "Shelf.clear")) {
            guard available else { return }
            island?.pinShelf?()
            shelf.dismissMessage()
            confirmation = request(historyOnly: historyOnly)
        }.buttonStyle(QuietPress())
            .disabled(shelf.pinningID != nil || request(historyOnly: historyOnly).ids.isEmpty)
            .help(L10n.text(historyOnly ? "Shelf.confirmHistory" : "Shelf.confirmNote"))
    }

    private var confirmClear: some View {
        HStack {
            Text(L10n.text(confirmation?.historyOnly == true ? "Shelf.confirmHistory" : "Shelf.confirm"))
                .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 2)
            Button(L10n.text(confirmation?.historyOnly == true ? "Shelf.clearHistory" : "Shelf.clear"), role: .destructive) {
                defer { confirmation = nil }
                guard available, let pending = confirmation,
                      shelf.confirmClear(historyOnly: pending.historyOnly, ids: pending.ids) else { return }
                feedback = nil
            }
            Button(L10n.text("Shelf.cancel")) { confirmation = nil }
        }.controlSize(.small)
    }

    private func warning(_ note: String) -> some View {
        HStack {
            Hint(note, icon: "exclamationmark.triangle", warning: true)
            if let decision = shelf.failedChoice {
                Button(L10n.text("Shelf.retry")) {
                    if available { shelf.chooseRecording(decision) }
                }.controlSize(.small)
            } else {
                SmallIcon(L10n.text("Shelf.gone"), "xmark", size: 10) { shelf.dismissMessage() }
            }
        }
    }

    private var dropZone: some View {
        HStack(spacing: 6) {
            Image(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
            Text(targeted ? L10n.text("Shelf.release") : feedback ?? L10n.text("Shelf.drag"))
                .lineLimit(1).minimumScaleFactor(0.82)
        }
        .foregroundStyle(targeted ? Color.accentColor : Color.secondary)
        .frame(maxWidth: .infinity, minHeight: shelf.items.isEmpty ? 48 : 30)
        .background(targeted ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.secondary.opacity(0.5),
                    style: StrokeStyle(lineWidth: 0.8, dash: [4, 3])))
        .overlay { ShelfDropZone(model: model, targeted: $targeted) }
    }

    private func section(_ category: ShelfGroup, items: [ShelfItem]) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(category.title).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
                Text(items.count, format: .number).foregroundStyle(.secondary)
                Spacer()
                if category == .history { clearButton(historyOnly: true) }
            }.frame(height: 26)
            ForEach(items) { item in
                Divider()
                row(item, in: category).padding(.vertical, 4)
                if shelf.pinningID == item.id && (category == .saved || !item.isPinned) { progress.padding(.bottom, 5) }
            }
        }
    }

    private func row(_ item: ShelfItem, in group: ShelfGroup) -> some View {
        HStack(spacing: 3) {
            HStack(spacing: 3) {
                if item.kind == .image {
                    ShelfThumbnail(item: item).frame(width: 42, height: 36).accessibilityHidden(true)
                } else {
                    Image(systemName: item.kind.symbol).foregroundStyle(.secondary)
                        .frame(width: 20).accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.preview).lineLimit(island != nil && item.kind == .file ? 2 : 3).truncationMode(.tail)
                    if item.isOrphan {
                        Text(L10n.text("Shelf.orphan")).font(.caption).foregroundStyle(.orange)
                    } else if item.kind == .file {
                        Text(L10n.text(item.hasBackup ? "Shelf.backedUp" : "Shelf.reference"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            }
            .overlay(ShelfDragHandle(item: item, begin: island?.pinShelf)).help(L10n.text("Shelf.dragOut"))
            actions(item, in: group)
        }
    }

    @ViewBuilder private func actions(_ item: ShelfItem, in group: ShelfGroup) -> some View {
        let busy = shelf.pinningID != nil
        if item.kind == .file && item.isPinned && !item.hasBackup {
            SmallIcon(L10n.text("Shelf.backup"), "doc.badge.plus", size: 12, disabled: busy) {
                guard available else { return }
                island?.pinShelf?()
                confirmation = nil
                shelf.saveBackup(item.id)
            }.accessibilityHint(item.title)
        }
        SmallIcon(L10n.text(item.isPinned ? "Shelf.unpin" : "Shelf.pin"),
                  item.isPinned ? "pin.fill" : "pin", size: 12, disabled: busy) {
            guard available else { return }
            island?.pinShelf?()
            confirmation = nil
            // Keep the visible list and its scroll position, even when paused
            // or when a file finishes copying after this click.
            island?.shelfGroup = group
            shelf.togglePin(item.id)
        }.accessibilityHint(item.title)
        SmallIcon(L10n.text("Shelf.copy"), "doc.on.doc", size: 12) {
            guard available, !model.testing else { return }
            island?.pinShelf?()
            confirmation = nil
            guard !capturing else { return }
            capturing = true
            Task { @MainActor in
                defer { capturing = false }
                guard available else { return }
                if await shelf.copyCurrent(item.id, to: .general) { flash(L10n.text("Shelf.copied")) }
            }
        }.accessibilityHint(item.title)
        SmallIcon(L10n.text(group == .history ? "Shelf.removeRecent" : "Shelf.removeSaved"), "xmark", size: 10, disabled: shelf.pinningID == item.id) {
            guard available else { return }
            island?.pinShelf?()
            shelf.remove(item.id, from: group)
            confirmation = nil
            feedback = nil
        }.accessibilityHint(item.title)
    }

    private func islandList(_ layout: IslandShelfLayout) -> some View {
        let entries = layout.entries
        func move(_ delta: Int) -> KeyPress.Result {
            let current = entries.firstIndex { $0.id == topItem } ?? 0
            let next = current + delta
            guard next >= 0, next + IslandShelfLayout.visibleRows <= entries.count else { return .ignored }
            topItem = entries[next].id
            return .handled
        }
        return ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(entries) { item in
                    row(item, in: layout.group)
                        .frame(height: IslandShelfLayout.rowHeight)
                        .overlay(alignment: .bottom) {
                            if item.id != entries.last?.id { Divider() }
                        }
                        .accessibilityElement(children: .contain)
                        .id(item.id)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 8)
            .background { IslandShelfMarker(header: false, group: layout.group).allowsHitTesting(false) }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollPosition(id: $topItem, anchor: .top)
        .frame(height: layout.listHeight)
        .accessibilityLabel(layout.group.title)
        .focusable()
        .onKeyPress(.upArrow) { move(-1) }
        .onKeyPress(.downArrow) { move(1) }
        .id(layout.group)
    }
}
