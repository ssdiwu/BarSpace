import Testing
import CoreGraphics
import Foundation
@testable import BarSpaceCore

@Suite("布局、插件和配置")
struct LayoutTests {
    @Test func pluginSurfacesAndGatesMatchTheirDeclarations() {
        let prefs = Preferences()
        #expect(Set(PluginCatalog.all.map(\.id)) == Set(PluginID.allCases))
        for item in PluginCatalog.all {
            #expect(!item.title.isEmpty && !item.title.hasPrefix("Core."))
            #expect(Set(item.entries.map(\.surface)).count == item.entries.count)
            #expect(Set(item.entries.compactMap(\.visibility)) == Set(item.locations))
            #expect(item.defaultLocations.isSubset(of: Set(item.locations)))
            var off = prefs
            off.setEnabled(item.id, false)
            for entry in item.entries {
                #expect(off.action(item.id, at: entry.surface) == nil)
                var on = prefs
                on.setEnabled(item.id, true)
                if let location = entry.visibility {
                    on.show(item.id, at: location, false)
                    #expect(on.action(item.id, at: entry.surface) == nil)
                    on.show(item.id, at: location, true)
                }
                #expect(on.action(item.id, at: entry.surface) == entry.action)
            }
        }
        #expect(prefs.tools(at: .shortcuts) == [.wipe, .shelf])
        #expect(prefs.tools(at: .island) == [.wipe, .shelf])
        #expect(prefs.action(.shelf, at: .islandDrop) == .acceptFiles)
        #expect(prefs.action(.wechat, at: .island) == .notify)
        #expect(prefs.action(.wechat, at: .sharing) == .receiveShare)
        #expect(prefs.action(.wechat, at: .shortcuts) == nil)
        #expect(prefs.action(.wipe, at: .contextMenu) == .chooseDuration)
        #expect(PluginID.wipe.manifest.requirements == [.accessibility, .inputMonitoring])
        #expect(PluginID.shelf.manifest.requirements == [.clipboardAccess])
        var hidden = prefs
        hidden.island.enabled = false
        #expect(hidden.tools(at: .island).isEmpty)
        #expect(hidden.action(.shelf, at: .islandDrop) == nil)
        #expect(hidden.action(.shelf, at: .shortcuts) == .shelf)
    }

