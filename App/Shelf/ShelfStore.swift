import AppKit
import BarSpaceCore
import ImageIO
import Observation
import Darwin

enum ShelfIssue: Error {
    case protected, unsupported, filesOnly, file, missing, full, totalSize, imageData, changed, write
    case storage, directory, orphan

    func message(capacity: Int, bytes: Int) -> String {
        switch self {
        case .protected: L10n.text("Shelf.store.protected")
        case .unsupported: L10n.text("Shelf.store.unsupported")
        case .filesOnly: L10n.text("Shelf.filesOnly")
        case .file: L10n.text("Shelf.store.file")
        case .missing: L10n.text("Shelf.store.missing")
        case .full: L10n.format("Shelf.store.full", capacity)
        case .totalSize: L10n.format("Shelf.store.totalSize", ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
        case .imageData: L10n.text("Shelf.store.imageData")
        case .changed: L10n.text("Shelf.store.changed")
        case .write: L10n.text("Shelf.store.write")
        case .storage: L10n.text("Shelf.store.storage")
        case .directory: L10n.text("Shelf.store.directory")
        case .orphan: L10n.text("Shelf.store.orphan")
        }
    }
}

enum ShelfGroup: Hashable, Sendable {
    case history, saved
}

struct ShelfItem: Identifiable, Sendable, Codable {
    private enum CodingKeys: CodingKey {
        case id, title, preview, content, isRecent, isPinned, backup
    }

    func belongs(to group: ShelfGroup) -> Bool {
        group == .history ? isRecent : isPinned
    }

    enum Kind { case file, text, image }

    private(set) var id = UUID()
    let title: String
    let preview: String
    fileprivate var content: Content
    fileprivate weak var store: ShelfStore?
    // History membership and protection are independent. Both views refer to
    // this same id, payload and optional file backup.
    fileprivate(set) var isRecent = false
    fileprivate(set) var isPinned = false
    fileprivate var backup: FileReference?
    var hasBackup: Bool { backup != nil }
    var isOrphan: Bool { hasBackup && !isPinned }
    var kind: Kind {
        switch content {
        case .file: .file
        case .text: .text
        case .image: .image
        }
    }
    var fileURL: URL? {
        if case let .file(reference) = content { return backup?.url ?? reference.url }
        return nil
    }

    struct FileReference: Equatable, Sendable, Codable {
        let url: URL
        let device: dev_t
        let inode: ino_t
        let created: Int
        let nanos: Int
        let size: Int
        let modified: Int
        let modifiedNanos: Int

        init?(_ url: URL) {
            guard url.isFileURL, ["", "localhost"].contains(url.host(percentEncoded: true)?.lowercased() ?? ""),
                  url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
                  url.path.hasPrefix("/"), !url.path.hasPrefix("//"), !url.path.utf8.contains(0) else { return nil }
            let file = URL(fileURLWithPath: url.path, isDirectory: url.hasDirectoryPath).standardizedFileURL
            guard let values = try? file.resourceValues(forKeys: [.volumeIsLocalKey, .isReadableKey, .isDirectoryKey, .isRegularFileKey]),
                  values.volumeIsLocal == true, values.isReadable == true,
                  values.isRegularFile == true || values.isDirectory == true else { return nil }
            var s = stat()
            guard lstat(file.path, &s) == 0, [S_IFDIR, S_IFREG].contains(s.st_mode & S_IFMT) else { return nil }
            self.url = URL(fileURLWithPath: file.path, isDirectory: values.isDirectory == true)
            device = s.st_dev
            inode = s.st_ino
            created = s.st_birthtimespec.tv_sec
            nanos = s.st_birthtimespec.tv_nsec
            size = Int(s.st_size)
            modified = s.st_mtimespec.tv_sec
            modifiedNanos = s.st_mtimespec.tv_nsec
        }

        func matches(_ s: stat) -> Bool {
            device == s.st_dev && inode == s.st_ino && created == s.st_birthtimespec.tv_sec &&
            nanos == s.st_birthtimespec.tv_nsec && size == s.st_size &&
            modified == s.st_mtimespec.tv_sec && modifiedNanos == s.st_mtimespec.tv_nsec
        }

        var available: Bool {
            var s = stat()
            return lstat(url.path, &s) == 0 && matches(s) && access(url.path, R_OK) == 0
        }
    }

