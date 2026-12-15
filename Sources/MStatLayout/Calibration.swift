import Foundation

/// Target the user picks before a calibration: highest acceptable temperature under full load.
public enum CalibrationTarget: String, Codable, CaseIterable, Sendable {
    case silent, balanced, cool

    public var celsius: Double {
        switch self {
        case .silent: 85
        case .balanced: 80
        case .cool: 72
        }
    }

    public var title: String {
        switch self {
        case .silent: "Silencieux"
        case .balanced: "Équilibré"
        case .cool: "Frais"
        }
    }
}

public enum CalibrationLoad: String, Codable, CodingKeyRepresentable, Sendable {
    case cpu, gpu
}

/// Noise of the fan at one speed, in dB above the room reference.
public struct NoisePoint: Codable, Equatable, Sendable {
    public var rpm: Double
    public var decibels: Double
    public init(rpm: Double, decibels: Double) { self.rpm = rpm; self.decibels = decibels }
}

/// Temperature reached under a sustained load with the fan held at one speed.
public struct ThermalPoint: Codable, Equatable, Sendable {
    public var rpm: Double
    /// Steady average of the sensors of the load (CPU cores or GPU).
    public var celsius: Double
    /// Hottest sensor at the same time.
    public var maxCelsius: Double
    /// false when the run stopped before the temperature settled (safety limit reached).
    public var steady: Bool
    public init(rpm: Double, celsius: Double, maxCelsius: Double, steady: Bool) {
        self.rpm = rpm; self.celsius = celsius; self.maxCelsius = maxCelsius; self.steady = steady
    }
}

/// One complete calibration, kept in the history for wear tracking.
public struct CalibrationRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var model: String
    public var systemVersion: String
    /// A-weighted room level in dBFS (relative to the microphone, not a sound meter value).
    public var roomLevel: Double
    public var ambientCelsius: Double?
    public var fanMin: Double
    public var fanMax: Double
    public var noise: [NoisePoint]
    public var thermal: [CalibrationLoad: [ThermalPoint]]
    public var target: CalibrationTarget

    public init(id: UUID = UUID(), date: Date = Date(), model: String, systemVersion: String, roomLevel: Double,
                ambientCelsius: Double?, fanMin: Double, fanMax: Double, noise: [NoisePoint],
                thermal: [CalibrationLoad: [ThermalPoint]], target: CalibrationTarget) {
        self.id = id
        self.date = date
        self.model = model
        self.systemVersion = systemVersion
        self.roomLevel = roomLevel
        self.ambientCelsius = ambientCelsius
        self.fanMin = fanMin
        self.fanMax = fanMax
        self.noise = noise
        self.thermal = thermal
        self.target = target
    }
}

public enum CalibrationAnalysis {
    /// Below this many dB above the room, the fan is considered inaudible.
    public static let audibleThreshold = 3.0

    /// Highest measured speed still under the audible threshold (fan minimum if none).
    public static func inaudibleRPM(_ noise: [NoisePoint], fanMin: Double) -> Double {
        noise.filter { $0.decibels < audibleThreshold }.map(\.rpm).max() ?? fanMin
    }

    /// Noise at `rpm`, interpolated between measured speeds.
    public static func noise(at rpm: Double, in points: [NoisePoint]) -> Double? {
        interpolate(rpm, points.map { ($0.rpm, $0.decibels) })
    }

    /// Thermal points sorted by speed, forced monotonic (a faster fan never yields a hotter chip:
    /// measurement noise is flattened by carrying the lower temperature down to slower speeds).
    public static func monotonic(_ points: [ThermalPoint]) -> [ThermalPoint] {
        var sorted = points.sorted { $0.rpm < $1.rpm }
        guard sorted.count > 1 else { return sorted }
        for i in stride(from: sorted.count - 2, through: 0, by: -1) where sorted[i].celsius < sorted[i + 1].celsius {
            sorted[i].celsius = sorted[i + 1].celsius
        }
        return sorted
    }

    /// Lowest speed holding `target` under the load, interpolated; nil if even the fastest measured
    /// speed stays above it.
    public static func neededRPM(_ points: [ThermalPoint], target: Double) -> Double? {
        let pts = monotonic(points)
        guard let fastest = pts.last, fastest.celsius <= target else { return nil }
        if let slowest = pts.first, slowest.celsius <= target { return slowest.rpm }
        for (a, b) in zip(pts, pts.dropFirst()) where a.celsius > target && b.celsius <= target {
            let t = (a.celsius - target) / max(a.celsius - b.celsius, 0.001)
            return a.rpm + (b.rpm - a.rpm) * t
        }
        return fastest.rpm
    }

    /// Fan rule built from a calibration: quiet until close to the target, then the speed that holds it.
    public static func generateRule(_ record: CalibrationRecord) -> FanRule {
        let target = record.target.celsius
        let quiet = max(inaudibleRPM(record.noise, fanMin: record.fanMin), record.fanMin)
        let needs = record.thermal.values.map { neededRPM($0, target: target) }
        let needed: Double? = needs.contains { $0 == nil } ? nil : needs.compactMap { $0 }.max()
        let tiers: [FanTier]
        if let r = needed {
            let ramp = max(quiet, r * 0.85)
            tiers = [FanTier(target - 15, quiet), FanTier(target - 5, min(ramp, r)),
                     FanTier(target, max(r, quiet)), FanTier(target + 5, record.fanMax)]
        } else {
            // Even the maximum cannot hold the target: ramp early to the maximum.
            tiers = [FanTier(target - 15, quiet), FanTier(target - 5, record.fanMax)]
        }
        let source: SensorSource = record.thermal[.gpu] != nil ? .cpuMax : .cpuAverage
        let day = record.date.formatted(.dateTime.day().month(.abbreviated).year())
        return FanRule(name: "Étalonné · \(day)", source: source, tiers: dedup(tiers), smooth: true)
    }

