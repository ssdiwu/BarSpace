import Foundation
import BarSpaceCore
import Testing

@Suite("存放栏分组与文件引用", .serialized)
@MainActor struct ShelfGroupRegressionTests {
    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    @Test func middleFolderCanBePinnedAgainWithoutCopyingOrReordering() async throws {
        let root = try directory()
        let store = ShelfStore()
        defer { store.shutdown(); try? FileManager.default.removeItem(at: root) }
        let folders = (0..<9).map { root.appendingPathComponent("group-\($0)", isDirectory: true) }
        for folder in folders {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        }
        let marker = folders[4].appendingPathComponent("source")
        let bytes = Data("fixture".utf8)
        try bytes.write(to: marker)
        try #require(store.acceptFiles(folders))
        let ids = store.items.map(\.id)
        try #require(ids.count == folders.count)
        for id in ids { store.togglePin(id) }
        try #require(store.items.allSatisfy { $0.isRecent && !$0.isPinned })
        let target = ids[4]
        store.togglePin(target)
        #expect(store.pinningID == nil)
        let deadline = ContinuousClock.now + .seconds(2)
        while store.pinningID != nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.message == nil)
        #expect(store.items.filter { $0.belongs(to: .history) }.map(\.id) == ids)
        #expect(store.items.filter { $0.belongs(to: .saved) }.map(\.id) == [target])
        #expect(store.items.count == 9 && store.usedBytes == 0)
        let item = try #require(store.items.first { $0.id == target })
        #expect(item.fileURL == folders[4].standardizedFileURL && !item.hasBackup)
        try #require(item.isPinned)
        store.remove(target, from: .saved)
        #expect(store.items.map(\.id) == ids && store.items.allSatisfy { !$0.isPinned })
        store.togglePin(target)
        let stale = store.clearableIDs(historyOnly: true)
        try #require(store.acceptFiles([folders[4], folders[4]]))
        #expect(store.items.map(\.id) == [target] + ids.filter { $0 != target })
        #expect(!store.confirmClear(historyOnly: true, ids: stale))
        store.remove(target, from: .history)
        #expect(store.items.first?.isRecent == false && store.items.first?.isPinned == true)
        let remaining = store.clearableIDs(historyOnly: true)
        #expect(remaining == ids.filter { $0 != target })
        #expect(store.confirmClear(historyOnly: true, ids: remaining))
        #expect(store.items.map(\.id) == [target] && store.usedBytes == 0)
        #expect(store.confirmClear(historyOnly: false, ids: [target]))
        #expect(store.items.isEmpty && store.usedBytes == 0)
        #expect(try Data(contentsOf: marker) == bytes)
    }

    @Test func repinningCannotAdoptAReplacementDirectory() throws {
        let root = try directory()
        let store = ShelfStore()
        defer { store.shutdown(); try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("original", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try #require(store.acceptFiles([folder]))
        let id = try #require(store.items.first?.id)
        store.togglePin(id)
        try FileManager.default.moveItem(at: folder, to: root.appendingPathComponent("moved"))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        store.togglePin(id)
        #expect(store.pinningID == nil && store.message == L10n.text("Shelf.store.file"))
        #expect(store.items.map(\.id) == [id] && store.usedBytes == 0)
        #expect(store.items.first?.isRecent == true && store.items.first?.isPinned == false)
        try #require(store.acceptFiles([folder]))
        #expect(store.items.count == 2 && store.items.first?.id != id)
        #expect(store.items.last?.id == id && store.items.last?.isPinned == false)
    }

    @Test func filePinFollowsItsIDWhenOtherRowsMoveDuringTheCopy() async throws {
        let root = try directory()
        let data = Data("file contents".utf8)
        let store = ShelfStore(byteLimit: data.count)
        defer { store.shutdown(); try? FileManager.default.removeItem(at: root) }
        let files = (0..<7).map { root.appendingPathComponent("file-\($0)") }
        for file in files { try data.write(to: file) }
        try #require(store.acceptFiles(files))
        let ids = store.items.map(\.id)
        try #require(ids.count == files.count)
        for id in ids { store.togglePin(id) }
        let target = ids[3]
        store.togglePin(target)
        try #require(store.pinningID == target)
        // Stay on the main actor until the pending row has moved.
        #expect(!store.confirmClear(historyOnly: true, ids: ids))
        store.remove(ids[5], from: .history)
        try #require(store.acceptFiles([files[6], files[6]]))
        let expected = [ids[6], ids[0], ids[1], ids[2], target, ids[4]]
        let deadline = ContinuousClock.now + .seconds(3)
        while store.pinningID != nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(store.pinningID == nil && store.message == nil)
        #expect(store.items.filter(\.isRecent).map(\.id) == expected)
        #expect(store.items.filter(\.isPinned).map(\.id) == [ids[6], target])
        #expect(store.items.filter(\.hasBackup).map(\.id) == [target])
        #expect(store.usedBytes == data.count && store.items.count == expected.count)
        let backup = try #require(store.items.first { $0.id == target }?.fileURL)
        #expect(backup != files[3])
        #expect(try Data(contentsOf: backup) == data)
        store.clearHistory()
        #expect(store.items.map(\.id) == [ids[6], target] && store.usedBytes == data.count)
        store.remove(target, from: .saved)
        #expect(!FileManager.default.fileExists(atPath: backup.path))
        #expect(store.items.map(\.id) == [ids[6]] && store.usedBytes == 0)
        #expect(try Data(contentsOf: files[3]) == data)
    }
}