    fileprivate enum Content: Sendable, Codable {
        case file(FileReference)
        case text(ShelfStorage.Payload)
        case image(ShelfStorage.Payload, String)

        var payload: ShelfStorage.Payload? {
            switch self {
            case .file: nil
            case .text(let body), .image(let body, _): body
            }
        }

        func same(as other: Content) -> Bool {
            switch (self, other) {
            case let (.file(a), .file(b)): a == b
            case let (.text(a), .text(b)): a.digest == b.digest
            case let (.image(a, x), .image(b, y)): x == y && a.digest == b.digest
            default: false
            }
        }
    }

    fileprivate var bytes: Int {
        switch content {
        case .file: backup?.size ?? 0
        case .text(let payload), .image(let payload, _): payload.size
        }
    }

    fileprivate var stored: URL? {
        switch content {
        case .file: backup?.url
        case .text(let payload), .image(let payload, _): payload.url
        }
    }

    @MainActor func dragWriter() -> (any NSPasteboardWriting)? {
        store?.writer(for: id)
    }
}

/// Read each declared representation only once, using the same checks for both paths.
private struct ShelfReader: Sendable {
    let storage: ShelfStorage
    let byteLimit: Int
    let capacity: Int

    func batch(_ board: NSPasteboard, generation: Int, filesOnly: Bool = false, automatic: Bool = false) throws -> [ShelfItem] {
        guard board.changeCount == generation else { throw ShelfIssue.changed }
        guard let types = board.types, !types.isEmpty else { throw ShelfIssue.unsupported }
        guard !Self.isProtected(types) else { throw ShelfIssue.protected }
        guard let sources = board.pasteboardItems, !sources.isEmpty else { throw ShelfIssue.unsupported }
        guard !sources.contains(where: { Self.isProtected($0.types) }) else { throw ShelfIssue.protected }
        if filesOnly && !sources.allSatisfy({ $0.types.contains(.fileURL) }) { throw ShelfIssue.filesOnly }
        var result = [ShelfItem]()
        var remaining = byteLimit
        do {
            for item in sources {
                try Task.checkCancellation()
                guard board.changeCount == generation else { throw ShelfIssue.changed }
                let incoming = try autoreleasepool { try readItem(item, remaining: remaining) }
                // A ZIP published by the share extension has its own retention policy.
                if automatic, let url = incoming.fileURL,
                   url.resolvingSymlinksInPath().path.contains("/BarSpace/Transfers/Items/") {
                    throw ShelfIssue.protected
                }
                if result.contains(where: { $0.content.same(as: incoming.content) }) {
                    if let url = incoming.stored { storage.discard(url.deletingLastPathComponent()) }
                    continue
                }
                result.append(incoming)
                remaining -= incoming.bytes
                guard result.count <= capacity else { throw ShelfIssue.full }
            }
            guard board.changeCount == generation else { throw ShelfIssue.changed }
            return result
        } catch {
            for item in result { if let url = item.stored { storage.discard(url.deletingLastPathComponent()) } }
            throw error
        }
    }
    private static func isProtected(_ types: [NSPasteboard.PasteboardType]) -> Bool {
        types.contains {
            let name = $0.rawValue.lowercased()
            return name.contains("confidential") || name.contains("concealed") || name.contains("transient")
                || name == "com.agilebits.onepassword"
        }
    }


    static func fileItem(_ url: URL) throws -> ShelfItem {
        guard let file = ShelfItem.FileReference(url), !ShelfStorage.owns(file.url) else { throw ShelfIssue.file }
        return ShelfItem(title: file.url.lastPathComponent, preview: file.url.lastPathComponent, content: .file(file))
    }

