import Foundation
import Testing
@testable import BarSpaceCore

@Suite("菜单栏与灵动岛的独立样式")
struct AppearanceTests {
    @Test func preservesAutomaticDefaultsForExistingUsers() throws {
        let data = Data(#"{"version":1,"preferences":{"markGap":0,"extraWidth":27,"networkWidth":"fitted"}}"#.utf8)
        let p = try PreferencesFile.decode(data)
        #expect(p.menuAppearance == .menu && p.islandAppearance == .island)
        #expect(p.menuAppearance.pointSize == nil && p.islandAppearance.iconSize == nil)
        #expect(p.menuAppearance.face == .system && p.islandAppearance.face == .rounded)
        #expect(p.markGap == 0 && p.extraWidth == 27 && p.networkWidth == .fitted)
        #expect(p.islandSizing.networkWidth == .reserved && p.islandSizing.markGap == 3)
        #expect(p.islandSizing.equalWidth && p.islandSizing.leftWidth == nil)
        let original = try PreferencesFile(p).data()
        let root = try #require(JSONSerialization.jsonObject(with: original) as? [String: Any])
        let fields = try #require(root["preferences"] as? [String: Any])
        for key in ["menuAppearance", "islandAppearance", "islandSizing"] { #expect(fields[key] == nil) }
    }

    @Test func independentStylesSurviveResetAndReload() throws {
        var p = Preferences()
        p.islandSizing.equalWidth = false
        p.islandSizing.leftWidth = 61
        p.islandSizing.rightWidth = 83
        p.islandSizing.networkWidth = .fitted
        p.islandSizing.markGap = 0
        p.islandSizing.padding = 0
        p.islandAppearance.face = .monospaced
        p.islandAppearance.weight = .bold
        p.islandAppearance.lineGap = 0
        p.islandAppearance.alignment = .trailing
        p.islandAppearance.pointSize = 11.5
        p.menuAppearance.pointSize = 9
        p.menuAppearance.iconSize = 17
        p.menuAppearance.monospacedDigits = false
        p.menuAppearance.alignment = .leading
        p.markGap = 8
        let saved = try PreferencesFile(p).data()
        var copy = try PreferencesFile.decode(saved)
        #expect(p == copy)
        copy.resetMenu()
        #expect(copy.menuAppearance == .menu && copy.markGap == 2)
        #expect(copy.islandSizing == p.islandSizing && copy.islandAppearance == p.islandAppearance)
        let updated = try PreferencesFile(copy).data(preserving: saved)
        #expect(try PreferencesFile.decode(updated) == copy)
    }

    @Test func boundSizesAtThePointOfUseAndOnDisk() throws {
        var p = Preferences()
        p.islandSizing.leftWidth = -1
        p.islandSizing.rightWidth = 1800
        p.islandSizing.padding = 16
        p.islandSizing.markGap = 9
        p.islandAppearance.lineGap = 8
        p.menuAppearance.iconSize = -9
        p.menuAppearance.pointSize = 9.74
        p.islandAppearance.pointSize = 13
        let file = try PreferencesFile(p).data()
        p.normalize()
        #expect(try PreferencesFile.decode(file) == p)
        #expect(p.menuAppearance.pointSize == 9.5 && p.islandAppearance.pointSize == 12)
        #expect(p.menuAppearance.iconSize == 8 && p.islandAppearance.lineGap == 4)
        #expect(p.islandSizing.leftWidth == 24 && p.islandSizing.rightWidth == 128)
        #expect(p.islandSizing.padding == 12 && p.islandSizing.markGap == 8)
        p.islandAppearance.pointSize = .infinity
        p.normalize()
        #expect(p.islandAppearance.pointSize == nil)
    }

    @Test func malformedStyleNeverAuthorizesOverwrite() {
        for fields in [
            #""menuAppearance":null"#, #""islandAppearance":[]"#,
            #""islandSizing":{"networkWidth":"reserved","equalWidth":true,"markGap":3,"padding":4,"extra":1}"#,
            #""islandSizing":{"networkWidth":"reserved","equalWidth":true,"markGap":3,"padding":4,"padding":1}"#,
            #""menuAppearance":{"face":"other","weight":"bold","lineGap":2,"alignment":"center","monospacedDigits":true}"#
        ] {
            let bad = Data(#"{"version":1,"preferences":{\#(fields)}}"#.utf8)
            #expect(throws: (any Error).self) { try PreferencesFile.decode(bad) }
            #expect(throws: (any Error).self) { try PreferencesFile(Preferences()).data(preserving: bad) }
        }
    }
}
