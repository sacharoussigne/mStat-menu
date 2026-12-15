import Foundation
import Testing
@testable import MStatCore

@Suite struct AudioLevelTests {
    @Test func aWeightingCurve() {
        for fs in [44_100.0, 48_000.0] {
            let f = AWeightingFilter(sampleRate: fs)
            #expect(abs(f.responseDB(1000, sampleRate: fs)) < 0.01)
            #expect(abs(f.responseDB(100, sampleRate: fs) - (-19.1)) < 0.5)
            #expect(abs(f.responseDB(10_000, sampleRate: fs) - (-2.5)) < 1.5)   // bilinear warping near Nyquist
        }
    }

    @Test func sineLevelAndFiltering() {
        let fs = 48_000.0
        let sine = (0..<48_000).map { 0.5 * sin(2 * Double.pi * 1000 * Double($0) / fs) }
        #expect(abs(AudioLevel.dbfs(sine) - (-9.03)) < 0.05)       // 0.5 amplitude sine = -9.03 dBFS
        var f = AWeightingFilter(sampleRate: fs)
        let filtered = sine.map { f.process($0) }
        #expect(abs(AudioLevel.dbfs(filtered.dropFirst(4800)) - (-9.03)) < 0.2)   // 1 kHz passes unchanged
        var low = AWeightingFilter(sampleRate: fs)
        let hum = (0..<48_000).map { 0.5 * sin(2 * Double.pi * 100 * Double($0) / fs) }.map { low.process($0) }
        #expect(AudioLevel.dbfs(hum.dropFirst(4800)) < -25)          // 100 Hz strongly attenuated
    }

    @Test func medianIgnoresShortNoises() {
        #expect(AudioLevel.median([-60, -61, -59, -20, -60]) == -60)
        #expect(AudioLevel.median([]) == nil)
        #expect(AudioLevel.median([1, 3]) == 2)
    }
}