    static func imageTitle(_ data: Data, type: NSPasteboard.PasteboardType) throws -> String {
        // Keep the original encoded representation. Never expand pixels for the shelf.
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == type.rawValue,
              CGImageSourceGetStatus(source) == .statusComplete,
              let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = metadata[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = metadata[kCGImagePropertyPixelHeight] as? Int, height > 0 else { throw ShelfIssue.imageData }
        return L10n.format("Shelf.store.image", width, height)
    }

    private func readItem(_ item: NSPasteboardItem, remaining: Int) throws -> ShelfItem {
        if item.types.contains(.fileURL) {
            guard let value = item.string(forType: .fileURL), let url = URL(string: value) else { throw ShelfIssue.file }
            return try Self.fileItem(url)
        }
        let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff, .init("public.jpeg")]
        if let type = imageTypes.first(where: { item.types.contains($0) }) {
            guard let data = item.data(forType: type) else { throw ShelfIssue.imageData }
            guard data.count <= remaining else { throw ShelfIssue.totalSize }
            let title = try Self.imageTitle(data, type: type)
            return ShelfItem(title: title, preview: title, content: .image(try storage.save(data), type.rawValue))
        }
        guard item.types.contains(.string), let data = item.data(forType: .string), !data.isEmpty else {
            throw ShelfIssue.unsupported
        }
        guard data.count <= remaining else { throw ShelfIssue.totalSize }
        // Keep a bounded title without allocating another copy of a large text selection.
        let preview: String = try data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            var start = 0
            var preview = ""
            while start < bytes.count {
                try Task.checkCancellation()
                var end = min(start + 1_048_576, bytes.count)
                while end < bytes.count && end > start && bytes[end] & 0xc0 == 0x80 { end -= 1 }
                guard end > start, let block = String(bytes: bytes[start..<end], encoding: .utf8) else {
                    throw ShelfIssue.unsupported
                }
                if start == 0 { preview = String(block.unicodeScalars.prefix(256)) }
                start = end
            }
            return preview
        }
        let line = preview.prefix(80).split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let title = line.trimmingCharacters(in: .whitespaces)

        let label = title.isEmpty ? L10n.text("Shelf.store.text") : title
        return ShelfItem(title: label, preview: preview.isEmpty ? label : preview, content: .text(try storage.save(data)))
    }
}

@MainActor @Observable final class ShelfStore {
    private(set) var items: [ShelfItem] = []
    var awaitingUpdateItems = false
    private var notice: String?
    private(set) var failedChoice: Bool?
    var message: String? {
        if awaitingUpdateItems { return L10n.text("Shelf.restoring") }
        guard let failedChoice else { return notice }
        return L10n.text(failedChoice ? "Shelf.enableFailed" : "Shelf.pauseFailed")
    }
    private(set) var recording: Bool?
    private(set) var pinningID: UUID?
    private(set) var pinProgress = 0.0
    var countLabel: String {
        items.count == 1 ? L10n.text("Shelf.oneItem") : L10n.format("Shelf.count", items.count)
    }
    private struct Publication {
        let board: NSPasteboard
        let change: Int
        let file: ShelfItem.FileReference
    }
    // A file URL we just put on the clipboard must survive unpinning and removal.
    private var publication: Publication?
    private func cost(_ entries: [ShelfItem]) -> Int {
        var total = entries.reduce(0) { $0 + $1.bytes }
        if let file = publication?.file, !entries.contains(where: { $0.backup == file }) {
            total += file.size
        }
        return total
    }
    var usedBytes: Int { cost(items) }

    @ObservationIgnored private var activeReads = 0
    @ObservationIgnored private var activeCopies = 0
    var updateBusy: Bool { activeReads > 0 || pinningID != nil || screenshotPending || activeCopies > 0 }

    #if BARSPACE_NATIVE_TESTS
    @ObservationIgnored var onReadStaged: ((URL?) -> Void)?
    #endif

    func hasContentAtRiskOnUpdate() -> Bool {
        retirePublication()
        return !items.isEmpty || publication != nil || updateBusy
    }

    private func retirePublication(force: Bool = false) {
        guard let lease = publication, force || lease.board.changeCount != lease.change else { return }
        publication = nil
        if !items.contains(where: { $0.backup == lease.file }) {
            storage?.discard(lease.file.url.deletingLastPathComponent())
        }
    }

    private let capacity: Int
    private let byteLimit: Int
    @ObservationIgnored private var storage: ShelfStorage?
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var copying: Task<Void, Never>?
    @ObservationIgnored private var pending: Task<[ShelfItem], Error>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var pinRevision = 0
    @ObservationIgnored private var screenshotPending = false
    @ObservationIgnored private var screenshotRevision = 0
    @ObservationIgnored private var observed: NSPasteboard.Name?
    @ObservationIgnored private var lastChange = 0
    @ObservationIgnored var onChoice: ((Bool) -> Bool)?

    init(capacity: Int = 50, byteLimit: Int = 1_000_000_000) {
        self.capacity = capacity
        self.byteLimit = byteLimit
    }

    private func session() throws -> ShelfStorage {
        guard !awaitingUpdateItems else { throw ShelfIssue.changed }
        if let storage { return storage }
        let new = try ShelfStorage()
        storage = new
        return new
    }