    /// Thermal resistance proxy at one speed: how far above the room the chip settles.
    public static func temperatureRise(_ record: CalibrationRecord, load: CalibrationLoad, rpm: Double) -> Double? {
        guard let ambient = record.ambientCelsius, let pts = record.thermal[load],
              let t = interpolate(rpm, monotonic(pts).map { ($0.rpm, $0.celsius) }) else { return nil }
        return t - ambient
    }

    public enum WearLevel: String, Codable, Sendable {
        case good, watch, clean
    }

    public struct WearReport: Equatable, Sendable {
        /// Relative increase of the temperature rise versus the reference, e.g. 0.18 = +18 %.
        public var riseIncrease: Double
        /// Extra speed needed now to hold the reference temperature, e.g. 0.3 = +30 % rpm (nil if unknown).
        public var extraRPM: Double?
        public var level: WearLevel
    }

    /// Compares a calibration with a reference one (usually the first) at the same speed and load.
    public static func wear(current: CalibrationRecord, reference: CalibrationRecord,
                            load: CalibrationLoad = .cpu) -> WearReport? {
        guard let ref = reference.thermal[load], let cur = current.thermal[load] else { return nil }
        let speeds = Set(ref.map(\.rpm)).intersection(cur.map(\.rpm)).sorted()
        let rpm = speeds.last ?? min(ref.map(\.rpm).max() ?? 0, cur.map(\.rpm).max() ?? 0)
        guard let before = temperatureRise(reference, load: load, rpm: rpm),
              let now = temperatureRise(current, load: load, rpm: rpm), before > 0 else { return nil }
        let increase = (now - before) / before
        var extra: Double?
        let target = reference.target.celsius
        if let a = neededRPM(ref, target: target), let b = neededRPM(cur, target: target), a > 0 { extra = (b - a) / a }
        let level: WearLevel = increase >= 0.2 ? .clean : increase >= 0.1 ? .watch : .good
        return WearReport(riseIncrease: increase, extraRPM: extra, level: level)
    }

    // MARK: Helpers

    static func interpolate(_ x: Double, _ points: [(Double, Double)]) -> Double? {
        let pts = points.sorted { $0.0 < $1.0 }
        guard let first = pts.first, let last = pts.last else { return nil }
        if x <= first.0 { return first.1 }
        if x >= last.0 { return last.1 }
        for (a, b) in zip(pts, pts.dropFirst()) where x <= b.0 {
            let t = (x - a.0) / max(b.0 - a.0, 0.001)
            return a.1 + (b.1 - a.1) * t
        }
        return last.1
    }

    /// Tiers strictly increasing in temperature and never decreasing in speed.
    static func dedup(_ tiers: [FanTier]) -> [FanTier] {
        var out: [FanTier] = []
        for t in tiers.sorted(by: { $0.celsius < $1.celsius }) {
            if let last = out.last, t.celsius <= last.celsius { continue }
            out.append(FanTier(t.celsius, max(t.rpm, out.last?.rpm ?? 0)))
        }
        return out
    }
}

/// Detects when a temperature has settled: slope below a threshold over a time window.
public struct SteadyStateDetector: Sendable {
    public var window: TimeInterval
    /// °C per minute.
    public var maxSlope: Double
    private var samples: [(t: TimeInterval, c: Double)] = []

    public init(window: TimeInterval = 60, maxSlope: Double = 0.3) {
        self.window = window
        self.maxSlope = maxSlope
    }

    public mutating func add(time: TimeInterval, celsius: Double) {
        samples.append((time, celsius))
        samples.removeAll { $0.t < time - window * 1.5 }
    }

    /// Least-squares slope over the last `window` seconds, in °C per minute.
    public var slope: Double? {
        guard let last = samples.last else { return nil }
        let recent = samples.filter { $0.t >= last.t - window }
        guard recent.count >= 5, let first = recent.first, last.t - first.t >= window * 0.9 else { return nil }
        let n = Double(recent.count)
        let mt = recent.map(\.t).reduce(0, +) / n, mc = recent.map(\.c).reduce(0, +) / n
        let num = recent.reduce(0) { $0 + ($1.t - mt) * ($1.c - mc) }
        let den = recent.reduce(0) { $0 + ($1.t - mt) * ($1.t - mt) }
        guard den > 0 else { return nil }
        return num / den * 60
    }

    public var isSteady: Bool { slope.map { abs($0) < maxSlope } ?? false }

    /// Average of the last window, the value recorded once steady.
    public var settledValue: Double? {
        guard let last = samples.last else { return nil }
        let recent = samples.filter { $0.t >= last.t - window / 2 }.map(\.c)
        return recent.isEmpty ? nil : recent.reduce(0, +) / Double(recent.count)
    }

    public mutating func reset() { samples = [] }
}

/// Saved calibrations, oldest first.
public struct CalibrationHistory: Codable, Equatable, Sendable {
    public var records: [CalibrationRecord] = []
    public init(records: [CalibrationRecord] = []) { self.records = records }

    public var reference: CalibrationRecord? { records.first }
    public var latest: CalibrationRecord? { records.last }

    public static func load(from url: URL) -> CalibrationHistory {
        guard let data = try? Data(contentsOf: url) else { return CalibrationHistory() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(CalibrationHistory.self, from: data)) ?? CalibrationHistory()
    }

    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
