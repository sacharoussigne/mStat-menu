import Foundation

/// Manual fan control through the SMC (Apple Silicon). Needs root: used by the privileged helper only.
public final class FanControl {
    private let smc: SMC

    public init(smc: SMC) { self.smc = smc }

    public var fanCount: Int { Int(smc.readDouble("FNum") ?? 0) }

    public func limits(fan: Int) -> (min: Double, max: Double)? {
        guard let lo = smc.readDouble("F\(fan)Mn"), let hi = smc.readDouble("F\(fan)Mx"), hi > lo else { return nil }
        return (lo, hi)
    }

    /// Puts the fan in manual mode at `rpm`, clamped to its limits. Returns the rpm applied.
    @discardableResult
    public func setTarget(fan: Int, rpm: Double) -> Double? {
        guard fan >= 0, fan < fanCount, let range = limits(fan: fan), rpm.isFinite else { return nil }
        let target = min(max(rpm, range.min), range.max)
        // Apple Silicon only accepts manual mode while "Ftst" (force test) is set.
        if smc.read("Ftst") != nil, smc.readDouble("Ftst") != 1 {
            smc.write("Ftst", bytes: SMCEncoder.uint8(1))
        }
        if smc.readDouble("F\(fan)Md") != 1 {
            smc.write("F\(fan)Md", bytes: SMCEncoder.uint8(1))
        }
        guard smc.write("F\(fan)Tg", bytes: SMCEncoder.float(target)) else { return nil }
        return target
    }

    /// Hands the fan back to macOS.
    public func setAutomatic(fan: Int) {
        guard fan >= 0, fan < fanCount else { return }
        smc.write("F\(fan)Md", bytes: SMCEncoder.uint8(0))
    }

    /// Every fan automatic, test mode off.
    public func resetAll() {
        for fan in 0..<fanCount { setAutomatic(fan: fan) }
        if smc.read("Ftst") != nil { smc.write("Ftst", bytes: SMCEncoder.uint8(0)) }
    }

    public func isManual(fan: Int) -> Bool { smc.readDouble("F\(fan)Md") == 1 }
}
