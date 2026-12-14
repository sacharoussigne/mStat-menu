import Foundation
import Testing
@testable import MStatLayout

@Suite struct FanRulesTests {
    private let steps = FanRule(name: "s", source: .group("cpuPerformance"),
                                tiers: [FanTier(60, 3000), FanTier(70, 4500), FanTier(80, 6000)])

    @Test func stepsWithHysteresis() {
        let e = FanEvaluator()
        #expect(e.demand(steps, celsius: 55, hysteresis: 3) == nil)
        #expect(e.demand(steps, celsius: 61, hysteresis: 3) == 3000)
        #expect(e.demand(steps, celsius: 72, hysteresis: 3) == 4500)
        #expect(e.demand(steps, celsius: 68, hysteresis: 3) == 4500)   // within hysteresis: keeps the tier
        #expect(e.demand(steps, celsius: 66, hysteresis: 3) == 3000)   // clearly below 70
        #expect(e.demand(steps, celsius: 58, hysteresis: 3) == 3000)   // within hysteresis of 60
        #expect(e.demand(steps, celsius: 56, hysteresis: 3) == nil)
        #expect(e.demand(steps, celsius: 85, hysteresis: 3) == 6000)   // jumps up directly
    }

    @Test func smoothInterpolates() {
        var rule = steps
        rule.smooth = true
        let e = FanEvaluator()
        #expect(e.demand(rule, celsius: 59, hysteresis: 3) == nil)
        #expect(e.demand(rule, celsius: 65, hysteresis: 3) == 3750)
        #expect(e.demand(rule, celsius: 90, hysteresis: 3) == 6000)
        #expect(e.demand(rule, celsius: 58, hysteresis: 3) == 3000)   // still active inside hysteresis
        #expect(e.demand(rule, celsius: 56, hysteresis: 3) == nil)
    }

    @Test func mostDemandingRuleWins() {
        // "A > 80 OR B > 50" written as two rules.
        let a = FanRule(name: "A", source: .key("TA"), tiers: [FanTier(80, 4000)])
        let b = FanRule(name: "B", source: .key("TB"), tiers: [FanTier(50, 5000)])
        let settings = FanSettings(enabled: true, rules: [a, b])
        let temps: [SensorSource: Double] = [.key("TA"): 85, .key("TB"): 40]
        let d = FanEvaluator().decide(fan: 0, settings: settings, temperature: { temps[$0] }, cpuMax: 70, fanMax: 6500)
        #expect(d == .init(rpm: 4000, ruleID: a.id, emergency: false))
        let both: [SensorSource: Double] = [.key("TA"): 85, .key("TB"): 55]
        let d2 = FanEvaluator().decide(fan: 0, settings: settings, temperature: { both[$0] }, cpuMax: 70, fanMax: 6500)
        #expect(d2.rpm == 5000 && d2.ruleID == b.id)
    }

    @Test func emergencyAndMissingSensors() {
        let settings = FanSettings(enabled: true, rules: [steps])
        let e = FanEvaluator()
        #expect(e.decide(fan: 0, settings: settings, temperature: { _ in 50 }, cpuMax: 96, fanMax: 6550)
            == .init(rpm: 6550, ruleID: nil, emergency: true))
        #expect(e.decide(fan: 0, settings: settings, temperature: { _ in nil }, cpuMax: 60, fanMax: 6550).rpm == nil)
        var disabled = settings
        disabled.rules[0].enabled = false
        #expect(e.decide(fan: 0, settings: disabled, temperature: { _ in 90 }, cpuMax: 60, fanMax: 6550).rpm == nil)
        var otherFan = settings
        otherFan.rules[0].fan = 1
        #expect(e.decide(fan: 0, settings: otherFan, temperature: { _ in 90 }, cpuMax: 60, fanMax: 6550).rpm == nil)
    }

    @Test func neverBelowMacOS() {
        var a = FanArbiter()
        // macOS runs at 4000, rule wants 3000: stays automatic.
        #expect(a.update(demand: 3000, actualRPM: 4000, emergency: false) == .automatic)
        // Rule wants more: take over, floor = 2500.
        #expect(a.update(demand: 4500, actualRPM: 2500, emergency: false) == .manual(4500))
        // Demand drops under the floor while holding: floor wins.
        #expect(a.update(demand: 2000, actualRPM: 4500, emergency: false) == .manual(2500))
        // No demand: back to macOS.
        #expect(a.update(demand: nil, actualRPM: 2500, emergency: false) == .automatic)
        // Small gain is not worth taking over.
        #expect(a.update(demand: 2600, actualRPM: 2500, emergency: false) == .automatic)
        #expect(a.update(demand: 6550, actualRPM: 6500, emergency: true) == .manual(6550))
    }

    @Test func settingsRoundTrip() throws {
        var s = FanSettings(enabled: true, rules: FanRule.presets(maxRPM: 6550).map(\.rule))
        s.rules[0].source = .key("Tp0A")
        let back = FanSettings.load(try #require(s.encoded()))
        #expect(back == s)
        #expect(FanSettings.load(Data("{".utf8)) == FanSettings())
    }
}

@Suite struct GlobalSourceTests {
    @Test func globalSourcesPersistAndEvaluate() throws {
        let rule = FanRule(name: "CPU", source: .cpuAverage, tiers: [FanTier(70, 4000)])
        let s = FanSettings(enabled: true, rules: [rule, FanRule(name: "GPU", source: .gpuAverage, tiers: [FanTier(60, 5000)])])
        #expect(FanSettings.load(try #require(s.encoded())) == s)
        let temps: [SensorSource: Double] = [.cpuAverage: 72, .gpuAverage: 55]
        let d = FanEvaluator().decide(fan: 0, settings: s, temperature: { temps[$0] }, cpuMax: 80, fanMax: 6550)
        #expect(d.rpm == 4000 && d.ruleID == rule.id)
    }
}

@Suite struct NumberInputTests {
    @Test func parsesTypedValues() {
        #expect(NumberInput.parse("4 500", range: 2317...6550, step: 10) == 4500)
        #expect(NumberInput.parse("4500 tr/min", range: 2317...6550, step: 10) == 4500)
        #expect(NumberInput.parse("4504", range: 2317...6550, step: 10) == 4500)
        #expect(NumberInput.parse("9000", range: 2317...6550, step: 10) == 6550)   // clamped
        #expect(NumberInput.parse("72,6", range: 30...105) == 73)
        #expect(NumberInput.parse("10", range: 30...105) == 30)
        #expect(NumberInput.parse("abc", range: 30...105) == nil)
        #expect(NumberInput.parse("", range: 30...105) == nil)
    }
}

@Suite struct MacOSFloorOptionTests {
    @Test func floorCanBeDisabled() {
        var a = FanArbiter()
        // macOS runs at 4000, rule wants 3000: applied anyway when the floor is off.
        #expect(a.update(demand: 3000, actualRPM: 4000, emergency: false, respectFloor: false) == .manual(3000))
        // Below the first tier macOS still takes over.
        #expect(a.update(demand: nil, actualRPM: 3000, emergency: false, respectFloor: false) == .automatic)
    }

    @Test func defaultKeepsFloorAndOldSettingsDecode() throws {
        #expect(FanSettings().keepsMacOSFloor)
        let old = #"{"enabled":true,"rules":[],"hysteresis":3,"emergencyCelsius":95}"#
        #expect(FanSettings.load(Data(old.utf8)).keepsMacOSFloor)
        var s = FanSettings()
        s.respectMacOSFloor = false
        #expect(!FanSettings.load(try #require(s.encoded())).keepsMacOSFloor)
    }
}
