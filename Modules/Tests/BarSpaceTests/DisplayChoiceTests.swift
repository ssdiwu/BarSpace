import Foundation
@testable import BarSpaceCore
import Testing

@Suite("灵动岛交互与温度偏好")
struct DisplayChoiceTests {
    @Test func defaultsAndV1Migration() throws {
        let old = Data(#"{"version":1,"preferences":{"island":{"enabled":true,"hover":true,"feedback":false,"allowWithoutNotch":false,"onPowerChange":true,"onChargeLimit":true,"onCopySuccess":false,"onCopyFailure":true,"order":["cpu"]},"futureField":9007199254740993}}"#.utf8)
        var prefs = try PreferencesFile.decode(old)
        #expect(!prefs.islandAvoidsMenu && !prefs.cpuTrendTemperature)
        #expect(prefs.cpuTemperatureSource == .cpuMean)
        prefs.leftReadings = [.init(.network, field: .upload), .init(.cpu)]
        prefs.rightReadings = [.init(.battery, mark: .rings, iconOnly: true)]
        prefs.setEnabled(.screenshot, true)
        let layout = prefs.island
        for avoid in [true, false] {
            for chart in [true, false] {
                for source in TemperatureSource.allCases {
                    prefs.islandAvoidsMenu = avoid
                    prefs.cpuTrendTemperature = chart
                    prefs.cpuTemperatureSource = source
                    let data = try PreferencesFile(prefs).data(preserving: old)
                    let restored = try PreferencesFile.decode(data)
                    #expect(restored == prefs && restored.island == layout)
                    #expect(String(decoding: data, as: UTF8.self).contains("9007199254740993"))
                    let text = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
                    let top = try #require(text["preferences"] as? [String: Any])
                    #expect((top["islandAvoidsMenu"] != nil) == avoid)
                    #expect((top["cpuTrendTemperature"] != nil) == chart)
                    #expect((top["cpuTemperatureSource"] != nil) == (source != .cpuMean))
                }
            }
        }
    }

    @Test func daily28BatterySourceMigratesOnlyInPreferences() throws {
        let old = Data(#"{"version":1,"preferences":{"cpuTemperatureSource":"battery","cpuTrendTemperature":true,"islandAvoidsMenu":true}}"#.utf8)
        let prefs = try PreferencesFile.decode(old)
        #expect(prefs.cpuTemperatureSource == .cpuMean)
        #expect(prefs.cpuTrendTemperature && prefs.islandAvoidsMenu)
        let saved = try PreferencesFile(prefs).data(preserving: old)
        #expect(!String(decoding: saved, as: UTF8.self).contains("cpuTemperatureSource"))
        #expect(try PreferencesFile.decode(saved) == prefs)
        #expect(TemperatureSource(rawValue: "battery") == nil)
    }

    @Test func badDisplayChoicesAreNotSilentlyOverwritten() {
        for fields in [#""cpuTemperatureSource":"Battery""#, #""cpuTemperatureSource":0"#,
                       #""cpuTemperatureSource":"wrong""#, #""cpuTemperatureSource":null"#,
                       #""cpuTrendTemperature":1"#, #""islandAvoidsMenu":"false""#,
                       #""islandAvoidsMenu":true,"islandAvoidsMenu":false"#] {
            let data = Data(#"{"version":1,"preferences":{\#(fields)}}"#.utf8)
            #expect(throws: (any Error).self) { try PreferencesFile.decode(data) }
            #expect(throws: (any Error).self) { try PreferencesFile(Preferences()).data(preserving: data) }
        }
    }
}
