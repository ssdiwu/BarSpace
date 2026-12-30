import Testing
import BarSpaceCore

@Suite("最近 60 秒的读数")
struct HistoryTests {
    @Test func allCurvesKeepBothEndsAndEverySampleInBetween() {
        let fields: [Field] = [.cpuLoad, .memoryLoad, .diskRead, .diskWrite, .upload, .download, .level, .watts]
        #expect(History.tracked == fields)
        #expect(History.length == 60)
        let enabled = Set(PluginID.metrics)
        var history = History()
        var readings = Readings()
        for tick in 0...120 {
            for (index, field) in fields.enumerated() {
                readings[field] = Double(index * 1000 + tick)
            }
            history.add(readings, at: Double(tick) / 2, enabled: enabled)
        }
        let snapshot = history
        let power = history[.watts]
        history.add(Readings(), at: 62.5, enabled: enabled)
        for (index, field) in fields.enumerated() {
            let original = (0...120).map { tick in
                History.Sample(Double(tick) / 2, Double(index * 1000 + tick))
            }
            #expect(snapshot[field] == original)
            #expect(history[field] == Array(original.dropFirst(5)) + [.init(62.5, nil)])
        }
        #expect(power == snapshot[.watts])
    }

    @Test func zeroAndSignedPowerAreValuesAndUnknownBreaksTheLine() {
        var history = History()
        var readings = Readings()
        for (time, value) in [0.0, 0, .nan, -13.091, .infinity, 1.25].enumerated() {
            readings[.watts] = value
            history.add(readings, at: Double(time), enabled: [.battery])
        }
        let power = history[.watts]
        #expect(power.map(\.value) == [0, 0, nil, -13.091, nil, 1.25])
        #expect(History.hasLine(power))
        #expect(!History.hasLine(Array(power.dropFirst())))
        #expect(!History.hasLine(history[.level]))
        let start = History.Sample(0, 0)
        #expect(History.Sample(2.7, 1).connects(to: start))
        #expect(!History.Sample(2.7.nextUp, 1).connects(to: start))
    }

    @Test func invalidClockIsIgnoredAndResetsUseTheOriginalThreshold() {
        var history = History()
        func add(_ time: Double) { history.add(Readings(), at: time, enabled: [.cpu]) }
        add(0)
        add(6)
        #expect(history[.cpuLoad].map(\.time) == [0, 6])
        let before = history
        for time in [Double.nan, .infinity, -.infinity] {
            history.add(Readings(), at: time, enabled: [])
            #expect(history == before)
        }
        add(6)
        #expect(history[.cpuLoad].map(\.time) == [6])
        add(0)
        #expect(history[.cpuLoad].map(\.time) == [0])
        let justPastLimit = Double(6).nextUp
        add(justPastLimit)
        #expect(history[.cpuLoad].map(\.time) == [justPastLimit])
    }

    @Test func eachPluginControlsOnlyItsOwnCurves() {
        let enabled = Set(PluginID.allCases)
        for field in History.tracked {
            #expect(PluginCatalog.all.filter { $0.fields.contains(field) }.count == 1)
        }
        var readings = Readings()
        for field in Field.allCases { readings[field] = 42 }
        var original = History()
        original.add(readings, at: 1, enabled: enabled)
        #expect(Set(original.table.keys) == Set(History.tracked))
        for plugin in enabled {
            var discarded = original
            discarded.discard(plugin)
            var disabled = original
            disabled.add(readings, at: 2, enabled: enabled.subtracting([plugin]))
            for field in History.tracked {
                let removed = plugin.manifest.fields.contains(field)
                #expect(discarded.table[field] == (removed ? nil : original.table[field]))
                #expect(disabled[field].map(\.time) == (removed ? [] : [1, 2]))
            }
            disabled.add(Readings(), at: 3, enabled: enabled)
            for field in plugin.manifest.fields where History.tracked.contains(field) {
                #expect(disabled[field] == [.init(3, nil)])
            }
        }
        for field in History.tracked {
            #expect(original[field] == [.init(1, 42)])
        }
    }

    @Test func returningFromABurstPreservesTheFullWindowAndOldSnapshots() {
        var history = History()
        var input = Readings()
        var expected = [History.Sample]()
        func append(_ time: Double, _ watts: Double?) {
            input[.watts] = watts
            input[.cpuLoad] = time
            history.add(input, at: time, enabled: [.battery, .cpu])
            expected.append(.init(time, watts))
            expected.removeAll { $0.time < time - History.length }
        }

        for i in 0...240 { append(Double(i) / 4, i.isMultiple(of: 7) ? nil : -Double(i)) }
        #expect(history[.watts] == expected && expected.count == 241)
        let cpu = history[.cpuLoad]
        for i in 61...122 {
            append(Double(i), i.isMultiple(of: 3) ? nil : 0)
            #expect(history[.watts] == expected)
        }
        #expect(history[.watts].count == 61)
        // A restart can put more than 61 points back inside the window.
        append(122.25, nil)
        append(122.50, -0.05)
        #expect(history[.watts] == expected && expected.count == 62)
        #expect(cpu == (0...240).map { History.Sample(Double($0) / 4, Double($0) / 4) })
    }

    @Test func aRetainedSeriesOutlivesRollingAndDiscard() {
        var history = History()
        var readings = Readings()
        for time in 0...60 {
            readings[.cpuLoad] = Double(time)
            history.add(readings, at: Double(time), enabled: [.cpu])
        }
        let saved = history[.cpuLoad]
        history.add(Readings(), at: 61, enabled: [.cpu])
        #expect(history[.cpuLoad].first == .init(1, 1))
        #expect(history[.cpuLoad].last == .init(61, nil))
        history.discard(.cpu)
        #expect(history.table.isEmpty)
        #expect(saved == (0...60).map { History.Sample(Double($0), Double($0)) })
    }
}
