import Foundation
import Testing

struct LocalPluginManifestTests {
    private let json = """
    {"apiVersion":1,"id":"dev.example.utc","name":"UTC","author":"Test","version":"1.0.0",
     "entry":"index.js","locations":["menu"],"permissions":[]}
    """

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("function render() { return 'UTC' }".utf8).write(to: folder.appendingPathComponent("index.js"))
        return folder
    }

    @Test func requiresUTF8Manifest() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("plugin.json")
        let accented = json.replacingOccurrences(of: "Test", with: "René")
        try Data(accented.utf8).write(to: file)
        #expect(try LocalPlugin.load(folder).manifest.author == "René")
        try #require(accented.data(using: .isoLatin1)).write(to: file)
        #expect(throws: LocalPluginError.files) { try LocalPlugin.load(folder) }

        // ASCII-only UTF-16/32 without a BOM can also pass a plain UTF-8 decoding check.
        for encoding: String.Encoding in [.utf16, .utf16LittleEndian, .utf16BigEndian,
                                          .utf32, .utf32LittleEndian, .utf32BigEndian] {
            try #require(json.data(using: encoding)).write(to: file)
            #expect(throws: LocalPluginError.files, "plugin.json in \(encoding)") { try LocalPlugin.load(folder) }
        }
    }

    @Test(arguments: ["name", "author", "keywords"])
    func manifestLimitsCountCharactersAcrossUnicodeForms(_ field: String) throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var fields = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        func write(_ text: String) throws {
            if field == "keywords" { fields[field] = ["en": [text]] }
            else { fields[field] = text }
            let data = try JSONSerialization.data(withJSONObject: fields)
            try #require(data.count <= 4096)
            try data.write(to: folder.appendingPathComponent("plugin.json"))
        }

        let composed = String(repeating: "ệ", count: 40)
        let decomposed = composed.decomposedStringWithCanonicalMapping
        try #require(decomposed.count == 40 && decomposed.utf8.count > 160)
        for text in [composed, decomposed] {
            try write(text)
            let plugin = try LocalPlugin.load(folder)
            #expect(plugin.manifest.matches(composed))
            let library = PluginLibrary(directory: folder)
            try library.save([InstalledPlugin(plugin: plugin, shown: false)])
            #expect(try library.load() == [InstalledPlugin(plugin: plugin, shown: false)])
            try write(text + "x")
            #expect(throws: LocalPluginError.manifest) { try LocalPlugin.load(folder) }
        }
    }

    @Test func mixedLibraryPreservesOrderSettingsAndUnicodeAcrossSaves() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("plugin.json")
        try Data(json.utf8).write(to: file)
        let plain = InstalledPlugin(plugin: try LocalPlugin.load(folder), enabled: false, shown: true)
        let library = PluginLibrary(directory: folder)
        try library.save([plain])

        let text = String(repeating: "ệ", count: 40).decomposedStringWithCanonicalMapping
        try #require(text.count == 40 && text.utf8.count > 160)
        var fields = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        fields["id"] = "dev.example.accent"
        fields["name"] = text
        fields["author"] = text
        fields["keywords"] = ["en": [text]]
        var data = try JSONSerialization.data(withJSONObject: fields)
        try #require(data.count <= 4096)
        data.append(Data(repeating: 0x20, count: 4096 - data.count))
        try data.write(to: file)
        let hidden = InstalledPlugin(plugin: try LocalPlugin.load(folder), shown: false)
        try library.save(library.load() + [hidden])

        let reopened = PluginLibrary(directory: folder)
        let items = try reopened.load()
        try #require(items == [plain, hidden])
        try reopened.save(items)
        let restored = try PluginLibrary(directory: folder).load()
        try #require(restored == [plain, hidden])
        // Swift String equality alone would also accept a composed replacement.
        let manifest = restored[1].plugin.manifest
        let keyword = try #require(manifest.keywords?["en"]?.first)
        for value in [manifest.name, manifest.author, keyword] {
            #expect(value.utf8.elementsEqual(text.utf8))
        }
    }

    @Test func rejectedLibraryWritePreservesTheLastReadableFile() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(json.utf8).write(to: folder.appendingPathComponent("plugin.json"))
        let item = InstalledPlugin(plugin: try LocalPlugin.load(folder), shown: false)
        let library = PluginLibrary(directory: folder)
        try library.save([item])
        let file = folder.appendingPathComponent("LocalPlugins-v1.json")
        let original = try Data(contentsOf: file)

        var manifest = item.plugin.manifest
        manifest.keywords = ["en": [String(repeating: "x", count: 41)]]
        let invalid = InstalledPlugin(plugin: LocalPlugin(manifest: manifest, source: item.plugin.source))
        #expect(throws: LocalPluginError.manifest) { try library.save([invalid]) }
        #expect(try Data(contentsOf: file) == original)
        #expect(throws: LocalPluginError.storage) { try library.save([item, item]) }
        #expect(try Data(contentsOf: file) == original)
        #expect(try PluginLibrary(directory: folder).load() == [item])
    }

    @Test func bilingualManifestLimitsAndUnknownFields() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("plugin.json")
        let bilingual = json.dropLast() + #","keywords":{"zh-Hans":["世界时钟"],"en":["world clock"]}}"#
        var bytes = Data(bilingual.utf8)
        bytes.append(Data(repeating: 0x20, count: 4096 - bytes.count))
        try bytes.write(to: file)
        let loaded = try LocalPlugin.load(folder)
        #expect(loaded.manifest.keywords == ["zh-Hans": ["世界时钟"], "en": ["world clock"]])
        bytes.append(0x20)
        try bytes.write(to: file)
        #expect(throws: LocalPluginError.files) { try LocalPlugin.load(folder) }

        for manifest in [json, String(bilingual)] {
            try Data((manifest.dropLast() + #","unknown":true}"#).utf8).write(to: file)
            #expect(throws: LocalPluginError.unsupported) { try LocalPlugin.load(folder) }
        }
    }
}
