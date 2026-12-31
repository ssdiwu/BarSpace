import Foundation
import Testing
@testable import BarSpaceCore

@Suite("偏好、显示器和时间序列")
struct ConfigurationTests {
    @Test func preferencesRestorePartialVersion() throws {
        let partial = Data(#"{"version":1,"preferences":{"dock":true,"gap":6,"pairs":[]}}"#.utf8)
        let restored = try PreferencesFile.decode(partial)
        #expect(restored.dock)
        #expect(restored.panelOpacity == 100)
        #expect(restored.islandFadeDepth == 3)
        #expect(restored.gap == 6)
        #expect(restored.networkWidth == .reserved && restored.markGap == 2)
        #expect(restored.pairs.isEmpty)
        #expect(restored.singles.count == 5)
        #expect(Set(restored.plugins.keys) == Set(PluginID.allCases))
        #expect(restored.plugins[.awake]?.enabled == false)
        #expect(restored.island.enabled)
        for broken in [
            #"{"version":2,"preferences":{}}"#,
            #"{"version":1,"preferences":{"gap":"x"}}"#,
            #"{"version":1,"preferences":{"retention":0}}"#,
            #"{"version":1,"preferences":{"plugins":null}}"#,
            #"{"version":1}"#
        ] {
            #expect(throws: (any Error).self) { try PreferencesFile.decode(Data(broken.utf8)) }
        }
    }

    @Test func nativePanelOpacityRoundTripsAndClampsOnRead() throws {
        #expect(Preferences.panelOpacityRange == 0...100)
        #expect(Preferences().panelOpacity == 100)
        for (raw, expected) in [(-1, 0), (0, 0), (1, 1), (29, 29), (30, 30), (31, 31), (69, 69),
                                (70, 70), (78, 78), (80, 80), (100, 100), (101, 100)] {
            let data = Data(#"{"version":1,"preferences":{"panelOpacity":\#(raw)}}"#.utf8)
            let decoded = try PreferencesFile.decode(data)
            #expect(decoded.panelOpacity == expected && decoded.islandOpacity == expected)
            #expect(decoded.panelFrost == decoded.islandFrost)
            #expect(Preferences.panelOpacityRange.contains(decoded.panelFrost))
            #expect(try PreferencesFile.decode(PreferencesFile(decoded).data()) == decoded)
            var edited = Preferences()
            edited.panelOpacity = raw
            edited.islandOpacity = raw
            edited.panelFrost = decoded.panelFrost
            edited.islandFrost = decoded.islandFrost
            edited.normalize()
            #expect(edited == decoded)
        }
        for bad in [#""80""#, "null", "true", "30.5", "[]", "{}"] {
            let malformed = Data(#"{"version":1,"preferences":{"panelOpacity":\#(bad)}}"#.utf8)
            #expect(throws: (any Error).self) { try PreferencesFile.decode(malformed) }
        }
    }

    @Test func independentBackgroundControlsSurviveEditingAndRelaunch() throws {
        let legacy = Data(#"{"version":1,"preferences":{"panelOpacity":30}}"#.utf8)
        var p = try PreferencesFile.decode(legacy)
        #expect(p.panelOpacity == 30 && p.islandOpacity == 30)
        #expect(p.panelFrost == 100 && p.islandFrost == 100)
        for (old, initial) in [(30, 100), (65, 50), (70, 42), (100, 0)] {
            let data = Data(#"{"version":1,"preferences":{"panelOpacity":\#(old)}}"#.utf8)
            let imported = try PreferencesFile.decode(data)
            #expect(imported.panelFrost == initial && imported.islandFrost == initial)
            #expect(imported.panelOpacity == old && imported.islandOpacity == old)
        }
        p.panelFrost = 0
        p.islandFrost = 0
        #expect(try PreferencesFile.decode(PreferencesFile(p).data()) == p)
        p.panelOpacity = 0
        p.panelFrost = 100
        p.islandFrost = 65
        let restored = try PreferencesFile.decode(PreferencesFile(p).data())
        #expect(restored == p && restored.islandOpacity == 30)
        p.islandOpacity = 0
        p.panelOpacity = 91
        p.islandFrost = -1
        p.panelFrost = 123
        p.normalize()
        #expect(p.panelOpacity == 91 && p.islandOpacity == 0 && p.panelFrost == 100 && p.islandFrost == 0)
        #expect(try PreferencesFile.decode(PreferencesFile(p).data()) == p)
        for key in ["islandOpacity", "panelFrost", "islandFrost"] {
            for bad in ["null", "0.5", #""60""#, "true", "[]", "{}"] {
                let raw = Data(#"{"version":1,"preferences":{"\#(key)":\#(bad)}}"#.utf8)
                #expect(throws: (any Error).self) { try PreferencesFile.decode(raw) }
            }
        }
    }

    @Test func notchFadeDepthDefaultsAndRoundTripsAtTopLevel() throws {
        #expect(Preferences().islandFadeDepth == 3)
        #expect(Preferences.islandFadeDepthRange == 3...6)
        for (input, expected) in [(-1, 3), (3, 3), (4, 4), (5, 5), (6, 6), (99, 6)] {
            let data = Data(#"{"version":1,"preferences":{"islandFadeDepth":\#(input),"panelOpacity":78}}"#.utf8)
            let value = try PreferencesFile.decode(data)
            #expect(value.islandFadeDepth == expected)
            #expect(value.panelOpacity == 78)
            let encoded = try PreferencesFile(value).data()
            #expect(try PreferencesFile.decode(encoded) == value)
            let json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            let prefs = try #require(json["preferences"] as? [String: Any])
            #expect(prefs["islandFadeDepth"] as? Int == expected)
        }
        for bad in ["null", "3.5", #""5""#, "true"] {
            let data = Data(#"{"version":1,"preferences":{"islandFadeDepth":\#(bad)}}"#.utf8)
            #expect(throws: (any Error).self) { try PreferencesFile.decode(data) }
        }
    }

    @Test func repositoryRecoveryIsExplicit() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: directory) }
        let repository = PreferencesRepository(directory: directory)
        #expect(try repository.load() == Preferences())
        #expect(!fm.fileExists(atPath: repository.url.path))
        var profile = Preferences()
        profile.island.left = .init(.network, field: .download)
        profile.singles[.battery]?.dial.center = .field(.health)
        profile.gap = 8
        profile.markGap = 5
        profile.networkWidth = .fitted
        profile.setEnabled(.network, false)
        try repository.save(profile)
        #expect(try repository.load() == profile)
        let corrupt = Data([0xff, 0xc0, 11, 42])
        try corrupt.write(to: repository.url, options: .atomic)
        #expect(throws: (any Error).self) { try repository.load() }
        #expect(try Data(contentsOf: repository.url) == corrupt)
        try repository.recover(profile)
        #expect(try repository.load() == profile)
        let items = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let backup = try #require(items.first { $0.pathExtension == "backup" })
        #expect(try Data(contentsOf: backup) == corrupt)
        #expect(items.count == 2)
    }

    @Test func resetMenuOnly() {
        var p = Preferences()
        p.gap = 7
        p.networkWidth = .fitted
        p.markGap = 5
        p.retention = .week
        p.wipeDuration = .twoMinutes
        p.island.onPowerChange = false
        p.show(.battery, at: .island, false)
        p.show(.disk, at: .overview, false)
        p.setEnabled(.cpu, false)
        p.setEnabled(.wechat, false)
        p.setEnabled(.wipe, false)
        p.show(.disk, at: .menu, true)
        p.resetMenu()
        #expect(!p.isEnabled(.cpu) && !p.isEnabled(.wechat) && !p.isEnabled(.wipe))
        #expect(!p.isShown(.battery, at: .island))
        #expect(!p.isShown(.disk, at: .overview))
        #expect(!p.isShown(.disk, at: .menu))
        #expect(p.retention == .week && p.wipeDuration == .twoMinutes)
        #expect(!p.island.onPowerChange)
        #expect(p.gap == 3)
        #expect(p.markGap == 2 && p.networkWidth == .reserved)
        #expect(p.menuColumns.first == .single(.memory))
    }

    @Test func spacingLimitsAndThreeDigitRatePromotion() {
        var p = Preferences()
        p.markGap = -1
        p.normalize()
        #expect(p.markGap == 0)
        for n in 0...8 {
            p.markGap = n
            p.normalize()
            #expect(p.markGap == n)
        }
        p.markGap = 75
        p.normalize()
        #expect(p.markGap == 8)
        for (bytes, result) in [(0.0,"0B"),(999,"999B"),(1000,"1K"),(999_000,"999K"),
                                (999_999,"1M"),(1_000_000,"1M"),(1_300_000,"1.3M"),(1_000_000_000,"1G")] {
            #expect(Format.bytes(bytes, compact: true, rate: true) == result)
        }
    }

    @Test func islandWingPreferences() throws {
        let up = IslandContent(.network, field: .upload)
        let down = IslandContent(.network, field: .download)
        let cpu = IslandContent(.cpu)
        let battery = IslandContent(.battery)
        var prefs = Preferences()
        #expect(prefs.leftReadings.isEmpty && prefs.rightReadings.isEmpty)
        prefs.island.left = up
        let legacy = try PreferencesFile(prefs).data()
        #expect(!String(decoding: legacy, as: UTF8.self).contains("Extra"))
        prefs = try PreferencesFile.decode(legacy)
        #expect(prefs.leftReadings == [up])
        prefs.leftReadings = [up, down, cpu, battery]
        prefs.rightReadings = [battery, cpu]
        #expect(prefs.leftReadings == [up, down])
        #expect(IslandPreferences.wingLimit == 2)
        prefs.show(.network, at: .island, false)
        prefs.setEnabled(.battery, false)
        prefs = try PreferencesFile.decode(PreferencesFile(prefs).data())
        #expect(prefs.islandReadings(\.leftReadings).isEmpty)
        #expect(prefs.islandReadings(\.rightReadings) == [cpu])
        prefs.island.enabled = false
        #expect(prefs.islandReadings(\.leftReadings).isEmpty)
        prefs.island.enabled = true
        prefs.show(.network, at: .island, true)
        prefs.setEnabled(.battery, true)
        #expect(prefs.islandReadings(\.leftReadings) == [up, down])
        #expect(prefs.islandReadings(\.rightReadings) == [battery, cpu])
        let stored = try PreferencesFile(prefs).data()
        #expect(try PreferencesFile.decode(PreferencesFile(prefs).data(preserving: stored)) == prefs)
        // v1 readers preserve top-level additions but reject unknown nested keys.
        let root = try #require(JSONSerialization.jsonObject(with: stored) as? [String: Any])
        let fields = try #require(root["preferences"] as? [String: Any])
        let nested = try #require(fields["island"] as? [String: Any])
        #expect(nested["leftExtra"] == nil && nested["rightExtra"] == nil)
        #expect((fields["leftExtra"] as? [Any])?.count == 1)
        #expect((fields["rightExtra"] as? [Any])?.count == 1)
        let corrupt = String(decoding: stored, as: UTF8.self)
            .replacingOccurrences(of: #""leftExtra":[{"#, with: #""leftExtra":[{"future":1,"#)
        #expect(throws: (any Error).self) { try PreferencesFile.decode(Data(corrupt.utf8)) }
        prefs.leftReadings.removeFirst()
        #expect(prefs.island.left == down)
        prefs.rightReadings = [battery, .init(.cpu, field: .level)]
        prefs.normalize()
        #expect(prefs.rightReadings == [battery, cpu])
        prefs.rightReadings = [battery, .init(.wechat)]
        prefs.normalize()
        #expect(prefs.rightReadings == [battery])
        prefs.leftReadings = []
        #expect(prefs.island.left == nil && prefs.leftReadings.isEmpty)
        let emptied = try PreferencesFile(prefs).data(preserving: stored)
        #expect(try PreferencesFile.decode(emptied).leftReadings.isEmpty)
    }

    @Test func islandMarksFollowTheVisibleMenuStyleUnlessOverridden() throws {
        for id in PluginID.metrics {
            let marks = IslandContent.marks(id)
            #expect(Set(marks) == Set(LineStyle.marks(id) + SingleStyle.marks(id)))
            #expect(Set(marks).count == marks.count)
        }
        var p = Preferences()
        p.lines[.cpu]?.mark = .label
        p.singles[.cpu]?.mark = .rings
        let following = IslandContent(.cpu)
        #expect(following.mark == nil && !following.iconOnly && following.unit == .compact)
        #expect(following.resolvedMark(in: p) == .label)
        p.show(.memory, at: .menu, false)
        #expect(following.resolvedMark(in: p) == .rings)
        p.show(.memory, at: .menu, true)
        p.lines[.cpu]?.mark = .hidden
        #expect(following.resolvedMark(in: p) == .hidden)
        var symbol = IslandContent(.cpu, iconOnly: true)
        #expect(symbol.resolvedMark(in: p) == .icon && symbol.mark == nil)
        symbol.mark = .hidden
        #expect(!symbol.iconOnly && symbol.resolvedMark(in: p) == .hidden)
        symbol.iconOnly = true
        #expect(!symbol.iconOnly)
        #expect(!IslandContent(.cpu, mark: .hidden, iconOnly: true).iconOnly)

        let power = IslandContent(.battery, mark: .power, iconOnly: true)
        let rings = IslandContent(.battery, mark: .rings, iconOnly: true)
        p.singles[.battery]?.dial = .init(outer: .field(.health), inner: .field(.level), center: .icon)
        let menu = p
        p.leftReadings = [power, rings]
        p.rightReadings = [.init(.battery, mark: .battery), .init(.network, mark: .words, unit: .full)]
        p = try PreferencesFile.decode(PreferencesFile(p).data())
        #expect(p.leftReadings == [power, rings])
        #expect(p.leftReadings.map { $0.resolvedMark(in: p) } == [.power, .rings])
        #expect(p.rightReadings.map { $0.resolvedMark(in: p) } == [.battery, .words])
        #expect(p.singles == menu.singles && p.lines == menu.lines && p.pairs == menu.pairs)
        p.singles[.battery]?.dial = .init(outer: .hidden, inner: .hidden, center: .hidden, top: .field(.level))
        #expect(rings.resolvedMark(in: p) == .power)
        #expect(IslandContent(.battery).resolvedMark(in: p) == .rings)
    }

    @Test func islandStylesAreSparseAndBoundToTheOriginalReading() throws {
        let up = IslandContent(.network, field: .upload, mark: .words)
        let down = IslandContent(.network, field: .download, unit: .full)
        var p = Preferences()
        p.leftReadings = [up, down]
        p.rightReadings = [.init(.cpu), .init(.battery, iconOnly: true)]
        let data = try PreferencesFile(p).data()
        #expect(try PreferencesFile.decode(data) == p)
        var root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var fields = try #require(root["preferences"] as? [String: Any])
        var island = try #require(fields["island"] as? [String: Any])
        let styles = try #require(fields["islandStyles"] as? [String: [String: Any]])
        #expect(Set(styles.keys) == ["left", "leftExtra", "rightExtra"])
        for (slot, key) in [("left", "mark"), ("leftExtra", "unit"), ("rightExtra", "iconOnly")] {
            let style = try #require(styles[slot])
            #expect(Set(style.keys) == ["plugin", "field", key])
        }
        for side in ["left", "right"] {
            let first = try #require(island[side] as? [String: Any])
            let extra = try #require(fields[side + "Extra"] as? [[String: Any]])
            #expect(Set(first.keys) == ["plugin", "field"])
            #expect(extra.count == 1 && Set(extra[0].keys) == ["plugin", "field"])
        }

        // Daily 26 can remove the first of two network readings and replace a plugin.
        island["left"] = ["plugin": "network", "field": "download"]
        fields["island"] = island
        fields.removeValue(forKey: "leftExtra")
        fields["rightExtra"] = [["plugin": "memory", "field": "memoryUsed"]]
        root["preferences"] = fields
        let edited = try JSONSerialization.data(withJSONObject: root)
        let loaded = try PreferencesFile.decode(edited)
        #expect(loaded.leftReadings == [.init(.network, field: .download)])
        #expect(loaded.rightReadings == [.init(.cpu), .init(.memory, field: .memoryUsed)])
        let saved = try PreferencesFile(loaded).data(preserving: edited)
        #expect(!String(decoding: saved, as: UTF8.self).contains("islandStyles"))
        #expect(try PreferencesFile.decode(saved) == loaded)
    }

    @Test func legacyThirdReadingIsPreservedButNeverDisplayed() throws {
        let up = IslandContent(.network, field: .upload)
        let down = IslandContent(.network, field: .download)
        let cpu = IslandContent(.cpu)
        var base = Preferences()
        base.leftReadings = [up, down]
        base.rightReadings = [cpu, up]
        let data = try PreferencesFile(base).data()
        var root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var fields = try #require(root["preferences"] as? [String: Any])
        let extra = try JSONSerialization.jsonObject(with: JSONEncoder().encode(cpu))
        for key in ["leftExtra", "rightExtra"] {
            var values = try #require(fields[key] as? [Any])
            values.append(extra)
            fields[key] = values
        }
        root["preferences"] = fields
        var loaded = try PreferencesFile.decode(JSONSerialization.data(withJSONObject: root))
        #expect(loaded.leftReadings == [up, down])
        #expect(loaded.rightReadings == [cpu, up])
        loaded.show(.network, at: .island, false)
        #expect(loaded.islandReadings(\.leftReadings).isEmpty)
        #expect(loaded.islandReadings(\.rightReadings) == [cpu])
        loaded.leftReadings[1] = .init(.memory)
        let saved = try PreferencesFile(loaded).data()
        let copy = try #require(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        let prefs = try #require(copy["preferences"] as? [String: Any])
        for key in ["leftExtra", "rightExtra"] {
            let values = try #require(prefs[key] as? [Any])
            let encoded = try JSONSerialization.data(withJSONObject: values)
            let entries = try JSONDecoder().decode([IslandContent].self, from: encoded)
            #expect(entries.count == 2 && entries.last == cpu)
        }
        loaded.leftReadings.removeLast()
        let reopened = try PreferencesFile.decode(PreferencesFile(loaded).data(preserving: saved))
        #expect(reopened.leftReadings == [up])
        #expect(reopened.rightReadings == [cpu, up])
    }

    @Test func islandWingGeometry() {
        let screen = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        for inset in [CGFloat(0), 24, 32] {
            func plan(_ a: Int, _ b: Int) -> IslandGeometry {
                IslandGeometry(screen: screen, topInset: inset,
                    leading: CGRect(x: -1440, y: 868, width: 619, height: 32),
                    trailing: CGRect(x: -620, y: 868, width: 620, height: 32),
                    leftCount: a, rightCount: b, showMetrics: true, menuBarBottom: 868)
            }
            let blank = plan(0, 0)
            let widths: [CGFloat] = inset == 0 ? [0, 55, 70, 70] : [1, 32, 70, 70]
            for a in 0...3 {
                for b in 0...3 {
                    let g = plan(a, b)
                    #expect(g.trigger == blank.trigger && g.expanded == blank.expanded)
                    #expect(g.compact.minX + widths[a] == blank.exclusion.minX)
                    #expect(g.compact.maxX - widths[b] == blank.exclusion.maxX)
                    #expect(g.compact.height == blank.compact.height && screen.contains(g.compact))
                    #expect(g.compact.maxY == (inset == 0 ? 868 : 900))
                }
            }
        }
        let narrow = CGRect(x: -224, y: 0, width: 224, height: 320)
        let constrained = IslandGeometry(screen: narrow, topInset: 0, leading: nil, trailing: nil,
                                         leftCount: 3, rightCount: 3, showMetrics: true)
        #expect(narrow.contains(constrained.compact))
        #expect(constrained.trigger == constrained.exclusion && constrained.trigger.width == 38)
    }

    @Test func physicalNotchAndExternalScreenPlacement() {
        let screen = CGRect(x: -1512, y: 110, width: 1512, height: 982)
        let left = CGRect(x: screen.minX, y: screen.maxY - 32, width: 663, height: 32)
        let right = CGRect(x: screen.minX + 848, y: screen.maxY - 32, width: 664, height: 32)
        for a in [false, true] {
            for b in [false, true] {
                let plan = IslandGeometry(screen: screen, topInset: 32, leading: left, trailing: right,
                                          showLeft: a, showRight: b, showMetrics: true)
                #expect(plan.notched)
                #expect(plan.trigger.minX == left.maxX && plan.trigger.maxX == right.minX)
                #expect(plan.trigger.contains(plan.exclusion))
                #expect(plan.trigger.maxY == screen.maxY)
                #expect(plan.expanded.maxY == screen.maxY)
                #expect(plan.expanded.width == 417)
                #expect(plan.message.width == 256)
                #expect(plan.expanded.contains(plan.compact))
                #expect(plan.compact.width == CGFloat(185 + (a ? 32 : 1) + (b ? 32 : 1)))
                #expect(plan.anchor.midX == plan.exclusion.midX)
            }
        }
        // No camera means there are native menus in the middle as well.
        for barHeight in [CGFloat(24), 32, 40] {
            for showLeft in [false, true] {
                for showRight in [false, true] {
                    let menu = CGRect(x: screen.minX, y: screen.maxY - barHeight,
                                      width: screen.width, height: barHeight)
                    let without = IslandGeometry(screen: screen, topInset: 0, leading: nil, trailing: nil,
                        showLeft: showLeft, showRight: showRight, showMetrics: true, menuBarBottom: menu.minY)
                    #expect(!without.notched && without.trigger == without.exclusion)
                    #expect(without.expanded.width == 346)
                    #expect(without.anchor.midX == screen.midX)
                    #expect(without.trigger.midX == screen.midX && without.trigger.width == 38)
                    #expect(without.compact.contains(without.trigger))
                    #expect(without.expanded.contains(without.compact))
                    let expectedWidth = CGFloat(38 + (showLeft ? 55 : 0) + (showRight ? 55 : 0))
                    #expect(without.compact.width == expectedWidth)
                    for frame in [without.trigger, without.compact, without.expanded, without.message] {
                        #expect(frame.maxY == menu.minY)
                        #expect(!frame.intersects(menu))
                    }
                }
            }
        }
        let cramped = PopoverPlacement(anchor: CGRect(x: -50, y: 170, width: 20, height: 22),
            panel: CGSize(width: 400, height: 584), visible: screen)
        #expect(cramped.frame.minY >= screen.minY + 6)
        #expect(cramped.frame.maxX <= screen.maxX - 6)
        #expect(cramped.arrowX + cramped.frame.minX == -40)
    }

    @Test func trendKeepsUnknownAndDropsStaleData() {
        var r = Readings()
        var h = History()
        for i in 0...80 {
            r[.cpuLoad] = i == 70 ? nil : Double(i)
            r[.level] = 50
            h.add(r, at: Double(i), enabled: [.cpu])
        }
        #expect(h[.cpuLoad].count == 61)
        #expect(h[.cpuLoad][50].value == nil)
        #expect(h[.level].isEmpty)
        h.add(r, at: 100, enabled: [.cpu])
        #expect(h[.cpuLoad].count == 1)
        h.add(r, at: 101, enabled: [])
        #expect(h.table.isEmpty)
    }

    @Test func formatAndUnknownValues() {
        var value = Readings()
        #expect(value.string(.cpuLoad) == "—")
        value[.cpuLoad] = 0
        #expect(value.string(.cpuLoad) == "0%")
        value[.cpuLoad] = .infinity
        #expect(value.string(.cpuLoad) == "—")
        #expect(Format.bytes(-1) == "—")
        #expect(Format.bytes(0, rate: true) == "0 B/s")
        #expect(Format.bytes(999_999, compact: true) == "1M")
        #expect(Format.bytes(1_024 * 1_024 * 1_024, binary: true) == "1 GB")
        value.battery.runtimeMinutes = 60
        #expect(value.string(.minutes, mode: .compact) == "00m")
        #expect(value.fraction(.minutes) == 0)
        value.battery.runtimeMinutes = 5
        #expect(value.string(.hours, mode: .compact) == "0h")
        #expect(value.string(.minutes, mode: .compact) == "05m")
        value.battery.runtimeMinutes = 0
        #expect(value.string(.duration) == "—")
    }
}

@Suite("偏好版本兼容与更新备份")
struct PreferencesCompatibilityTests {
    private func withStore(_ test: (PreferencesRepository) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try test(PreferencesRepository(directory: directory))
    }

    // Freeze the actual v1 plugin key space. Decoding with today's PluginID would hide regressions.
    private func checkScreenshotWire(_ data: Data, enabled: Bool) throws {
        enum Build19ID: String, Decodable, CaseIterable {
            case cpu, memory, disk, network, battery, wechat, wipe, shelf, awake
        }
        struct Payload: Decodable {
            let plugins: [Build19ID: PluginPreferences]
            let screenshotEnabled: Bool
        }
        struct File: Decodable { let preferences: Payload }
        let payload = try JSONDecoder().decode(File.self, from: data).preferences
        #expect(Set(payload.plugins.keys) == Set(Build19ID.allCases))
        #expect(payload.screenshotEnabled == enabled)
    }

    @Test func screenshotFirstSaveAndToggles() throws {
        let flagOnly = Data(#"{"version":1,"preferences":{"screenshotEnabled":true}}"#.utf8)
        #expect(try PreferencesFile.decode(flagOnly).isEnabled(.screenshot))
        var prefs = try PreferencesFile.decode(Data(#"{"version":1,"preferences":{"gap":6}}"#.utf8))
        #expect(!prefs.isEnabled(.screenshot))
        // Exercise every Daily 26 preference alongside the separate screenshot switch.
        prefs.appearance = .dark
        prefs.panelOpacity = 78
        prefs.islandOpacity = 0
        prefs.panelFrost = 0
        prefs.islandFrost = 63
        prefs.islandFadeDepth = 5
        prefs.dock = true
        prefs.setEnabled(.awake, true)
        prefs.show(.shelf, at: .shortcuts, false)
        prefs.flip(try #require(prefs.pairs.first))
        prefs.singles[.cpu]?.mark = .label
        prefs.lines[.network]?.unit = .full
        prefs.markGap = 0
        prefs.usagePeriod = .week
        prefs.networkWidth = .fitted
        prefs.extraWidth = 37
        prefs.island.feedback = true
        prefs.leftReadings = [.init(.network, field: .upload), .init(.network, field: .download)]
        prefs.rightReadings = [.init(.battery), .init(.cpu)]
        prefs.wipeDuration = .twoMinutes
        prefs.awakeMode = .display
        prefs.awakeMinutes = 45
        prefs.clipboardRecording = false
        prefs.retention = .week
        for expected in [false, true, false] {
            if expected != prefs.isEnabled(.screenshot) { prefs.setEnabled(.screenshot, expected) }
            for location in Location.allCases { prefs.show(.screenshot, at: location, true) }
            let data = try PreferencesFile(prefs).data()
            try checkScreenshotWire(data, enabled: expected)
            let restored = try PreferencesFile.decode(data)
            #expect(restored == prefs)
            #expect(restored.plugins[.screenshot]?.locations.isEmpty == true)
            let canCapture = restored.action(.screenshot, at: .hotKey) == .capture
            #expect(canCapture == expected)
            #expect(restored.action(.screenshot, at: .shortcuts) == nil)
            #expect(restored.islandReadings(\.leftReadings) == prefs.leftReadings)
            #expect(restored.islandReadings(\.rightReadings) == prefs.rightReadings)
            prefs = restored
        }
        prefs.plugins[.screenshot]?.locations.insert(.menu)
        #expect(throws: (any Error).self) { try JSONEncoder().encode(prefs) }
        #expect(throws: (any Error).self) { try PreferencesFile(prefs).data() }
    }

    @Test func screenshotCannotBeSavedAsASecondIslandReading() throws {
        try withStore { repo in
            try repo.save(Preferences())
            let original = try Data(contentsOf: repo.url)
            for side in [\Preferences.leftReadings, \Preferences.rightReadings] {
                var prefs = Preferences()
                prefs[keyPath: side] = [.init(.cpu), .init(.screenshot)]
                #expect(throws: (any Error).self) { try repo.save(prefs) }
                #expect(try Data(contentsOf: repo.url) == original)
            }
        }
    }

    @Test func screenshotPreviewMigratesOnSaveOnly() throws {
        let opaque = #"{"n":12345678901234567890123456789012345678901,"text":"},\"["}"#
        for enabled in [false, true] {
            try withStore { repo in
                try repo.save(Preferences())
                let original = Data(#"""
                {"version":1,"screenshotEnabled":\#(opaque),"preferences":{
                  "future":\#(opaque),"plugins":["screenshot",{"enabled":\#(enabled),"locations":[]},
                  "cpu",{"enabled":false,"locations":["menu"]}]}}
                """#.utf8)
                try original.write(to: repo.url)
                var value = try repo.load()
                #expect(value.isEnabled(.screenshot) == enabled)
                #expect(!value.isEnabled(.cpu))
                try repo.backupForUpdate()
                #expect(try Data(contentsOf: repo.url) == original)
                for next in [enabled, !enabled, enabled] {
                    value.setEnabled(.screenshot, next)
                    try repo.save(value)
                    let data = try Data(contentsOf: repo.url)
                    try checkScreenshotWire(data, enabled: next)
                    let text = String(decoding: data, as: UTF8.self)
                    #expect(text.contains("\"screenshotEnabled\":" + opaque))
                    #expect(text.contains("\"future\":" + opaque))
                    #expect(try repo.load() == value)
                }
            }
        }
    }

    @Test func ambiguousScreenshotPreferencesNeverAuthorizeRewrite() throws {
        let row = #""screenshot",{"enabled":true,"locations":[]}"#
        try withStore { repo in
            try repo.save(Preferences())
            for fields in [
                #""screenshotEnabled":null"#, #""screenshotEnabled":1"#, #""screenshotEnabled":"true""#,
                #""screenshotEnabled":true,"screenshot\u0045nabled":false"#,
                #""screenshotEnabled":true,"plugins":[\#(row)]"#,
                #""screenshotEnabled":false,"plugins":[\#(row)]"#,
                #""plugins":[\#(row),\#(row)]"#,
                #""plugins":["screenshot",{"enabled":false,"en\u0061bled":true,"locations":[]}]"#,
                #""plugins":["screenshot",{"enabled":true,"locations":[],"locations":["menu"]}]"#,
                #""plugins":["screenshot",{"enabled":true,"locations":["menu"]}]"#,
                #""plugins":["screenshot",{"enabled":true,"locations":[],"future":null}]"#,
                #""plugins":["cpu",{"enabled":true,"locations":["screenshot"]}]"#,
                #""pairs":[{"top":"cpu","top":"screenshot","top":"cpu","bottom":"memory"}]"#,
                #""order":["screenshot"]"#, #""pairs":[{"top":"cpu","bottom":"screenshot"}]"#,
                #""leftExtra":[{"plugin":"screenshot","field":"level"}]"#,
                #""rightExtra":[{"plugin":"cpu","field":"cpuLoad"},{"plugin":"screenshot","field":"level"}]"#,
                #""leftExtra":[{"plugin":"cpu","plugin":"screenshot","field":"cpuLoad"}]"#
            ] {
                let original = Data(#"{"version":1,"preferences":{\#(fields)}}"#.utf8)
                try original.write(to: repo.url)
                #expect(throws: (any Error).self) { try repo.load() }
                #expect(throws: (any Error).self) { try repo.backupForUpdate() }
                #expect(throws: (any Error).self) { try repo.save(Preferences()) }
                #expect(try Data(contentsOf: repo.url) == original)
            }
        }
    }

    @Test func invalidIslandStylesCannotAuthorizeRewrite() throws {
        let style = #"{"plugin":"battery","field":"level","mark":"power"}"#
        let identity = #""plugin":"battery","field":"level""#
        try withStore { repo in
            try repo.save(Preferences())
            for styles in [
                "null", "[]", #"{"left":null}"#, #"{"third":\#(style)}"#,
                #"{"left":\#(style),"l\u0065ft":\#(style)}"#,
                #"{"left":{\#(identity),"mark":"power","m\u0061rk":"battery"}}"#,
                #"{"rightExtra":{\#(identity),"future":true}}"#,
                #"{"leftExtra":{\#(identity),"mark":"words"}}"#,
                #"{"left":{\#(identity),"mark":null}}"#, #"{"left":{\#(identity),"iconOnly":1}}"#,
                #"{"right":{\#(identity),"unit":"unknown"}}"#,
                #"{"left":{"plugin":"screenshot","field":"level","iconOnly":true}}"#,
                #"{"right":{"plugin":"cpu","field":"level","mark":"label"}}"#
            ] {
                let original = Data(#"{"version":1,"preferences":{"islandStyles":\#(styles)}}"#.utf8)
                try original.write(to: repo.url)
                #expect(throws: (any Error).self) { try repo.load() }
                #expect(throws: (any Error).self) { try repo.backupForUpdate() }
                #expect(throws: (any Error).self) { try repo.save(Preferences()) }
                #expect(try Data(contentsOf: repo.url) == original)
            }
        }
    }

    @Test func oldReaderPreservesFutureFieldsAcrossSaves() throws {
        try withStore { repo in
            try repo.save(Preferences())
            var value = try repo.load()
            // Simulate a newer writer adding fields after the host loaded its model.
            let future = #"{"huge":12345678901234567890123456789012345678901,"mixed":[null,true,"},\"["]}"#
            let source = Data(#"{"version":1,"preferences":{"gap":3,"future":\#(future),"clipboardRecording":true},"outer":\#(future)}"#.utf8)
            try source.write(to: repo.url)
            #expect(try repo.load().clipboardRecording == true)
            value.gap = 8
            value.clipboardRecording = nil
            try repo.save(value)
            try repo.save(repo.load())
            let raw = try Data(contentsOf: repo.url)
            let output = String(decoding: raw, as: UTF8.self)
            #expect(output.contains("\"future\":" + future))
            #expect(output.contains("\"outer\":" + future))
            let oldReader = try JSONDecoder().decode(PreferencesFile.self, from: raw)
            #expect(oldReader.version == 1)
            #expect(oldReader.preferences == value)
            #expect(try FileManager.default.contentsOfDirectory(atPath: repo.directory.path) == ["Preferences.json"])
        }
    }

    @Test func unsafeRewriteLeavesOriginalIntact() throws {
        try withStore { repo in
            try repo.save(Preferences())
            for input in [
                #"{"version":2,"preferences":{}}"#,
                #"{"version":1,"preferences":{"gap":"bad"}}"#,
                #"{"version":1,"preferences":{"plugins":["future",{"enabled":true,"locations":[]}]}}"#,
                #"{"version":1,"preferences":{"plugins":["cpu",{"enabled":true,"locations":[],"future":{"a":1}}]}}"#,
                #"{"version":1,"preferences":{"plugins":["cpu",{"enabled":true,"locations":[]},"cpu",{"enabled":false,"locations":[]}]}}"#,
                #"{"version":1,"preferences":{"lines":["network",{"mark":"arrows","field":"download","future":true}]}}"#,
                #"{"version":1,"preferences":{"future":true,"future":false}}"#,
                "{"
            ] {
                let original = Data(input.utf8)
                try original.write(to: repo.url)
                #expect(throws: (any Error).self) { try repo.load() }
                #expect(throws: (any Error).self) { try repo.backupForUpdate() }
                #expect(throws: (any Error).self) { try repo.save(Preferences()) }
                #expect(try Data(contentsOf: repo.url) == original)
                #expect(try FileManager.default.contentsOfDirectory(atPath: repo.directory.path) == ["Preferences.json"])
            }
        }
    }

    @Test func incompatiblePluginIsRejectedBeforeUpdateAndOnlyRecoveredExplicitly() throws {
        try withStore { repo in
            try repo.save(Preferences())
            let valid = try Data(contentsOf: repo.url)
            try repo.backupForUpdate()
            let backup = repo.directory.appendingPathComponent("Preferences-before-update.backup")
            let original = Data(#"{"version":1,"preferences":{"plugins":["cpu",{"enabled":true,"locations":["menu"],"future":null}]}}"#.utf8)
            try original.write(to: repo.url)

            // A plain Codable read ignores the extra member, so it cannot alone authorize a write.
            _ = try JSONDecoder().decode(PreferencesFile.self, from: original)
            func expectUnsupported(_ operation: () throws -> Void) throws {
                do {
                    try operation()
                    Issue.record("Unexpectedly accepted a plugin setting the v1 writer cannot preserve")
                } catch CocoaError.fileReadUnsupportedScheme { }
            }
            try expectUnsupported { _ = try repo.load() }
            try expectUnsupported { try repo.backupForUpdate() }
            try expectUnsupported { try repo.save(Preferences()) }
            #expect(try Data(contentsOf: repo.url) == original)
            #expect(try Data(contentsOf: backup) == valid)

            try repo.recover(Preferences())
            #expect(try repo.load() == Preferences())
            #expect(try Data(contentsOf: backup) == valid)
            let files = try FileManager.default.contentsOfDirectory(at: repo.directory, includingPropertiesForKeys: nil)
            let recovery = try #require(files.first { $0.pathExtension == "backup" && $0.lastPathComponent != backup.lastPathComponent })
            #expect(try Data(contentsOf: recovery) == original)
        }
    }

    @Test func legacyMissingControlsPluginsAndLineUnitsRemainWritable() throws {
        try withStore { repo in
            try FileManager.default.createDirectory(at: repo.directory, withIntermediateDirectories: true)
            // The legacy line format in LayoutTests contains only mark and field.
            // Profiles predating shelf, awake and automatic recording omit their keys entirely.
            let original = Data(#"""
            {"version":1,"preferences":{
              "plugins":["wechat",{"enabled":false,"locations":["sharing"]},
                         "cpu",{"enabled":true,"locations":["menu"]}],
              "lines":["network",{"mark":"arrows","field":"download"}],
              "pairs":[],"gap":6
            }}
            """#.utf8)
            try original.write(to: repo.url)
            var profile = try repo.load()
            #expect(profile.gap == 6 && profile.pairs.isEmpty)
            #expect(profile.isEnabled(.shelf) && !profile.isEnabled(.awake))
            #expect(!profile.isEnabled(.wechat) && profile.clipboardRecording == nil)
            #expect(profile.line(.network).unit == .compact)
            #expect(profile.awakeMinutes == 0 && profile.awakeMode == .system)
            #expect(profile.panelOpacity == 100)
            try repo.backupForUpdate()
            profile.panelOpacity = 30
            profile.island.left = IslandContent(.network, field: .download)
            profile.island.right = IslandContent(.battery, field: .level)
            profile.clipboardRecording = false
            try repo.save(profile)
            #expect(try repo.load() == profile)
            let backup = repo.directory.appendingPathComponent("Preferences-before-update.backup")
            #expect(try Data(contentsOf: backup) == original)
        }
    }

    @Test func refuseLinksAndOversizedMergedOutput() throws {
        try withStore { repo in
            let fm = FileManager.default
            try repo.save(Preferences())
            let original = Data(#"{"version":1,"preferences":{"future":"\#(String(repeating: "x", count: 1_048_450))"}}"#.utf8)
            try original.write(to: repo.url)
            let value = try repo.load()
            #expect(throws: (any Error).self) { try repo.save(value) }
            #expect(try Data(contentsOf: repo.url) == original)

            let target = repo.directory.appendingPathComponent("fixture")
            try fm.moveItem(at: repo.url, to: target)
            try fm.createSymbolicLink(at: repo.url, withDestinationURL: target)
            #expect(throws: (any Error).self) { try repo.backupForUpdate() }
            #expect(throws: (any Error).self) { try repo.save(value) }
            #expect(try Data(contentsOf: target) == original)
            #expect(try fm.destinationOfSymbolicLink(atPath: repo.url.path) == target.path)
        }
    }

    @Test func updateBackupIsExactSingleAndExplicit() throws {
        try withStore { repo in
            let fm = FileManager.default
            try repo.backupForUpdate()
            #expect(!fm.fileExists(atPath: repo.directory.path))
            try fm.createDirectory(at: repo.directory, withIntermediateDirectories: true)
            let partial = Data(#"{"version":1,"preferences":{"dock":true,"gap":6,"pairs":[]}}"#.utf8)
            try partial.write(to: repo.url)
            try repo.backupForUpdate()
            let backup = repo.directory.appendingPathComponent("Preferences-before-update.backup")
            #expect(try Data(contentsOf: backup) == partial)
            var value = try repo.load()
            value.gap = 7
            try repo.save(value)
            #expect(try Data(contentsOf: backup) == partial)
            let current = try Data(contentsOf: repo.url)
            try repo.backupForUpdate()
            #expect(try Data(contentsOf: backup) == current)
            #expect(try PreferencesFile.decode(Data(contentsOf: backup)) == value)
            #expect(try fm.contentsOfDirectory(atPath: repo.directory.path).count == 2)
            try Data([0xff]).write(to: repo.url)
            #expect(throws: (any Error).self) { try repo.backupForUpdate() }
            #expect(try Data(contentsOf: backup) == current)
            try current.write(to: repo.url)
            try fm.removeItem(at: backup)
            try fm.createDirectory(at: backup, withIntermediateDirectories: false)
            #expect(throws: (any Error).self) { try repo.backupForUpdate() }
            #expect(try Data(contentsOf: repo.url) == current)
        }
    }
}