    func configure(_ choice: Bool?, active: Bool) {
        recording = choice
        if active && choice == true && !awaitingUpdateItems {
            if monitor == nil { startRecording(on: .general) }
        } else {
            stopRecording()
        }
    }

    func chooseRecording(_ enabled: Bool) {
        failedChoice = nil
        if !enabled { stopRecording() }
        if let onChoice {
            if !onChoice(enabled) { failedChoice = enabled }
        } else { recording = enabled }
    }

    func startRecording(on board: NSPasteboard, interval: TimeInterval? = nil) {
        stopRecording()
        // Never import the clipboard that predates consent, startup or wake.
        observed = board.name
        lastChange = board.changeCount
        monitor = Task { @MainActor [weak self] in
            var burstUntil = ContinuousClock.now
            while !Task.isCancelled {
                let burst = interval == nil && ContinuousClock.now < burstUntil
                let delay = interval ?? (burst ? 0.08 : 0.5)
                do { try await Task.sleep(for: .seconds(delay), tolerance: .milliseconds(burst ? 5 : 30)) }
                catch { return }
                guard let self, !Task.isCancelled else { return }
                let change = board.changeCount
                guard change != lastChange, pending == nil else { continue }
                lastChange = change
                retirePublication()
                await record(from: board)
                burstUntil = .now + .milliseconds(440)
            }
        }
    }

    func stopRecording() {
        screenshotRevision &+= 1
        monitor?.cancel()
        monitor = nil
        observed = nil
        invalidateRead()
    }

    private func invalidateRead() {
        generation &+= 1
        pending?.cancel()
        pending = nil
    }

    func shutdown() {
        stopRecording()
        retirePublication(force: true)
        clear()
        storage = nil
    }

    @discardableResult
    func record(from board: NSPasteboard) async -> Bool {
        await read(board, manual: false)
    }

    func captureCurrent(from board: NSPasteboard) async -> Bool {
        await read(board, manual: true)
    }

    private func read(_ board: NSPasteboard, manual: Bool) async -> Bool {
        invalidateRead()
        let revision = generation
        let name = board.name
        let change = board.changeCount
        if observed == name { lastChange = change }
        do {
            let reader = ShelfReader(storage: try session(), byteLimit: byteLimit, capacity: capacity)
            let job = Task.detached(priority: manual ? .userInitiated : .utility) {
                try autoreleasepool {
                    try reader.batch(NSPasteboard(name: name), generation: change, automatic: !manual)
                }
            }
            pending = job
            // Cancellation detaches pending immediately. Every read still owns
            // its staged files until it has inserted or discarded the batch.
            activeReads += 1
            defer {
                if generation == revision { pending = nil }
                activeReads -= 1
            }
            let batch = try await job.value
            #if BARSPACE_NATIVE_TESTS
            onReadStaged?(batch.first?.stored)
            #endif
            guard generation == revision, !Task.isCancelled, board.changeCount == change else {
                discard(batch, keeping: [])
                return manual && revision == generation ? fail(.changed) : false
            }
            return insert(batch, manual: manual)
        } catch {
            guard generation == revision, !Task.isCancelled else { return false }
            let issue = error as? ShelfIssue ?? .storage
            if !manual && [.protected, .unsupported, .changed].contains(issue) { return false }
            return fail(issue)
        }
    }

    // Explicit file drops must finish while the drag pasteboard is still valid.
    @discardableResult
    func capture(from board: NSPasteboard, filesOnly: Bool = false) -> Bool {
        do {
            let reader = ShelfReader(storage: try session(), byteLimit: byteLimit, capacity: capacity)
            return insert(try reader.batch(board, generation: board.changeCount, filesOnly: filesOnly), manual: true)
        } catch { return fail(error as? ShelfIssue ?? .storage) }
    }

    @discardableResult
    func acceptFiles(_ urls: [URL]) -> Bool {
        guard !awaitingUpdateItems else { return false }
        guard !urls.isEmpty else { return fail(.unsupported) }
        do { return insert(try urls.map(ShelfReader.fileItem), manual: true) }
        catch { return fail(error as? ShelfIssue ?? .file) }
    }

    private func discard(_ old: [ShelfItem], keeping next: [ShelfItem]) {
        var live = Set(next.compactMap(\.stored))
        if let url = publication?.file.url { live.insert(url) }
        for url in old.compactMap(\.stored) where !live.contains(url) {
            storage?.discard(url.deletingLastPathComponent())
        }
    }

