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
