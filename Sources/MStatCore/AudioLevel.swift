import AVFoundation
import Foundation

/// A-weighting filter (IEC 61672) for any sample rate: the analog curve mapped with the bilinear
/// transform, gain normalized to 0 dB at 1 kHz. Weights levels the way the ear perceives fan noise.
public struct AWeightingFilter: Sendable {
    public let b: [Double]
    public let a: [Double]
    private var x: [Double]
    private var y: [Double]

    public init(sampleRate fs: Double) {
        let f = [20.598997, 107.65265, 737.86223, 12194.217]
        // Analog poles (rad/s): f1 ×2, f2, f3, f4 ×2; zeros: 4 at s = 0. Bilinear: z = (1 + sT/2) / (1 - sT/2).
        let t = 1 / fs
        func mapPole(_ hz: Double) -> Double {
            let w = 2 * Double.pi * hz
            return (1 - w * t / 2) / (1 + w * t / 2)
        }
        let poles = [mapPole(f[0]), mapPole(f[0]), mapPole(f[1]), mapPole(f[2]), mapPole(f[3]), mapPole(f[3])]
        // 4 zeros at s = 0 → z = 1; numerator degree 4 < 6: 2 zeros at infinity → z = -1.
        let zeros: [Double] = [1, 1, 1, 1, -1, -1]
        var bb = Self.poly(zeros), aa = Self.poly(poles)
        let gain = Self.magnitude(b: bb, a: aa, frequency: 1000, sampleRate: fs)
        bb = bb.map { $0 / gain }
        let a0 = aa[0]
        b = bb.map { $0 / a0 }
        aa = aa.map { $0 / a0 }
        a = aa
        x = Array(repeating: 0, count: b.count)
        y = Array(repeating: 0, count: a.count)
    }

    /// Coefficients of Π(1 - r·z⁻¹).
    static func poly(_ roots: [Double]) -> [Double] {
        var c: [Double] = [1]
        for r in roots {
            var next = Array(repeating: 0.0, count: c.count + 1)
            for i in c.indices {
                next[i] += c[i]
                next[i + 1] -= r * c[i]
            }
            c = next
        }
        return c
    }

    /// |H(e^jω)| at `frequency`.
    public static func magnitude(b: [Double], a: [Double], frequency: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * frequency / sampleRate
        func eval(_ c: [Double]) -> (Double, Double) {
            c.enumerated().reduce((0.0, 0.0)) { acc, e in
                (acc.0 + e.element * cos(-w * Double(e.offset)), acc.1 + e.element * sin(-w * Double(e.offset)))
            }
        }
        let n = eval(b), d = eval(a)
        return (n.0 * n.0 + n.1 * n.1).squareRoot() / max((d.0 * d.0 + d.1 * d.1).squareRoot(), 1e-300)
    }

    /// Response in dB at `frequency` (0 at 1 kHz by construction).
    public func responseDB(_ frequency: Double, sampleRate: Double) -> Double {
        20 * log10(Self.magnitude(b: b, a: a, frequency: frequency, sampleRate: sampleRate))
    }

    public mutating func process(_ sample: Double) -> Double {
        x.removeLast()
        x.insert(sample, at: 0)
        var out = 0.0
        for i in b.indices { out += b[i] * x[i] }
        for i in 1..<a.count { out -= a[i] * y[i - 1] }
        y.removeLast()
        y.insert(out, at: 0)
        return out
    }
}

public enum AudioLevel {
    /// RMS level of samples in dB relative to full scale.
    public static func dbfs<C: Collection>(_ samples: C) -> Double where C.Element == Double {
        guard !samples.isEmpty else { return -160 }
        let rms = (samples.reduce(0) { $0 + $1 * $1 } / Double(samples.count)).squareRoot()
        return 20 * log10(max(rms, 1e-8))
    }

    public static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

/// Microphone level meter: A-weighted dBFS per ~100 ms block. Levels are relative to the
/// microphone (a Mac microphone is not a calibrated sound meter); nothing is recorded or stored.
public final class AudioLevelMeter: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var blocks: [Double] = []
    private var filter: AWeightingFilter?
    public private(set) var isRunning = false
    /// Latest block level, for live display.
    public private(set) var latest: Double?

    public init() {}

    public static func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    public static var hasPermission: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }

    public func start() throws {
        guard !isRunning else { return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { throw NSError(domain: "mStat", code: 1, userInfo: [NSLocalizedDescriptionKey: "Aucun micro disponible."]) }
        filter = AWeightingFilter(sampleRate: format.sampleRate)
        let blockSize = AVAudioFrameCount(format.sampleRate / 10)
        input.installTap(onBus: 0, bufferSize: blockSize, format: format) { [weak self] buffer, _ in
            self?.handle(buffer)
        }
        engine.prepare()
        try engine.start()
        isRunning = true
    }

    public func stop() {
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
    }

    private func handle(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData?[0] else { return }
        let n = Int(buffer.frameLength)
        lock.lock()
        var f = filter ?? AWeightingFilter(sampleRate: buffer.format.sampleRate)
        lock.unlock()
        var weighted = [Double]()
        weighted.reserveCapacity(n)
        for i in 0..<n { weighted.append(f.process(Double(data[i]))) }
        let level = AudioLevel.dbfs(weighted)
        lock.lock()
        filter = f
        blocks.append(level)
        if blocks.count > 6000 { blocks.removeFirst(blocks.count - 6000) }
        latest = level
        lock.unlock()
    }

    /// Clears collected blocks (start of a measurement window).
    public func resetWindow() {
        lock.lock(); blocks = []; lock.unlock()
    }

    /// Median level of the blocks collected since `resetWindow()` (robust to short noises).
    public var windowMedian: Double? {
        lock.lock(); defer { lock.unlock() }
        return AudioLevel.median(blocks)
    }

    deinit { stop() }
}
