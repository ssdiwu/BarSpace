import Foundation
import Testing

@Suite("存放栏临时文件与取消", .serialized)
@MainActor struct ShelfStorageRegressionTests {
    @Test func cancelledCopyDiscardsItsFolderAndTheOriginalCanBeRetried() async throws {
        let storage = try ShelfStorage()
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bytes = Data(repeating: 0x53, count: 1_048_577)
        try bytes.write(to: source, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: source) }
        let reference = try #require(ShelfItem.FileReference(source))
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await storage.copy(reference, limit: bytes.count) { _ in }
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
        #expect(try FileManager.default.contentsOfDirectory(atPath: storage.directory.path).isEmpty)
        #expect(try Data(contentsOf: source) == bytes)
        let copy = try await storage.copy(reference, limit: bytes.count) { _ in }
        #expect(copy.url != reference.url && copy.available)
        #expect(try Data(contentsOf: copy.url) == bytes)
        storage.discard(copy.url.deletingLastPathComponent())
        #expect(!FileManager.default.fileExists(atPath: copy.url.path))
        #expect(try Data(contentsOf: source) == bytes)
    }

    @Test func replacementAndFailedInsertCannotEvictTheOnlyCopy() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        let original = root.appendingPathComponent("file")
        let moved = root.appendingPathComponent("moved")
        let bytes = Data("first".utf8)
        let other = Data("other".utf8)
        let store = ShelfStore(capacity: 1, byteLimit: bytes.count)
        defer { store.shutdown(); try? fm.removeItem(at: root) }
        try bytes.write(to: original)
        try #require(store.acceptFiles([original]))
        let id = try #require(store.items.first?.id)
        store.saveBackup(id)
        let deadline = ContinuousClock.now + .seconds(3)
        while store.pinningID != nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(store.items.first?.hasBackup == true)
        let backup = try #require(store.items.first?.fileURL)
        try fm.moveItem(at: original, to: moved)
        try other.write(to: original)
        try fm.removeItem(at: moved)
        store.togglePin(id)
        #expect(store.items.first?.isOrphan == true && store.message != nil)
        #expect(store.clearableIDs(historyOnly: true).isEmpty)
        #expect(!store.acceptFiles([original]))
        store.clearHistory()
        #expect(store.items.map(\.id) == [id] && store.usedBytes == bytes.count)
        #expect(try Data(contentsOf: backup) == bytes)
        store.togglePin(id)
        #expect(store.items.first?.isPinned == true && store.items.first?.fileURL == backup)
        store.shutdown()
        #expect(!fm.fileExists(atPath: backup.path))
        #expect(try Data(contentsOf: original) == other)
    }
}
