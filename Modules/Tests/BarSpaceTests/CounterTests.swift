import Testing
import BarSpaceCore

@Suite("状态计数与真机读数")
struct SamplingTests {
    @Test func differential() {
        var counter = CounterSampler()
        #expect(counter.update(["en0": .init(10, 30)], at: 1) == nil)
        #expect(counter.update(["en0": .init(30, 60)], at: 3) == .init(10, 15))
        #expect(counter.update(["en0": .init(100, 160)], at: 500) == nil)
        #expect(counter.update(["en0": .init(1, 1), "en2": .init(200, 100)], at: 501) == nil)
        #expect(counter.update(["en2": .init(220, 160)], at: 502) == .init(20, 60))
        #expect(counter.update([:], at: 503) == .init())
        #expect(counter.total == .init(40, 90))
    }

    @Test func disablingAndSuspendingHaveDifferentEffectsOnTotals() {
        var counter = CounterSampler()
        _ = counter.update(["en0": .init(8, 21)], at: 1)
        _ = counter.update(["en0": .init(28, 51)], at: 2)
        #expect(counter.total == .init(20, 30))
        counter.resetBaseline()
        let firstAwake = counter.update(["en0": .init(1000, 5010)], at: 3)
        #expect(firstAwake == nil && counter.total == .init(20, 30))
        _ = counter.update(["en0": .init(1012, 5019)], at: 4)
        #expect(counter.total == .init(32, 39))
        counter.endSession()
        let afterRestart = counter.update(["en0": .init(2112, 9312)], at: 5)
        #expect(afterRestart == nil && counter.total == .init(0, 0))
        let second = counter.update(["en0": .init(2113, 9356)], at: 6)
        #expect(second == .init(1, 44) && counter.total == .init(1, 44))
    }

    @Test func cpu() throws {
        var meter = CPUSampler()
        #expect(meter.update(.init(user: 25, system: 10, idle: 35, nice: 0)) == nil)
        let next = meter.update(.init(user: 55, system: 30, idle: 84, nice: 1))
        let load = try #require(next)
        #expect(load.user == 31)
        #expect(load.system == 20)
        #expect(load.used == 51)
        #expect(load.idle == 49)
    }
}
