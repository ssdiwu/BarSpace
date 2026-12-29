import AppKit
import Testing

@Suite("临时载荷恢复", .serialized)
@MainActor struct ShelfPayloadRecoveryTests {
    // Inspect only the item created on this test's private pasteboard.
    private struct Record: Decodable {
        enum Content: Decodable { case text(ShelfStorage.Payload) }
        let content: Content
    }

    private func payload(of item: ShelfItem) throws -> ShelfStorage.Payload {
        let data = try PropertyListEncoder().encode(item)
        let record = try PropertyListDecoder().decode(Record.self, from: data)
        let body: ShelfStorage.Payload
        switch record.content { case .text(let value): body = value }
        try #require(ShelfStorage.owns(body.url) && body.url.lastPathComponent == "contents")
        return body
    }

    @Test func recapturingPurgedTextRepairsBothGroupsAndPreservesIdentity() async throws {
        let board = NSPasteboard.withUniqueName()
        let text = "temporary shelf fixture"
        let bytes = Data(text.utf8)
        let store = ShelfStore(capacity: 1, byteLimit: bytes.count)
        defer { store.shutdown(); board.releaseGlobally() }
        try #require(board.setString(text, forType: .string))
        let recorded = await store.record(from: board)
        try #require(recorded)
        let item = try #require(store.items.first)
        store.togglePin(item.id)
        let old = try payload(of: item)
        try #require(try old.read() == bytes)
        try FileManager.default.removeItem(at: old.url)
        let generation = board.changeCount
        #expect(!store.copy(item.id, to: board))
        #expect(board.changeCount == generation && board.string(forType: .string) == text)
        try #require(store.capture(from: board))
        #expect(store.message == nil && store.usedBytes == bytes.count)
        #expect(store.items.map(\.id) == [item.id])
        let repaired = try #require(store.items.first)
        #expect(repaired.isRecent && repaired.isPinned)
        let fresh = try payload(of: repaired)
        #expect(fresh.url != old.url)
        #expect(!FileManager.default.fileExists(atPath: old.url.deletingLastPathComponent().path))
        #expect(try fresh.read() == bytes)
        // A healthy duplicate should keep its current backing file.
        try #require(store.capture(from: board))
        let current = try #require(store.items.first)
        #expect(try payload(of: current).url == fresh.url)
        store.clearHistory()
        board.clearContents()
        #expect(store.copy(item.id, to: board))
        #expect(board.string(forType: .string) == text)
        store.clear()
        #expect(!FileManager.default.fileExists(atPath: fresh.url.path))
    }
}
