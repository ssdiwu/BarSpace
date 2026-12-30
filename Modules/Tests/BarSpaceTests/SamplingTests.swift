import Testing
import Foundation
import Darwin
import BarSpaceCore
@testable import BarSpaceSystem

extension SamplingTests {
    @Test func historyWindowPreservesBoundaryAndPreviousSnapshot() {
        var readings = Readings()
        var history = History()
        let all = Set(PluginID.metrics)
        for t in 0...60 {
            readings[.watts] = t == 30 ? nil : Double(t)
            history.add(readings, at: Double(t), enabled: all)
        }
        let old = history
        history.add(readings, at: 61, enabled: [.battery])
        #expect(Set(old.table.keys) == Set(History.tracked))
        #expect(old[.watts].first == .init(0, 0))
        #expect(old[.watts].count == 61)
        #expect(Set(history.table.keys) == [.level, .watts])
        #expect(history[.watts].first == .init(1, 1))
        #expect(history[.watts][29] == .init(30, nil))
        let stable = history
        history.add(readings, at: .nan, enabled: [])
        #expect(history == stable)
        history.add(readings, at: 67, enabled: [.battery])
        #expect(history[.watts].first?.time == 7)
        history.add(readings, at: 73.01, enabled: [.battery])
        #expect(history[.watts] == [.init(73.01, 60)])
        readings[.watts] = 0
        history.add(readings, at: 73.01, enabled: [.battery])
        #expect(history[.watts] == [.init(73.01, 0)])
        history.add(readings, at: 45, enabled: [.battery])
        #expect(history[.watts] == [.init(45, 0)])
        history.add(readings, at: 46, enabled: [])
        #expect(history.table.isEmpty)
    }

    @Test func invalidSignedPowerStillUsesUnsignedFallback() {
        var calls = 0
        func read() -> Double? { calls += 1; return 12 }
        let invalid = PowerFlow(connected: false, charging: false, signedWatts: 360, readMagnitude: read, input: nil)
        #expect(invalid.watts == -12 && calls == 1)
        let low = PowerFlow(connected: true, charging: false, signedWatts: -12, readMagnitude: read, input: 0)
        #expect(low.drawingWhileConnected && calls == 2)
        let valid = PowerFlow(connected: true, charging: true, signedWatts: 1.25, readMagnitude: read, input: 80)
        #expect(valid.watts == 1.25 && calls == 2)
        let zero = PowerFlow(connected: true, charging: false, signedWatts: .nan, readMagnitude: { 0 }, input: 12)
        #expect(zero.watts == 0)
    }

    @Test func skipRedundantCurrentReadsButConfirmNegativeOrUnavailablePower() {
        var count = 0
        func read() -> Double { count += 1; return -4.25 }
        for value in [0.0, 1.0, 299.99, -0.049] {
            #expect(LivePower.corroboratingCurrent(value, read: read) == nil)
        }
        #expect(count == 0)
        for value in [-0.05, -25.0, Double.nan, Double.infinity, 300, -300] {
            #expect(LivePower.corroboratingCurrent(value, read: read) == -4.25)
        }
        #expect(count == 6)
    }

