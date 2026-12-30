import AppKit
import Testing

@Suite("存放栏读取取消与更新接续", .serialized)
@MainActor struct ShelfReadHandoffTests {
    @Test(arguments: [false, true], [false, true])
    func cancelledBatchDrainsBeforeHandoff(image: Bool, clearHistory: Bool) async throws {
        let png = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="))
        let bytes = image ? png : Data("cancel this batch".utf8)
        for manual in [false, true] {
            let board = NSPasteboard.withUniqueName()
            let source = ShelfStore(), target = ShelfStore()
            defer { source.onReadStaged = nil; source.shutdown(); target.shutdown(); board.releaseGlobally() }
            try #require(board.setString("keep", forType: .string))
            let recorded = await source.record(from: board)
            try #require(recorded)
            let id = try #require(source.items.first?.id)
            source.togglePin(id)
            board.clearContents()
            try #require(board.setData(bytes, forType: image ? .png : .string))
            var staged: URL?
            source.onReadStaged = { url in
                staged = url
                #expect(url.flatMap { try? Data(contentsOf: $0) } == bytes)
                if clearHistory { source.clearHistory() } else { source.stopRecording() }
                #expect(source.updateBusy)
                #expect(throws: ShelfIssue.changed) { try source.snapshotForUpdate() }
            }
            let accepted = manual ? await source.captureCurrent(from: board) : await source.record(from: board)
            source.onReadStaged = nil
            let folder = try #require(staged).deletingLastPathComponent()
            #expect(!accepted && !source.updateBusy)
            #expect(!FileManager.default.fileExists(atPath: folder.path))
            let snapshot = try #require(try source.snapshotForUpdate())
            source.relinquishForUpdate()
            try target.restoreAfterUpdate(snapshot)
            #expect(target.items.map(\.id) == [id] && target.usedBytes == 4)
            let item = try #require(target.items.first)
            #expect(item.isPinned && item.isRecent == !clearHistory)
            board.clearContents()
            #expect(target.copy(id, to: board) && board.string(forType: .string) == "keep")
        }
    }
}