    private func replace(_ next: [ShelfItem]) {
        retirePublication()
        let old = items
        items = next
        discard(old, keeping: next)
        notice = nil
    }

    private func insert(_ batch: [ShelfItem], manual: Bool, preserveAll: Bool = false) -> Bool {
        var next = items
        var added = Set<UUID>()
        defer { discard(batch, keeping: items) }
        for candidate in batch.reversed() {
            var entry = candidate
            if let index = next.firstIndex(where: { $0.content.same(as: candidate.content) }) {
                entry = next.remove(at: index)
                // A digest can outlive its temporary file. Keep the row and its
                // memberships, but let a new capture repair a missing payload.
                if let old = entry.content.payload, !old.identity.available {
                    guard candidate.content.payload?.identity.available == true else { return fail(.storage) }
                    entry.content = candidate.content
                }
            }
            entry.store = self
            if manual { entry.isPinned = true }
            if !manual || candidate.isRecent { entry.isRecent = true }
            next.insert(entry, at: 0)
            added.insert(entry.id)
        }
        if preserveAll { added.formUnion(items.map(\.id)) }
        guard let fitted = fitting(next, preserving: added) else { return false }
        replace(fitted)
        return true
    }

    private func fitting(_ entries: [ShelfItem], preserving ids: Set<UUID>) -> [ShelfItem]? {
        var next = entries
        retirePublication()
        var size = cost(next)
        while next.count > capacity || size > byteLimit {
            guard let i = next.lastIndex(where: {
                !$0.isPinned && !$0.isOrphan && !ids.contains($0.id) && $0.id != pinningID
            }) else {
                fail(next.count > capacity ? .full : .totalSize)
                return nil
            }
            size -= next.remove(at: i).bytes
        }
        return next
    }