    @Test func health() throws {
        let data = Data(#"{"SPPowerDataType":[{"sppower_battery_health_info":{"sppower_battery_health_maximum_capacity":"91%","sppower_battery_health":"Good"}}]}"#.utf8)
        let useEnglish = Bundle.preferredLocalizations(from: ["zh-Hans", "en"],
                                                      forPreferences: Locale.preferredLanguages).first == "en"
        #expect(BatteryHealth.decode(data) == .init(capacity: 91, condition: useEnglish ? "Normal" : "正常"))
        #expect(BatteryHealth.decode(Data()) == nil)
        #expect(BatteryInfo.validDuration(65535) == nil)
    }

    @Test func selectedPowerProfileRequiresAnExactMatch() throws {
        let low = ["Index": 1, "MaxVoltage": 9000, "MaxCurrent": 3000]
        let active = ["Index": 4, "MaxVoltage": 20000, "MaxCurrent": 3500]
        let high = ["Index": 5, "MaxVoltage": 28000, "MaxCurrent": 5000]
        let fields: [String: Any] = ["Watts": 140, "Current": 3500, "AdapterVoltage": 20000,
                                     "UsbHvcHvcIndex": 4, "UsbHvcMenu": [high, low, active]]
        let report = AdapterReport(fields)
        #expect(report.watts == 140)
        let activeContract = try #require(report.contract)
        #expect(activeContract.watts == 70)
        #expect(activeContract.profile == "20 V × 3.5 A")
        for key in ["Current", "AdapterVoltage", "UsbHvcHvcIndex", "UsbHvcMenu"] {
            var partial = fields
            partial[key] = nil
            #expect(AdapterReport(partial).contract == nil)
            #expect(AdapterReport(partial).watts == 140)
        }
        for (key, value): (String, Any) in [
            ("Current", 5000), ("Current", 3500.2), ("AdapterVoltage", 28000),
            ("UsbHvcHvcIndex", 2), ("UsbHvcMenu", [active, active]), ("Watts", 45)
        ] {
            var invalid = fields
            invalid[key] = value
            #expect(AdapterReport(invalid).contract == nil)
        }
        #expect(AdapterReport(["Watts": true]).watts == nil)
        #expect(AdapterReport(["Watts": 70]).contract == nil)
        #expect(AdapterContract(millivolts: Int.max, milliamps: 200) == nil)
        #expect(AdapterContract(millivolts: 15000, milliamps: 0) == nil)
    }

    @Test func chargingFlagDoesNotDiscardBatteryDrawUnderLoad() {
        var sample = Readings()
        var raw: [String: NSNumber] = ["level": 50, "plug": 1, "charging": 1, "toFull": 22,
            "BatteryPower": -13091, "SystemPowerIn": 66430, "SystemLoad": 79521,
            "ma": -1075, "mv": 11445]
        let adapter = AdapterReport(["Watts": 70, "Current": 3500, "AdapterVoltage": 20000,
                                     "UsbHvcHvcIndex": 4, "UsbHvcMenu": [["Index": 4, "MaxVoltage": 20000, "MaxCurrent": 3500]]])
        var history = History()
        for t in 0...60 {
            sample.fillBattery(raw, sensors: nil, limit: .init(value: 100), health: nil, adapter: adapter)
            history.add(sample, at: Double(t), enabled: [.battery])
        }
        #expect(History.hasLine(history[.watts]))
        #expect(history[.watts].allSatisfy { $0.value == -13.091 })
        #expect(sample.battery.contract?.watts == 70)
        #expect(sample.battery.inputWatts == 66.43 && sample.battery.loadWatts == 79.521)
        #expect(sample.battery.state == .drawingWhileConnected)
        #expect(sample.battery.minutesToFull == nil)
        #expect(sample.battery.explanation(watts: sample[.watts]) == L10n.text("Core.battery.supplementing"))
        raw["BatteryPower"] = 495
        raw["SystemLoad"] = 65935
        raw["ma"] = 411
        sample.fillBattery(raw, sensors: nil, limit: .init(), health: nil, adapter: adapter)
        #expect(sample[.watts] == 0.495 && sample.battery.state == .charging)
        #expect(sample.battery.minutesToFull == 22)
        raw["plug"] = 0
        raw["charging"] = 0
        raw["BatteryPower"] = -9200
        sample.fillBattery(raw, sensors: nil, limit: .init(), health: nil, adapter: adapter)
        #expect(sample.battery.contract == nil && sample.battery.adapterWatts == nil)
        #expect(sample.battery.inputWatts == nil && sample.battery.minutesToFull == nil)
        #expect(sample[.watts] == -9.2 && sample.battery.state == .onBattery)
    }

    @Test func noFabricatedDirectionFromAnAdapterOrMissingPower() {
        var data: [String: NSNumber] = ["plug": 1, "charging": 1, "SystemLoad": 79521, "SystemPowerIn": 66430]
        var reading = Readings()
        reading.fillBattery(data, sensors: nil, limit: .init(), health: nil, adapter: nil)
        #expect(reading[.watts] == nil)
        #expect(reading.battery.state == .reportedCharging)
        data["BatteryPower"] = -7900
        data["SystemLoad"] = nil
        reading.fillBattery(data, sensors: nil, limit: .init(), health: nil, adapter: nil)
        #expect(reading[.watts] == -7.9)
        #expect(reading.battery.state == .unknown)
        data["ma"] = -600
        data["mv"] = 12000
        reading.fillBattery(data, sensors: nil, limit: .init(), health: nil, adapter: nil)
        #expect(reading.battery.state == .drawingWhileConnected)
        data["BatteryPower"] = 999999
        data["SystemLoad"] = 74000
        reading.fillBattery(data, sensors: nil, limit: .init(), health: nil, adapter: nil)
        #expect(reading[.watts] == -7.2)
        #expect(reading.battery.state == .drawingWhileConnected)
        #expect(reading.battery.confirmedLoadDeficit == false)
        #expect(reading.battery.explanation(watts: reading[.watts]) == L10n.text("Core.battery.drawingWhileConnected"))
        data["BatteryPower"] = 0
        data["charging"] = 0
        reading.fillBattery(data, sensors: nil, limit: .init(), health: nil, adapter: nil)
        #expect(reading[.watts] == 0 && reading.battery.state == .paused)
    }

    @Test func physicalConnectionAndFastPowerGaugesWinOverStaleReportedSource() throws {
        var raw: [String: NSNumber] = ["level": 50, "plug": 0, "external": 1, "charging": 0, "runtime": 321,
            "BatteryPower": 17500, "SystemPowerIn": 42640, "SystemLoad": 25140, "ma": 300, "mv": 11500]
        let fields: [String: Any] = ["Watts": 70, "Current": 3500, "AdapterVoltage": 20000,
                                     "UsbHvcHvcIndex": 4, "UsbHvcMenu": [["Index": 4, "MaxVoltage": 20000, "MaxCurrent": 3500]]]
        let meter = LivePower(input: 66.43, load: 79.521, battery: -13.091, fromCurrent: -12.2)
        var sample = Readings()
        var reads = 0
        func adapter() -> AdapterReport { reads += 1; return AdapterReport(fields) }
        sample.fillBattery(raw, sensors: nil, limit: .init(), health: nil, adapter: adapter(), live: meter)
        #expect(reads == 1)
        #expect(sample.battery.plugged == true && sample.battery.runtimeMinutes == nil)
        #expect(sample.battery.inputWatts == 66.43 && sample.battery.loadWatts == 79.521)
        #expect(sample.battery.state == .drawingWhileConnected)
        #expect(sample[.watts] == -13.091)
        #expect(sample.battery.confirmedLoadDeficit)
        let profile = try #require(sample.battery.contract)
        var previous = BatteryInfo()
        previous.present = true
        previous.plugged = false
        #expect(IslandNotice.power(from: previous, to: sample.battery) == .negotiatedPower(profile))
        raw["external"] = 0
        raw["plug"] = 1
        sample.fillBattery(raw, sensors: nil, limit: .init(), health: nil, adapter: adapter())
        #expect(reads == 1)
        #expect(sample.battery.state == .onBattery)
        #expect(sample.battery.inputWatts == nil && sample.battery.contract == nil)
        #expect(sample[.watts] == nil)
        let reversed = PowerFlow(connected: false, charging: false, signedWatts: 5, batteryMagnitude: 5, input: nil)
        #expect(reversed.watts == nil)
    }

    @Test func chargingMenuReplaysBriefReversalsWithoutLosingDetail() {
        // One-second samples at 79%, still connected and reported charging, limit 80%.
        let watts = [1.34, 9.73, 7.07, 3.81, 0, -12.49, 6.29, 4.57, 2.65, -1.11, -3.08, -7.71,
                     1.78, 11.14, 2.88, -7.95, 9.10, -6.54, 4.03, 3.31, -5.20, 4.25, 2.63, 5.37]
        var history = History()
        var trend = MenuChargeTrend()
        for (second, power) in watts.enumerated() {
            var sample = Readings()
            sample.fillBattery(["level": 79, "external": 1, "charging": 1], sensors: nil,
                               limit: .init(value: 80), health: nil, adapter: nil,
                               live: LivePower(battery: power, fromCurrent: power))
            trend.apply(to: &sample, charging: true, at: Double(second))
            #expect(sample.menuSupply.symbol == "bolt.fill")
            #expect(sample.menuAccessibilityValue(.supply) == Supply.charging.title)
            #expect(sample.string(.supply, mode: .compact) == Supply.charging.compact)
            #expect(sample.battery.state == (power < 0 ? Supply.drawingWhileConnected : Supply.charging))
            history.add(sample, at: Double(second), enabled: [.battery])
        }
        #expect(history[.watts].compactMap(\.value) == watts)
    }

    @Test func chargingTrendOnlyMasksBriefChangesDuringAChargingSession() {
        var trend = MenuChargeTrend()
        func feed(_ watts: Double?, at time: Double, charging: Bool? = true, connected: Bool = true,
                  level: Double = 79) -> Supply {
            var r = Readings()
            r.battery.present = true
            r.battery.plugged = connected
            r.battery.charge = .init(value: 80)
            r[.watts] = watts
            r[.level] = level
            if !connected { r.battery.state = .onBattery }
            else if let watts, watts < 0 { r.battery.state = .drawingWhileConnected }
            else if charging == false { r.battery.state = .paused }
            else { r.battery.state = watts == nil ? .reportedCharging : .charging }
            trend.apply(to: &r, charging: charging, at: time)
            return r.menuSupply
        }
        for t in 0..<8 { #expect(feed(-12, at: Double(t)) == .charging) }
        #expect(feed(-12, at: 8) == .drawingWhileConnected)
        #expect(feed(1, at: 9) == .drawingWhileConnected)
        for t in 10...18 { _ = feed(8, at: Double(t)) }
        #expect(feed(8, at: 19) == .charging)
        #expect(feed(-2, at: 20, connected: false) == .onBattery)
        #expect(feed(-8, at: 21, level: 80) == .limited)
        #expect(feed(0, at: 22, charging: false) == .paused)
        #expect(feed(-8, at: 23, charging: false) == .drawingWhileConnected)
        #expect(feed(-8, at: 24, charging: nil) == .drawingWhileConnected)
        for t in 25...35 { #expect(feed(-0.4, at: Double(t)) == .charging) }
        for t in 36...46 { _ = feed(-10, at: Double(t)) }
        #expect(feed(-10, at: 47) == .drawingWhileConnected)
        #expect(feed(-10, at: 51) == .charging)
        #expect(feed(nil, at: 52) == .reportedCharging)
        #expect(feed(-10, at: 53) == .charging)
    }

    @Test func atTheDisplayedLimitTheIconDoesNotFollowTheDirectionOfEachSample() {
        var samples = History()
        var raw: [String: NSNumber] = ["level": 80, "external": 1, "charging": 0]
        let target = ChargeLimitState(value: 80, supported: [80, 85, 90, 95, 100])
        var previous: BatteryInfo?
        let values = [0.0, -0.282, 0, -1.91, 0, -13.091, 0, 0.22]
        for (index, watts) in values.enumerated() {
            var r = Readings()
            r.fillBattery(raw, sensors: nil, limit: target, health: nil, adapter: nil,
                          live: LivePower(input: 74, load: 74 - watts, battery: watts, fromCurrent: watts))
            #expect(r.battery.plugged == true && r.menuSupply == .limited)
            #expect(r[.watts] == watts)
            #expect(r.string(.supply, mode: .compact) == Supply.limited.compact)
            #expect(r.menuAccessibilityValue(.supply) == Supply.limited.title)
            #expect(r.menuAccessibilityValue(.watts) == r.string(.watts))
            if watts < 0 {
                #expect(r.battery.state == .drawingWhileConnected)
                #expect(r.string(.supply) == Supply.drawingWhileConnected.title)
            }
            #expect(IslandNotice.power(from: previous, to: r.battery) == nil)
            previous = r.battery
            samples.add(r, at: Double(index), enabled: [.battery])
        }
        #expect(samples[.watts].compactMap(\.value) == values)
        raw["external"] = 0
        var unplugged = Readings()
        unplugged.fillBattery(raw, sensors: nil, limit: target, health: nil, adapter: nil,
                              live: LivePower(battery: -1.91))
        #expect(unplugged.menuSupply == .onBattery)
        #expect(IslandNotice.power(from: previous, to: unplugged.battery) == .powerDisconnected(nil))
    }

    @Test func menuSupplyUsesOnlyAPresentConnectedBatteryAndAnActualLimit() {
        var r = Readings()
        r.battery.present = true
        r.battery.state = .drawingWhileConnected
        r.battery.plugged = true
        for limit in [80, 85, 90, 95] {
            r.battery.charge = .init(value: limit)
            r[.level] = Double(limit)
            #expect(r.menuSupply.symbol == "checkmark")
            r[.level] = Double(limit) - 0.1
            #expect(r.menuSupply == .limited && r.string(.level) == "\(limit)%")
            r[.level] = Double(limit) - 1
            #expect(r.menuSupply == .drawingWhileConnected)
            r[.level] = Double(limit) + 1
            #expect(r.menuSupply == .drawingWhileConnected)
        }
        r[.level] = 80
        for limit: Int? in [nil, 0, 85, 100] {
            r.battery.charge = .init(value: limit)
            #expect(r.menuSupply == r.battery.state)
        }
        r.battery.charge = .init(value: 80, error: "fixture")
        #expect(r.menuSupply == .drawingWhileConnected)
        r.battery.charge = .init(value: 80)
        r.battery.plugged = nil
        #expect(r.menuSupply == .drawingWhileConnected)
        r.battery.plugged = true
        r[.level] = nil
        #expect(r.menuSupply == .drawingWhileConnected)
        r.battery.charge = .init(value: 100)
        r[.level] = 100
        #expect(r.menuSupply.symbol == "bolt.fill")
        #expect(r.battery.state == .drawingWhileConnected)
        r[.level] = 99
        #expect(r.menuSupply == .drawingWhileConnected)
    }

    @Test func fullOnExternalPowerKeepsTheBoltUntilTwoDisplayedPointsAreLost() {
        var trend = MenuChargeTrend()
        var history = History()
        var time = 0.0
        func next(_ level: Double, _ watts: Double?, connected: Bool? = true,
                  charging: Bool = false, limit: Int? = 100) -> Readings {
            var r = Readings()
            var data: [String: NSNumber] = ["level": NSNumber(value: level),
                "charging": NSNumber(value: charging), "toFull": 12]
            if let connected { data["external"] = NSNumber(value: connected) }
            r.fillBattery(data, sensors: nil, limit: .init(value: limit), health: nil, adapter: nil,
                          live: LivePower(input: 76.1, load: 80.1, battery: watts, fromCurrent: watts))
            trend.apply(to: &r, charging: charging, at: time)
            history.add(r, at: time, enabled: [.battery])
            time += 1
            return r
        }
        let drawing = Supply.drawingWhileConnected
        #expect(next(99, -1.9).menuSupply == drawing)
        let full = next(100, -1.9)
        #expect(full.battery.state == drawing && full[.watts] == -1.9)
        #expect(full.menuSupply.symbol == "bolt.fill" && full.string(.supply) == Supply.charged.title)
        #expect(full.menuAccessibilityValue(.supply) == Supply.charged.title)
        #expect(full.supplyExplanation == L10n.text("Core.battery.charged"))
        #expect(full.string(.supply, mode: .compact) == Supply.charged.compact)
        let series = [0.0, -1.9, 4, -14, -9, -1, 0, -3.4, -8, -12, -4, -5, -9, -7, -11, -5]
        for (i, w) in series.enumerated() {
            let r = next(i < 4 ? 100 : 99, w, charging: i >= 3)
            #expect(r.menuSupply.symbol == "bolt.fill")
            #expect(r.string(.supply) == (i < 4 ? Supply.charged.title : Supply.powered.title))
            #expect(r.menuAccessibilityValue(.supply) == r.string(.supply))
            #expect(r.supplyExplanation == L10n.text(i < 4 ? "Core.battery.charged" : "Core.battery.afterFull"))
            #expect(r[.watts] == w && r.battery.minutesToFull == nil)
            #expect(IslandNotice.power(from: full.battery, to: r.battery) == nil)
        }
        #expect(Array(history[.watts].compactMap(\.value).suffix(series.count)) == series)
        #expect(next(98.6, nil).menuSupply.symbol == "bolt.fill")
        for _ in 0..<4 { #expect(next(98, -7, charging: true).menuSupply == drawing) }
        #expect(next(99, -2).menuSupply == drawing)
        #expect(next(99.5, -2, limit: nil).menuSupply.symbol == "bolt.fill")
        let unplugged = next(100, -2, connected: false)
        #expect(unplugged.menuSupply == .onBattery)
        #expect(IslandNotice.power(from: full.battery, to: unplugged.battery) == .powerDisconnected(nil))
        #expect(next(99, -2).menuSupply == drawing)
        _ = next(100, 0)
        #expect(next(99, -2, connected: nil).menuSupply == .unknown)
        #expect(next(99, -2).menuSupply == drawing)
        _ = next(100, 0)
        #expect(next(99, -2, limit: 95).menuSupply == drawing)
        #expect(next(95, -2, limit: 95).menuSupply == .limited)
        _ = next(100, 0)
        #expect(next(-1, -2).menuSupply != .charged)
        #expect(next(99, -2).menuSupply == drawing)
        _ = next(100, 0)
        time += 4
        #expect(next(99, -2).menuSupply == drawing)
        _ = next(100, 0)
        #expect(next(98, 2, charging: true).menuSupply == .charging)
        _ = next(100, 0)
        for _ in 0..<3 { #expect(next(98, -0.4, charging: true).menuSupply == drawing) }
        #expect(next(98, 2, charging: true).menuSupply == .charging)
        _ = next(100, 0)
        #expect(next(99, -1.9).menuSupply.symbol == "bolt.fill")
        _ = next(100, 0)
        #expect(next(98, 0).menuSupply != drawing)
        _ = next(100, 0)
        _ = next(99, -0.4, charging: true)
        for level in [98.0, 99, 98] {
            #expect(next(level, -0.4, charging: true).menuSupply == drawing)
        }
        _ = next(98, 0)
        #expect(next(98, -0.4, charging: true).menuSupply == drawing)
        #expect(next(99, 2.5, charging: true).menuSupply == .charging)
        #expect(next(99, -0.4, charging: true).menuSupply == .charging)
        var fresh = Readings()
        fresh.fillBattery(["external": 1, "charging": 0, "full": 1, "level": 99], sensors: nil,
                          limit: .init(value: 100), health: nil, adapter: nil)
        #expect(fresh.menuSupply == .powered)
        var capped = next(100, -1.9, limit: 95)
        capped.battery.charge = .init(value: 95, error: "settingsOnly")
        #expect(capped.menuSupply == drawing)
        #expect(capped.string(.supply) == drawing.title)
    }

    @Test func neverExplainPowerFromMixedOrStaleReadings() {
        let raw: [String: NSNumber] = ["external": 1, "charging": 1, "BatteryPower": -13091,
                                        "SystemPowerIn": 66430, "SystemLoad": 79521]
        for meters in [
            LivePower(input: 66.43, battery: -13.091, fromCurrent: -12.2),
            LivePower(load: 79.521, battery: -13.091, fromCurrent: -12.2),
            LivePower(input: 66.43, load: 79.521)
        ] {
            var sample = Readings()
            sample.fillBattery(raw, sensors: nil, limit: .init(), health: nil, adapter: nil, live: meters)
            #expect(sample.battery.inputWatts == 66.43 && sample.battery.loadWatts == 79.521)
            #expect(sample.battery.state == .drawingWhileConnected)
            #expect(!sample.battery.confirmedLoadDeficit)
            #expect(sample.battery.explanation(watts: sample[.watts]) == L10n.text("Core.battery.drawingWhileConnected"))
        }
    }

    @Test func liveBatteryChangesDirectionWithoutChangingAdapterOrSystemFlag() {
        let raw: [String: NSNumber] = ["level": 47, "plug": 1, "charging": 1, "toFull": 50, "BatteryPower": 575]
        var sample = Readings()
        let charging = LivePower(input: 83.83, load: 79.84, battery: 4.777, fromCurrent: 4.777)
        sample.fillBattery(raw, sensors: nil, limit: .init(), health: nil, adapter: nil, live: charging)
        #expect(sample.battery.state == .charging && sample.battery.minutesToFull == 50)
        #expect(sample[.watts] == 4.777)
        let draining = LivePower(input: 83.81, load: 73.89, battery: -2.368, fromCurrent: -2.37)
        sample.fillBattery(raw, sensors: nil, limit: .init(), health: nil, adapter: nil, live: draining)
        #expect(sample.battery.state == .drawingWhileConnected && sample.battery.minutesToFull == nil)
        #expect(sample[.watts] == -2.368)
        #expect(sample.battery.explanation(watts: sample[.watts]) == L10n.text("Core.battery.drawingWhileConnected"))
        let noSign = LivePower(input: 83.81, load: 84.01, battery: -14.1)
        sample.fillBattery(raw, sensors: nil, limit: .init(), health: nil, adapter: nil, live: noSign)
        #expect(sample.battery.state == .unknown && sample[.watts] == -14.1)
        let fallback = LivePower(input: .nan, load: .nan, battery: .infinity, fromCurrent: 7.2)
        sample.fillBattery(raw, sensors: nil, limit: .init(), health: nil, adapter: nil, live: fallback)
        #expect(sample.battery.state == .charging && sample[.watts] == 7.2)
    }

    private func hardwareModel() -> String? {
        var bytes = [UInt8](repeating: 0, count: 256)
        var length = bytes.count
        guard sysctlbyname("hw.model", &bytes, &length, nil, 0) == 0,
              (2...bytes.count).contains(length), bytes[length - 1] == 0 else { return nil }
        return String(bytes: bytes.prefix(length - 1), encoding: .ascii)
    }

    @Test func realMac() async throws {
        // Only a recognized guest model changes the expectation. Missing counters alone never do.
        let model = hardwareModel() ?? "unknown"
        let isVirtualMac = model.wholeMatch(of: /VirtualMac[0-9]+,[0-9]+/) != nil
        print("realMac hw.model=\(model) isVirtualMac=\(isVirtualMac)")
        let sampler = SystemSampler()
        let empty = await sampler.sample([])
        #expect(empty.values.isEmpty)
        let enabled = Set(PluginID.metrics)
        let first = await sampler.sample(enabled)
        #expect(first[.cpuLoad] == nil)
        try await Task.sleep(for: .milliseconds(1150))
        let observation = await sampler.sample(enabled)
        if let profile = observation.battery.contract {
            print("电源档位", profile.profile, profile.power,
                  "输入", observation.battery.inputWatts ?? .nan, "整机", observation.battery.loadWatts ?? .nan)
            #expect(observation.battery.plugged == true)
        }
        let second = await sampler.sample([.memory])
        #expect(second[.cpuLoad] == nil)
        #expect(second[.level] == nil)
        #expect(second.diskCapacity == nil)
        let cpu = try #require(observation[.cpuLoad])
        #expect((0...100).contains(cpu))
        #expect((observation[.memoryUsed] ?? 0) > 0)
        #expect((observation[.diskFree] ?? 0) > 0)
        #expect(observation[.upload] != nil)
        if isVirtualMac {
            for sample in [first, observation] {
                #expect(sample[.diskRead] == nil)
                #expect(sample[.diskWrite] == nil)
                #expect(sample.unavailable[.disk] == L10n.text("Core.sampler.diskIO"))
                #expect(sample.string(.diskRead) == "—")
                #expect(sample.string(.diskWrite) == "—")
                let capacity = try #require(sample.diskCapacity)
                let free = try #require(sample[.diskFree])
                #expect(capacity.isFinite && free > 0 && free <= capacity)
                #expect(sample[.diskUsed] == capacity - free)
            }
        } else {
            #expect(observation[.diskRead] != nil)
            #expect(observation[.diskWrite] != nil)
        }
        print("本机读数", PluginID.metrics.map { id in
            id.title + " " + id.manifest.fields.map { observation.string($0) }.joined(separator: " / ")
        }.joined(separator: "\n"))
    }
}
