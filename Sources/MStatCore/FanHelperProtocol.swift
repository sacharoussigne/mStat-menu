import Foundation

/// XPC interface of the privileged fan helper (LaunchDaemon running as root).
@objc public protocol FanHelperProtocol {
    /// Helper build version, compared with the one bundled in the app.
    func version(reply: @escaping (String) -> Void)
    /// Manual mode at `rpm` (clamped by the helper). Also the watchdog heartbeat.
    func setFan(_ index: Int, rpm: Double, reply: @escaping (Bool) -> Void)
    func setAutomatic(_ index: Int, reply: @escaping (Bool) -> Void)
    func resetAll(reply: @escaping (Bool) -> Void)
}

public enum FanHelper {
    public static let label = "io.github.sacharoussigne.mstat.helper"
    /// Bump when the helper's behavior or protocol changes: installed helpers older than this are updated.
    public static let version = "1"
    /// Without a command for this long, the helper gives the fans back to macOS.
    public static let watchdogSeconds: TimeInterval = 10
}
