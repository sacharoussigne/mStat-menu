import Testing
@testable import MStatCore

@Suite struct SMCDecoderTests {
    @Test func floatLittleEndian() {
        // 2767.5 as little-endian IEEE 754 float
        let bytes = withUnsafeBytes(of: Float(2767.5).bitPattern.littleEndian) { Array($0) }
        #expect(SMCDecoder.decode(type: "flt ", bytes: bytes) == 2767.5)
    }

    @Test func fixedPointTypes() {
        #expect(SMCDecoder.decode(type: "sp78", bytes: [0x2A, 0x80]) == 42.5)
        #expect(SMCDecoder.decode(type: "sp78", bytes: [0xFF, 0x00]) == -1)
        #expect(SMCDecoder.decode(type: "fpe2", bytes: [0x2B, 0x5C]) == 2775)
        #expect(SMCDecoder.decode(type: "ui8 ", bytes: [3]) == 3)
        #expect(SMCDecoder.decode(type: "ui16", bytes: [0x01, 0x00]) == 256)
        #expect(SMCDecoder.decode(type: "ui32", bytes: [0, 0, 0x0A, 0x78]) == 2680)
        #expect(SMCDecoder.decode(type: "hex_", bytes: [1]) == nil)
        #expect(SMCDecoder.decode(type: "flt ", bytes: [1, 2]) == nil)
    }

    @Test func fourCCRoundTrip() {
        #expect(fourCCString(fourCC("F0Ac")) == "F0Ac")
        #expect(fourCC("#KEY") == 0x234B_4559)
    }

    @Test func paramStructMatchesCLayout() {
        #expect(MemoryLayout<SMCParamStruct>.stride == 80)
    }
}

@Suite struct CPUMathTests {
    @Test func usageFromTickDelta() {
        let a = CoreTicks(user: 100, system: 50, idle: 850, nice: 0)
        let b = CoreTicks(user: 160, system: 70, idle: 1_000, nice: 10)
        let r = CPUMath.usage(from: a, to: b)
        // delta: user 60 + nice 10 = 70, system 20, idle 150, total 240
        #expect(abs(r.user - 70.0 / 240) < 1e-9)
        #expect(abs(r.system - 20.0 / 240) < 1e-9)
        #expect(abs(r.total - 90.0 / 240) < 1e-9)
    }

    @Test func noElapsedTicks() {
        let a = CoreTicks(user: 1, system: 1, idle: 1, nice: 0)
        #expect(CPUMath.usage(from: a, to: a).total == 0)
    }
}

@Suite struct MemoryMathTests {
    @Test func activityMonitorDefinition() {
        let pages = VMPageCounts(free: 100, active: 0, inactive: 0, speculative: 0, wired: 200,
                                 compressor: 50, internalPages: 400, external: 300, purgeable: 100)
        let m = MemoryMath.snapshot(pages: pages, pageSize: 16_384, total: 16_384 * 2_000)
        #expect(m.app == 300 * 16_384)
        #expect(m.wired == 200 * 16_384)
        #expect(m.compressed == 50 * 16_384)
        #expect(m.cached == 400 * 16_384)
        #expect(m.used == 550 * 16_384)
        #expect(abs(m.usedFraction - 0.275) < 1e-9)
    }
}

@Suite struct SensorTests {
    @Test func grouping() {
        #expect(SensorGroup.forSMCKey("Tp0A") == .cpuPerformance)
        #expect(SensorGroup.forSMCKey("Te05") == .cpuEfficiency)
        #expect(SensorGroup.forSMCKey("Tg0D") == .gpu)
        #expect(SensorGroup.forSMCKey("TH0x") == .ssd)
        #expect(SensorGroup.forSMCKey("TB1T") == .battery)
        #expect(SensorGroup.forSMCKey("TPD3") == .other)
    }

    @Test func fanFraction() {
        let f = FanInfo(id: 0, rpm: 4433.5, minRPM: 2317, maxRPM: 6550, targetRPM: 0, manualMode: false)
        #expect(abs(f.fraction - 0.5) < 1e-9)
    }
}

@Suite struct RedesignDataTests {
    @Test func memoryPressureFromAvailableLevel() {
        #expect(MemoryMath.pressure(fromAvailableLevel: 33) == 0.67)
        #expect(MemoryMath.pressure(fromAvailableLevel: 100) == 0)
        #expect(MemoryMath.pressure(fromAvailableLevel: -5) == 1)
    }

    @Test func clusterAverages() {
        var c = CPUSnapshot()
        c.efficiencyCores = 2
        c.performanceCores = 2
        c.perCore = [0.2, 0.4, 0.8, 1.0]
        #expect(abs(c.efficiencyUsage - 0.3) < 1e-9)
        #expect(abs(c.performanceUsage - 0.9) < 1e-9)
        #expect(c.isEfficiencyCore(1))
        #expect(!c.isEfficiencyCore(2))
        #expect(CPUSnapshot().performanceUsage == 0)
    }

    @Test func rateMath() {
        #expect(RateMath.rate(from: 1_000, to: 3_000, seconds: 2) == 1_000)
        #expect(RateMath.rate(from: 3_000, to: 1_000, seconds: 2) == 0)
        #expect(RateMath.rate(from: 0, to: 10, seconds: 0) == 0)
    }
}

@Suite struct NetworkTests {
    @Test func interfaceFilter() {
        #expect(NetworkMath.isCounted("en0"))
        #expect(NetworkMath.isCounted("en7"))
        for name in ["lo0", "utun3", "awdl0", "llw0", "bridge0", "ap1", "anpi0", "gif0", "stf0"] {
            #expect(!NetworkMath.isCounted(name), "\(name)")
        }
    }

    @Test func signalQuality() {
        #expect(NetworkMath.signalQuality(rssi: -50) == "Excellent")
        #expect(NetworkMath.signalQuality(rssi: -60) == "Bon")
        #expect(NetworkMath.signalQuality(rssi: -70) == "Moyen")
        #expect(NetworkMath.signalQuality(rssi: -85) == "Faible")
    }
}

@Suite struct SMCEncoderTests {
    @Test func floatRoundTrip() {
        let bytes = SMCEncoder.float(4500)
        #expect(bytes.count == 4)
        #expect(SMCDecoder.decode(type: "flt ", bytes: bytes) == 4500)
        #expect(SMCEncoder.uint8(1) == [1])
    }
}

@Suite struct ByteFormatAndFreeTests {
    @Test func frenchUnits() {
        #expect(ByteFormat.string(13_540_000_000, binary: false) == "13,54 Go")
        #expect(ByteFormat.string(4 * 1_073_741_824 + 96_636_764, binary: true) == "4,09 Go")
        #expect(ByteFormat.string(512, binary: true) == "512 o")
        #expect(ByteFormat.string(1_500_000, binary: false) == "1,50 Mo")
    }

    @Test func freeExcludesCache() {
        let pages = VMPageCounts(free: 0, active: 0, inactive: 0, speculative: 0, wired: 100,
                                 compressor: 100, internalPages: 200, external: 100, purgeable: 0)
        let m = MemoryMath.snapshot(pages: pages, pageSize: 1, total: 1000)
        #expect(m.used == 400 && m.cached == 100 && m.free == 500)
        #expect(m.used + m.cached + m.free == m.total)
    }
}

@Suite struct AirflowGroupTests {
    @Test func ambientKeysHaveTheirGroup() {
        #expect(SensorGroup.forSMCKey("TAOL") == .airflow)
        #expect(SensorGroup.forSMCKey("TaLR") == .airflow)
        #expect(SensorGroup.forSMCKey("TB0T") == .battery)
    }
}