    @Test func localizationsAreIndependentOfStoredIdentifiers() throws {
        #expect(L10n.string("App.name", language: "zh-Hans") == "栏间")
        #expect(L10n.string("App.name", language: "en") == "BarSpace")
        for (language, label) in [("zh-Hans", "在程序坞显示栏间"), ("en", "Show BarSpace in the Dock")] {
            let format = try #require(L10n.string("Settings.general.dock", language: language))
            let appName = try #require(L10n.string("App.name", language: language))
            #expect(String(format: format, appName) == label)
        }
        #expect(L10n.string("Shelf.title", language: "zh-Hans") == "剪贴板")
        #expect(L10n.string("Shelf.title", language: "en") == "Clipboard")
        #expect(L10n.string("Transfer.share.menuTitle", language: "en") == "Copy Chat ZIP")
        var p = Preferences()
        p.setEnabled(.shelf, false)
        p.setEnabled(.wechat, false)
        p.show(.wipe, at: .menu, true)
        let data = try JSONEncoder().encode(p)
        let recovered = try JSONDecoder().decode(Preferences.self, from: data)
        #expect(recovered == p)
        var old = p
        old.plugins.removeValue(forKey: .shelf)
        let legacy = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(old))
        #expect(legacy.isEnabled(.shelf) && !legacy.isEnabled(.wechat))
        #expect(legacy.isShown(.wipe, at: .menu))
        #expect(legacy.clipboardRecording == nil)
        for decision in [false, true] {
            old.clipboardRecording = decision
            let roundTrip = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(old))
            #expect(roundTrip.clipboardRecording == decision)
        }
    }

    @Test func manifest() {
        #expect(PluginID.metrics.count == 5)
        #expect(PluginCatalog.all.filter { $0.origin == .system }.map(\.id) == [.cpu, .memory, .disk, .network, .battery])
        #expect(Set(PluginCatalog.all.filter { $0.origin == .official }.map(\.id)) == [.wechat, .wipe, .shelf, .awake, .cables])
        #expect(Set(PluginCatalog.all.flatMap(\.fields)) == Set(Field.allCases))
        var prefs = Preferences()
        #expect(prefs.menuColumns == [.pair(.init(.cpu,.memory)), .single(.network), .single(.battery)])
        prefs.show(.cpu, at: .menu, false)
        #expect(prefs.menuColumns.first == .single(.memory))
        #expect(prefs.overviewItems.contains(.cpu))
        #expect(prefs.islandItems.contains(.cpu))
        #expect(prefs.activeMetrics.contains(.cpu))
        prefs.show(.cpu, at: .menu, true)
        prefs.setEnabled(.cpu, false)
        #expect(!prefs.activeMetrics.contains(.cpu))
        #expect(!prefs.overviewItems.contains(.cpu))
        #expect(!prefs.islandItems.contains(.cpu))
        prefs.setEnabled(.cpu, true)
        #expect(prefs.menuColumns.first == .pair(.init(.cpu, .memory)))
        for id in PluginID.allCases { prefs.setEnabled(id, false) }
        #expect(prefs.menuColumns == [.fallback])
        #expect(prefs.activeMetrics.isEmpty)
    }

    @Test func hideAndSwapAndPreserveLineUnits() throws {
        var p = Preferences()
        p.show(.memory, at: .menu, false)
        let pair = try #require(p.pair(for: .cpu))
        p.flip(pair)
        #expect(!p.isShown(.memory, at: .menu))
        p.flip(pair)
        p.replace(.cpu, with: .memory)
        #expect(p.isShown(.memory, at: .menu))
        #expect(p.menuColumns.first == .pair(Pair(.memory, .cpu)))
        let added = p.pair(.network, .disk)
        #expect(added)
        p.lines[.network]?.unit = .full
        p.singles[.network]?.unit = .compact
        let decoded = try PreferencesFile.decode(PreferencesFile(p).data())
        #expect(decoded.line(.network).unit == .full && decoded.single(.network).unit == .compact)
        let before = Data(#"{"mark":"arrows","field":"download"}"#.utf8)
        let legacy = try JSONDecoder().decode(LineStyle.self, from: before)
        #expect(legacy.unit == .compact)
        let malformed = Data(#"{"mark":"arrows","field":"download","unit":null}"#.utf8)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(LineStyle.self, from: malformed) }
    }

    @Test func allPairs() throws {
        var checked = Set<String>()
        for a in PluginID.metrics {
            for b in PluginID.metrics where b != a {
                var prefs = Preferences()
                prefs.pairs = []
                prefs.singles[a]?.unit = .full
                let before = prefs.singles
                let success = prefs.pair(a, b)
                #expect(success)
                let repeated = prefs.pair(b, b)
                #expect(!repeated)
                let p = try #require(prefs.pair(for: a))
                checked.insert(p.id)
                #expect(prefs.menuColumns.contains(.pair(Pair(a, b))))
                #expect(prefs.paired(a) && prefs.paired(b))
                prefs.lines[a]?.mark = .hidden
                prefs.flip(p)
                #expect(prefs.menuColumns.contains(.pair(Pair(b, a))))
                prefs.show(a, at: .menu, false)
                #expect(prefs.menuColumns.contains(.single(b)))
                prefs.show(a, at: .menu, true)
                #expect(prefs.menuColumns.contains(.pair(Pair(b, a))))
                prefs.unpair(p)
                #expect(prefs.singles == before)
                #expect(prefs.pairs.isEmpty)
                #expect(prefs.menuColumns.contains(.single(a)))
                #expect(prefs.menuColumns.contains(.single(b)))
            }
        }
        #expect(checked.count == 10)
    }

    @Test func swapsAndPersistence() throws {
        var p = Preferences()
        let combined = p.pair(.disk, .network)
        #expect(combined)
        p.replace(.cpu, with: .network)
        #expect(p.pairs == [Pair(.network, .memory), Pair(.disk,.cpu)])
        p.replace(.cpu, with: .battery)
        #expect(p.pairs == [Pair(.network, .memory), Pair(.disk,.battery)])
        #expect(p.menuColumns.contains(.single(.cpu)))
        p.move(.memory, offset: 1)
        #expect(p.order == [.disk, .battery, .network, .memory, .cpu])
        let data = try PreferencesFile(p).data()
        #expect(try PreferencesFile.decode(data) == p)
        var dirty = p
        dirty.gap = 100
        dirty.pairs = [Pair(.cpu, .cpu), Pair(.disk, .network), Pair(.memory, .network), Pair(.wipe, .wechat)]
        dirty.order = [.network, .network, .disk, .wipe]
        dirty.singles[.battery]?.dial.outer = .field(.cpuLoad)
        dirty.lines[.network]?.field = .memoryFree
        dirty.island.left = .init(.wechat)
        dirty.normalize()
        #expect(dirty.pairs == [Pair(.disk, .network)])
        #expect(Set(dirty.order) == Set(PluginID.metrics))
        #expect(dirty.order.count == 5)
        #expect(dirty.single(.battery).dial.outer == .field(.level))
        #expect(dirty.line(.network).field == .download)
        #expect(dirty.island.left == nil)
        #expect(dirty.gap == 9)
        #expect(throws: (any Error).self) { try PreferencesFile.decode(Data("{}".utf8)) }
    }

    @Test func reorderingProperty() throws {
        // Deterministic sequence: pair, swap, hide and unpair arbitrarily for 1,500 steps.
        var rng: UInt64 = 507
        func step(_ end: Int) -> Int {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            return Int((rng >> 16) % UInt64(end))
        }
        var p = Preferences()
        for i in 0..<1500 {
            let a = PluginID.metrics[step(5)]
            let b = PluginID.metrics[step(5)]
            switch step(7) {
            case 0: p.pair(a,b)
            case 1: p.replace(a, with: b)
            case 2: if let pair = p.pair(for: a) { p.flip(pair) }
            case 3: p.show(a, at: .menu, !p.isShown(a, at:.menu))
            case 4: if let pair = p.pair(for: b) { p.unpair(pair) }
            case 5: p.move(b, offset: step(2) == 0 ? -1 : 1)
            default: p.setEnabled(a, !p.isEnabled(a))
            }
            let visible = p.menuColumns.flatMap(\.members)
            #expect(visible == p.visibleMetrics)
            #expect(Set(visible).count == visible.count)
            #expect(p.order.count == 5 && Set(p.order).count == 5)
            let paired = p.pairs.flatMap(\.members)
            #expect(Set(paired).count == paired.count)
            #expect(p.blocks.flatMap { $0 } == p.order)
            if i % 100 == 0 { #expect(try PreferencesFile.decode(PreferencesFile(p).data()) == p) }
        }
    }

    @Test func geometry() throws {
        let columns = [MenuColumn.pair(Pair(.network,.disk)), .single(.battery)]
        let geo = MenuGeometry(columns: columns, widths: [48,52], height: 22, gap: 3, extra: 7)
        #expect(geo.size.width == 110)
        #expect(geo.hit(CGPoint(x: 0, y: 10.5))?.plugin(at: 10.5) == .network)
        #expect(geo.hit(CGPoint(x: 0, y: 11))?.plugin(at: 11) == .disk)
        #expect(geo.hit(CGPoint(x: 109.9, y: 21.9))?.plugin(at: 21.9) == .battery)
        #expect(geo.hit(CGPoint(x: 110, y: 20)) == nil)
        #expect(geo.hit(CGPoint(x: -1, y: 0)) == nil)
        #expect(geo.cells[0].rect(of: .disk).minY == 11)
        for x in [25, 150, 430, 945, 985] {
            let a = CGRect(x:x-15,y:775,width:30,height:22)
            let loc = PopoverPlacement(anchor: a, panel: CGSize(width:400,height:322),
                                       visible: CGRect(x:0,y:70,width:1024,height:700))
            #expect(loc.frame.minX >= 0 && loc.frame.maxX <= 1024)
            #expect(loc.frame.minX + loc.arrowX == CGFloat(x))
            #expect(loc.frame.maxY == a.minY - 3)
        }
    }

    @Test func unifiedBattery() {
        var value = Readings()
        value.battery.runtimeMinutes = 632
        value[.level] = 82
        value.battery.charge = .init(value:90, supported:[80,85,90,95,100])
        #expect(value.string(.hours, mode:.compact) == "10h")
        #expect(value.string(.minutes, mode:.compact) == "32m")
        #expect(value.fraction(.minutes) == 32.0/60.0)
        #expect(value.fraction(.level) == 0.82)
        #expect(value.string(.duration, mode:.compact) == "632m")
        #expect(value.string(.progress) == "91%")
        value.battery.runtimeMinutes = nil
        value.battery.minutesToFull = 120
        #expect(value.string(.runtime) == "—")
        var d = DialStyle.battery
        d.hideText = true
        #expect(d.textFields.isEmpty)
        d.hideText = false
        #expect(d.textFields == [.hours,.minutes])
        for pos in DialPosition.allCases { d[pos] = .hidden }
        d.normalize(for: .battery)
        #expect(d.hasSymbol)
    }
}
