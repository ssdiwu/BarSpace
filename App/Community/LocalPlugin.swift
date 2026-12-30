import Foundation
import BarSpaceCore

enum LocalPluginError: LocalizedError {
    case files, manifest, unsupported, identity, capacity, disabled, storage, runner, timeout, script, render, output, memory
    var errorDescription: String? { L10n.text("Community.error.\(self)") }
}

struct LocalPlugin: Codable, Identifiable, Equatable, Sendable {
    private static let manifestByteLimit = 4096

    struct Manifest: Codable, Equatable, Sendable {
        let apiVersion: Int
        let id, name, author, version, entry: String
        let locations, permissions: [String]
        var keywords: [String: [String]]?

        func matches(_ key: String) -> Bool {
            if key.isEmpty { return true }
            let terms = keywords?[Self.language] ?? keywords?["en"] ?? []
            return [id, name, author].contains { $0.localizedStandardContains(key) }
                || terms.contains { $0.localizedStandardContains(key) }
        }

        private static let language = Bundle.preferredLocalizations(from: ["zh-Hans", "en"],
                                                                   forPreferences: Locale.preferredLanguages).first ?? "zh-Hans"
    }
    let manifest: Manifest
    let source: String
    var id: String { manifest.id }

    static func load(_ folder: URL) throws -> Self {
        guard folder.isFileURL else { throw LocalPluginError.files }
        let dir = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dir >= 0 else { throw LocalPluginError.files }
        defer { close(dir) }
        let data = try readFile("plugin.json", in: dir, limit: manifestByteLimit)
        // Foundation also detects UTF-16/32. Raw NULs are never valid in UTF-8 JSON.
        guard !data.contains(0), String(data: data, encoding: .utf8) != nil else { throw LocalPluginError.files }
        guard let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let info = try? JSONDecoder().decode(Manifest.self, from: data) else { throw LocalPluginError.manifest }
        guard fields.count == (info.keywords == nil ? 8 : 9) else { throw LocalPluginError.unsupported }
        let bytes = try readFile("index.js", in: dir, limit: 8192)
        guard let script = String(data: bytes, encoding: .utf8) else { throw LocalPluginError.files }
        let plugin = Self(manifest: info, source: script)
        try plugin.validate()
        return plugin
    }

    // Open fixed filenames relative to the same directory descriptor, even if it moves.
    static func readFile(_ name: String, in dir: Int32, limit: Int) throws -> Data {
        let fd = openat(dir, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw LocalPluginError.files }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_nlink == 1,
              info.st_size > 0, info.st_size <= limit,
              let data = try file.read(upToCount: limit + 1), data.count == info.st_size
        else { throw LocalPluginError.files }
        return data
    }

    func validate() throws {
        let m = manifest
        guard m.apiVersion == 1, m.locations == ["menu"], m.entry == "index.js",
              m.permissions.isEmpty else { throw LocalPluginError.unsupported }
        if let keywords = m.keywords {
            guard !keywords.isEmpty, keywords.allSatisfy({ language, terms in
                ["zh-Hans", "en"].contains(language) && (1...16).contains(terms.count)
                    && terms.allSatisfy { Self.validLine($0, limit: 40) }
            }) else { throw LocalPluginError.manifest }
        }
        guard id.utf8.count <= 80, id.wholeMatch(of: /[a-z][a-z0-9-]*(\.[a-z][a-z0-9-]*)+/) != nil,
              !id.hasPrefix("app.barspace."), m.version.wholeMatch(of: /[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}/) != nil,
              Self.validLine(m.name, limit: 40), Self.validLine(m.author, limit: 40),
              !source.isEmpty, source.utf8.count <= 8192, !source.utf8.contains(0)
        else { throw LocalPluginError.manifest }
    }

    static func validLine(_ text: String, limit: Int) -> Bool {
        // A character can span several Unicode scalars. Bound saved fields by the
        // manifest size. The renderer checks its own 96-byte limit before decoding.
        !text.isEmpty && text.utf8.count <= manifestByteLimit && text.count <= limit &&
        text == text.trimmingCharacters(in: .whitespacesAndNewlines) &&
        text.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.union(.newlines).contains($0) }
    }
}

struct InstalledPlugin: Codable, Identifiable, Equatable, Sendable {
    let plugin: LocalPlugin
    var enabled = true
    var shown = true
    var id: String { plugin.id }
}

struct PluginLibrary {
    let directory: URL?
    private static let filename = "LocalPlugins-v1.json"
    private static let maxBytes = 262144

    func load() throws -> [InstalledPlugin] {
        guard let directory else { return [] }
        let dir = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if dir < 0 && errno == ENOENT { return [] }
        guard dir >= 0 else { throw LocalPluginError.storage }
        defer { close(dir) }
        var info = stat()
        if fstatat(dir, Self.filename, &info, AT_SYMLINK_NOFOLLOW) != 0 && errno == ENOENT { return [] }
        let data = try LocalPlugin.readFile(Self.filename, in: dir, limit: Self.maxBytes)
        let items = try JSONDecoder().decode([InstalledPlugin].self, from: data)
        guard items.count <= 4 else { throw LocalPluginError.storage }
        try validateContents(items)
        return items
    }

    // A replacement must pass the same identity and plugin checks as a fresh load.
    private func validateContents(_ items: [InstalledPlugin]) throws {
        guard Set(items.map(\.id)).count == items.count else { throw LocalPluginError.storage }
        for item in items { try item.plugin.validate() }
    }

    func save(_ items: [InstalledPlugin]) throws {
        guard items.count <= 4 else { throw LocalPluginError.capacity }
        guard let directory else { return }
        try validateContents(items)
        do {
            let data = try JSONEncoder().encode(items)
            guard data.count <= Self.maxBytes else { throw LocalPluginError.storage }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try data.write(to: directory.appendingPathComponent(Self.filename), options: .atomic)
        } catch { throw LocalPluginError.storage }
    }
}

final class PluginExample {
    static func export(to directory: URL) throws -> URL {
        guard let original = Bundle(for: PluginExample.self).url(forResource: "WorldClock", withExtension: nil)
        else { throw LocalPluginError.files }
        let folder = directory.appendingPathComponent("WorldClock", isDirectory: true)
        try FileManager.default.copyItem(at: original, to: folder)
        return folder
    }
}