    func togglePin(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), id != pinningID else { return }
        var entry = items[index]
        if !entry.isPinned, case .file(let source) = entry.content, !entry.hasBackup {
            if !source.url.hasDirectoryPath {
                saveBackup(id)
                return
            }
            // Folders stay references in both groups. Never pin a replacement.
            guard source.available else { fail(.file); return }
        }
        entry.isPinned.toggle()
        // Unpinning never destroys the user's last copy.
        if !entry.isPinned { entry.isRecent = true }
        if !entry.isPinned, entry.hasBackup, case .file(let original) = entry.content, original.available {
            entry.backup = nil
        }
        var next = items
        next[index] = entry
        replace(next)
        if entry.isOrphan { fail(.orphan) }
    }

    func saveBackup(_ id: UUID) {
        guard pinningID == nil, let entry = items.first(where: { $0.id == id }),
              !entry.hasBackup, case .file(let source) = entry.content else { return }
        retirePublication()
        let protected = cost(items.filter { $0.isPinned || $0.isOrphan })
        let limit = byteLimit - protected
        guard source.size <= limit else { fail(.totalSize); return }
        guard let session = try? session() else { fail(.storage); return }
        pinningID = id
        pinProgress = 0
        notice = nil
        pinRevision &+= 1
        let revision = pinRevision
        copying = Task.detached(priority: .utility) { [weak self] in
            do {
                let copy = try await session.copy(source, limit: limit) { [weak self] value in
                    await self?.progress(value, revision: revision)
                }
                guard let self else { session.discard(copy.url.deletingLastPathComponent()); return }
                await self.finishPin(copy, revision: revision)
            } catch {
                await self?.pinFailed(error as? ShelfIssue ?? .storage, revision: revision)
            }
        }
    }

    private func progress(_ value: Double, revision: Int) {
        if revision == pinRevision { pinProgress = value }
    }

    private func pinFailed(_ issue: ShelfIssue, revision: Int) {
        guard pinRevision == revision else { return }
        cancelPin()
        fail(issue)
    }

    private func finishPin(_ copy: ShelfItem.FileReference, revision: Int) {
        defer {
            if !items.contains(where: { $0.backup == copy }) {
                storage?.discard(copy.url.deletingLastPathComponent())
            }
        }
        guard revision == pinRevision, let id = pinningID, let i = items.firstIndex(where: { $0.id == id }) else { return }
        defer { cancelPin() }
        var next = items
        next[i].backup = copy
        next[i].isPinned = true
        guard let fitted = fitting(next, preserving: [id]) else { return }
        replace(fitted)
    }

    func cancelPin() {
        pinRevision &+= 1
        copying?.cancel()
        copying = nil
        pinningID = nil
        pinProgress = 0
    }

    func remove(_ id: UUID) {
        if pinningID == id { cancelPin() }
        replace(items.filter { $0.id != id })
    }

    func remove(_ id: UUID, from group: ShelfGroup) {
        guard let index = items.firstIndex(where: { $0.id == id }), pinningID != id else { return }
        let entry = items[index]
        guard entry.belongs(to: group) else { return }
        guard entry.isPinned && entry.isRecent else { remove(id); return }
        if group == .saved {
            togglePin(id)
        } else {
            var next = items
            next[index].isRecent = false
            replace(next)
        }
    }

    func clearableIDs(historyOnly: Bool) -> [UUID] {
        items.filter { !historyOnly || ($0.isRecent && !$0.isOrphan) }.map(\.id)
    }

    /// A preference save failure must never prevent the user from deleting data.
    @discardableResult
    func confirmClear(historyOnly: Bool, ids: [UUID]) -> Bool {
        guard pinningID == nil, notice == nil, !ids.isEmpty,
              ids == clearableIDs(historyOnly: historyOnly) else { return false }
        if historyOnly { clearHistory() } else { clear() }
        return true
    }

    func clearHistory() {
        screenshotRevision &+= 1
        invalidateRead()
        if let id = pinningID, items.contains(where: { $0.id == id && !$0.isPinned }) { cancelPin() }
        var retained = items.filter { $0.isPinned || $0.isOrphan }
        for i in retained.indices where retained[i].isPinned { retained[i].isRecent = false }
        replace(retained)
        if items.contains(where: \.isOrphan) { fail(.orphan) }
    }

    func clear() {
        screenshotRevision &+= 1
        cancelPin()
        invalidateRead()
        replace([])
    }

    func dismissMessage() { notice = nil }

    @discardableResult private func fail(_ issue: ShelfIssue) -> Bool {
        notice = issue.message(capacity: capacity, bytes: byteLimit)
        return false
    }

    fileprivate func writer(for id: UUID, prepared: Data? = nil) -> NSPasteboardItem? {
        guard let item = items.first(where: { $0.id == id }) else {
            fail(.missing)
            return nil
        }
        let writer = NSPasteboardItem()
        let ready: Bool
        do {
            switch item.content {
            case .file(let original):
                let file = item.backup ?? original
                guard file.available else { fail(.file); return nil }
                ready = writer.setString(file.url.absoluteString, forType: .fileURL)
            case .text(let body):
                ready = writer.setData(try prepared ?? body.read(verify: false), forType: .string)
            case .image(let body, let type):
                ready = writer.setData(try prepared ?? body.read(verify: false), forType: .init(type))
            }
        } catch { fail(.storage); return nil }
        guard ready else { fail(.write); return nil }
        return writer
    }

    /// Keep integrity checks for large payloads off the UI thread. Drag setup
    /// maps the file after checking its identity, without hashing it again.
    func copyCurrent(_ id: UUID, to board: NSPasteboard) async -> Bool {
        guard let item = items.first(where: { $0.id == id }) else { return fail(.missing) }
        let body: ShelfStorage.Payload
        switch item.content {
        case .file: return copy(id, to: board)
        case .text(let data), .image(let data, _): body = data
        }
        activeCopies += 1
        defer { activeCopies -= 1 }
        let count = board.changeCount
        do {
            let bytes = try await Task.detached(priority: .userInitiated) { try body.read() }.value
            guard !Task.isCancelled, items.contains(where: { $0.id == id }) else { return false }
            guard count == board.changeCount else { return fail(.changed) }
            return copy(id, to: board, prepared: bytes)
        } catch { return fail(.storage) }
    }

    private func publish(_ writer: NSPasteboardItem, bytes: Data, type: NSPasteboard.PasteboardType,
                         on board: NSPasteboard) -> Bool {
        // AppKit cannot roll back a failed write. Never read the destination for a backup.
        let prepared = board.prepareForNewContents(with: [.currentHostOnly])
        guard board.changeCount == prepared else { return fail(.changed) }
        defer { if observed == board.name { lastChange = board.changeCount } }
        if !board.writeObjects([writer]) {
            // A competing writer owns the new generation. Never erase it to retry.
            guard board.changeCount == prepared else { return fail(.changed) }
            guard board.setData(bytes, forType: type) else { return fail(.write) }
        }
        retirePublication()
        return true
    }

    /// A screenshot is an explicit copy, never an instruction to enable history.
    /// The publishing plugin awaits one confirmation before submitting the next.
    func publishScreenshot(png: Data, saveToShelf: Bool, board: NSPasteboard,
                           enabled: Bool, canPublish: () -> Bool) async throws -> ScreenshotReceipt {
        func error(_ issue: ShelfIssue) -> NSError {
            NSError(domain: "BarSpace.ScreenshotOutput", code: 1, userInfo: [
                NSLocalizedDescriptionKey: issue.message(capacity: capacity, bytes: byteLimit)
            ])
        }
        try Task.checkCancellation()
        guard canPublish() else { throw CancellationError() }
        guard !awaitingUpdateItems, !screenshotPending else { throw error(.changed) }
        screenshotPending = true
        defer { screenshotPending = false }
        let change = board.changeCount
        let revision = screenshotRevision
        let record = enabled && recording == true
        let shouldStore = enabled && (saveToShelf || record)
        // Validate and stage the supplied bytes directly. Never read a user's clipboard.
        let destination = shouldStore && png.count <= byteLimit ? try? session() : nil
        let job = Task.detached(priority: .userInitiated) { () throws -> ShelfItem? in
            try Task.checkCancellation()
            guard png.starts(with: [137,80,78,71,13,10,26,10]),
                  png.suffix(12).elementsEqual([0,0,0,0,73,69,78,68,174,66,96,130]) else {
                throw ShelfIssue.imageData
            }
            let title = try ShelfReader.imageTitle(png, type: .png)
            guard let destination else { return nil }
            let body = try destination.save(png)
            return ShelfItem(title: title, preview: title, content: .image(body, NSPasteboard.PasteboardType.png.rawValue))
        }
        let entry: ShelfItem?
        do {
            entry = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
        } catch ShelfIssue.imageData { throw error(.imageData) }
        catch is CancellationError { throw CancellationError() }
        catch { entry = nil } // A storage error must not prevent the requested copy.
        var handedOff = false
        defer { if !handedOff, let entry { discard([entry], keeping: items) } }
        try Task.checkCancellation()
        guard canPublish() else { throw CancellationError() }
        let writer = NSPasteboardItem()
        guard writer.setData(png, forType: .png) else { throw error(.write) }
        guard board.changeCount == change else { throw error(.changed) }
        guard publish(writer, bytes: png, type: .png, on: board) else { throw error(.write) }
        guard shouldStore, revision == screenshotRevision else {
            return saveToShelf ? .copiedWithWarning(L10n.text("Shelf.screenshot.notSaved")) : .copied
        }
        guard var entry else {
            let issue: ShelfIssue = png.count > byteLimit ? .totalSize : .storage
            return .copiedWithWarning(issue.message(capacity: capacity, bytes: byteLimit))
        }
        entry.isRecent = record
        handedOff = true
        guard insert([entry], manual: saveToShelf, preserveAll: true) else {
            return .copiedWithWarning(message ?? L10n.text("Shelf.screenshot.notSaved"))
        }
        return saveToShelf ? .saved : .recorded
    }

    @discardableResult
    func copy(_ id: UUID, to board: NSPasteboard, prepared data: Data? = nil) -> Bool {
        let generation = board.changeCount
        guard let writer = writer(for: id, prepared: data) else { return false }
        // Materialize the one requested representation before touching the destination.
        guard writer.types.count == 1, let type = writer.types.first,
              let bytes = writer.data(forType: type), !bytes.isEmpty else { return fail(.write) }
        guard board.changeCount == generation else { return fail(.changed) }
        guard publish(writer, bytes: bytes, type: type, on: board) else { return false }
        if let file = items.first(where: { $0.id == id })?.backup {
            publication = Publication(board: board, change: board.changeCount, file: file)
        }
        notice = nil
        return true
    }
}

