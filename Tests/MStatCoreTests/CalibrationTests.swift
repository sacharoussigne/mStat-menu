import Foundation
import Testing
@testable import MStatLayout

@Suite struct CalibrationTests {
    private let noise = [NoisePoint(rpm: 2300, decibels: 0.5), NoisePoint(rpm: 3100, decibels: 2.4),
                         NoisePoint(rpm: 4000, decibels: 6), NoisePoint(rpm: 6500, decibels: 18)]
    private let thermal = [ThermalPoint(rpm: 6500, celsius: 66, maxCelsius: 74, steady: true),
                           ThermalPoint(rpm: 5000, celsius: 72, maxCelsius: 80, steady: true),
                           ThermalPoint(rpm: 3500, celsius: 84, maxCelsius: 92, steady: true),
                           ThermalPoint(rpm: 2300, celsius: 93, maxCelsius: 95, steady: false)]

    private func record(target: CalibrationTarget = .balanced, ambient: Double? = 24,
                        thermal t: [ThermalPoint]? = nil) -> CalibrationRecord {
        CalibrationRecord(model: "Mac16,1", systemVersion: "26.5", roomLevel: -62, ambientCelsius: ambient,
                          fanMin: 2317, fanMax: 6550, noise: noise, thermal: [.cpu: t ?? thermal], target: target)
    }

    @Test func inaudibleSpeed() {
        #expect(CalibrationAnalysis.inaudibleRPM(noise, fanMin: 2317) == 3100)
        #expect(CalibrationAnalysis.inaudibleRPM([NoisePoint(rpm: 2300, decibels: 5)], fanMin: 2317) == 2317)
        #expect(CalibrationAnalysis.noise(at: 3550, in: noise)! > 2.4)
    }

    @Test func neededSpeedInterpolated() throws {
        // 80 °C lies between 3500 rpm (84 °C) and 5000 rpm (72 °C): 1/3 of the way.
        let r = try #require(CalibrationAnalysis.neededRPM(thermal, target: 80))
        #expect(abs(r - 4000) < 1)
        #expect(CalibrationAnalysis.neededRPM(thermal, target: 95) == 2300)
        #expect(CalibrationAnalysis.neededRPM(thermal, target: 60) == nil)   // max not enough
    }

    @Test func monotonicFlattensNoise() {
        let noisy = [ThermalPoint(rpm: 3000, celsius: 80, maxCelsius: 0, steady: true),
                     ThermalPoint(rpm: 4000, celsius: 82, maxCelsius: 0, steady: true)]   // faster but hotter
        let m = CalibrationAnalysis.monotonic(noisy)
        #expect(m.map(\.celsius) == [82, 82])
    }

    @Test func generatedRule() {
        let rule = CalibrationAnalysis.generateRule(record())
        #expect(rule.smooth && rule.source == .cpuAverage)
        let tiers = rule.sortedTiers
        #expect(tiers.map(\.celsius) == [65, 75, 80, 85])
        #expect(tiers[0].rpm == 3100)                       // quiet start at the inaudible speed
        #expect(abs(tiers[2].rpm - 4000) < 1)               // holds 80 °C
        #expect(tiers[3].rpm == 6550)
        #expect(zip(tiers, tiers.dropFirst()).allSatisfy { $0.rpm <= $1.rpm })
        // Target out of reach: early ramp to the maximum.
        let hard = CalibrationAnalysis.generateRule(record(target: .cool, thermal: [
            ThermalPoint(rpm: 6500, celsius: 78, maxCelsius: 85, steady: true)]))
        #expect(hard.sortedTiers.last?.rpm == 6550 && hard.sortedTiers.count == 2)
    }

    @Test func wearDiagnosis() throws {
        let first = record(ambient: 24)
        // Two years later, same speeds, chip 25 % further above the room.
        let worn = record(ambient: 24, thermal: thermal.map {
            ThermalPoint(rpm: $0.rpm, celsius: 24 + ($0.celsius - 24) * 1.25, maxCelsius: $0.maxCelsius, steady: true)
        })
        let report = try #require(CalibrationAnalysis.wear(current: worn, reference: first))
        #expect(abs(report.riseIncrease - 0.25) < 0.001)
        #expect(report.level == .clean)
        #expect((report.extraRPM ?? 0) > 0)
        // Warmer room alone does not count as wear.
        let summer = record(ambient: 30, thermal: thermal.map {
            ThermalPoint(rpm: $0.rpm, celsius: $0.celsius + 6, maxCelsius: $0.maxCelsius, steady: true)
        })
        #expect(CalibrationAnalysis.wear(current: summer, reference: first)?.level == .good)
        #expect(CalibrationAnalysis.wear(current: first, reference: record(ambient: nil)) == nil)
    }

    @Test func steadyStateDetector() {
        var d = SteadyStateDetector(window: 60, maxSlope: 0.3)
        for t in stride(from: 0.0, through: 60, by: 1) { d.add(time: t, celsius: 60 + t * 0.2) }   // +12 °C/min
        #expect(!d.isSteady)
        d.reset()
        for t in stride(from: 0.0, through: 70, by: 1) {
            d.add(time: t, celsius: 80 + (t.truncatingRemainder(dividingBy: 2) == 0 ? 0.3 : -0.3))
        }
        #expect(d.isSteady)
        #expect(abs((d.settledValue ?? 0) - 80) < 0.2)
        var short = SteadyStateDetector(window: 60)
        short.add(time: 0, celsius: 50)
        #expect(!short.isSteady)   // not enough data
    }

    @Test func historyRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cal-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var r = record()
        r.date = Date(timeIntervalSince1970: 1_800_000_000)
        let history = CalibrationHistory(records: [r])
        try history.save(to: url)
        #expect(CalibrationHistory.load(from: url) == history)
        #expect(CalibrationHistory.load(from: url.appendingPathExtension("missing")).records.isEmpty)
    }
}