extension ShelfStore {
    private struct UpdateIndex: Codable {
        struct Published: Codable {
            let board: String
            let change: Int
            let file: ShelfItem.FileReference
        }
        let version: Int
        let session: ShelfStorage.Session
        let items: [ShelfItem]
        let publication: Published?

        func validate(in directory: URL, byteLimit: Int) throws {
            var remaining = byteLimit
            var folders = Set<URL>()
            func charge(_ file: ShelfItem.FileReference) throws {
                try ShelfStorage.validate(file, in: directory)
                guard folders.insert(file.url.deletingLastPathComponent()).inserted,
                      file.size >= 0, file.size <= remaining else { throw ShelfIssue.storage }
                remaining -= file.size
            }
            for item in items {
                guard item.isPinned || item.isRecent else { throw ShelfIssue.storage }
                switch item.content {
                case .file(let original):
                    // References can legitimately expire. Keep the old identity,
                    // never rebind to a replacement or treat it as owned storage.
                    guard original.url.isFileURL, original.url.baseURL == nil,
                          (original.url.host ?? "").isEmpty, original.url.path.hasPrefix("/"),
                          !original.url.path.hasPrefix("//"), !original.url.path.utf8.contains(0),
                          original.size >= 0 else { throw ShelfIssue.file }
                    if let backup = item.backup {
                        guard backup.size == original.size else { throw ShelfIssue.storage }
                        try charge(backup)
                    }
                case .text(let body), .image(let body, _):
                    guard item.backup == nil, body.digest.count == 32, body.size > 0,
                          body.url.lastPathComponent == "contents" else { throw ShelfIssue.storage }
                    if case .image(_, let type) = item.content,
                       !["public.png", "public.tiff", "public.jpeg"].contains(type) { throw ShelfIssue.imageData }
                    try charge(body.identity)
                }
            }
            if let file = publication?.file, !items.contains(where: { $0.backup == file }) {
                try charge(file)
            }
        }
    }

    /// Preparing an index never transfers ownership. Recheck before termination.
    func snapshotForUpdate() throws -> Data? {
        guard !updateBusy else { throw ShelfIssue.changed }
        retirePublication()
        guard !items.isEmpty || publication != nil else { return nil }
        let storage = try session()
        let published = publication.map {
            UpdateIndex.Published(board: $0.board.name.rawValue, change: $0.change, file: $0.file)
        }
        let index = UpdateIndex(version: 1, session: try storage.identify(), items: items, publication: published)
        try index.validate(in: storage.directory, byteLimit: byteLimit)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(index)
        guard data.count <= Self.indexLimit else { throw ShelfIssue.storage }
        try storage.prepareForUpdate(data)
        return data
    }

    private static let indexLimit = 2 * 1_024 * 1_024

    /// Only the final termination path may detach the old owner's cleanup.
    func relinquishForUpdate() {
        guard !items.isEmpty || publication != nil else { shutdown(); return }
        stopRecording()
        cancelPin()
        items = []
        publication = nil
        storage?.relinquish()
        storage = nil
    }

    func restoreAfterUpdate(_ data: Data) throws {
        guard storage == nil, items.isEmpty, publication == nil, !updateBusy,
              data.count <= Self.indexLimit, data.starts(with: "bplist00".utf8) else { throw ShelfIssue.storage }
        let index = try PropertyListDecoder().decode(UpdateIndex.self, from: data)
        guard index.version == 1, !index.items.isEmpty || index.publication != nil,
              index.items.count <= capacity, Set(index.items.map(\.id)).count == index.items.count
        else { throw ShelfIssue.storage }
        storage = try ShelfStorage(claiming: index.session, index: data) {
            try index.validate(in: $0, byteLimit: byteLimit)
        }
        publication = index.publication.map {
            Publication(board: NSPasteboard(name: .init($0.board)), change: $0.change, file: $0.file)
        }
        awaitingUpdateItems = false
        notice = nil
        items = index.items.map { entry in
            var item = entry
            item.store = self
            return item
        }
    }
}

// Decode only when an image preview is requested. Serializing the requests
// prevents a long list of large images from decoding in parallel.
private actor ShelfThumbnails {
    static let shared = ShelfThumbnails()

    func draw(_ payload: ShelfStorage.Payload) -> CGImage? {
        guard !Task.isCancelled, payload.identity.available,
              let source = CGImageSourceCreateWithURL(payload.url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = meta[kCGImagePropertyPixelWidth] as? Int, let height = meta[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 20_000_000 / height else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 160
        ] as CFDictionary)
    }
}

extension ShelfItem {
    func thumbnail() async -> CGImage? {
        guard case .image(let payload, _) = content else { return nil }
        return await ShelfThumbnails.shared.draw(payload)
    }
}
