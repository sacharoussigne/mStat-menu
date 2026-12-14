import Foundation
import MStatCore

/// Installs or removes the fan helper as a root LaunchDaemon (one administrator prompt).
enum HelperInstaller {
    static let installedBinary = "/Library/PrivilegedHelperTools/\(FanHelper.label)"
    static let plistPath = "/Library/LaunchDaemons/\(FanHelper.label).plist"

    static var bundledBinary: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LaunchServices/\(FanHelper.label)")
    }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: installedBinary) && FileManager.default.fileExists(atPath: plistPath)
    }

    struct Failure: LocalizedError {
        var errorDescription: String?
    }

    static func install() async throws {
        guard FileManager.default.fileExists(atPath: bundledBinary.path) else {
            throw Failure(errorDescription: "Service introuvable dans mStat.app (lance mStat depuis l'app compilée).")
        }
        let label = FanHelper.label
        let script = """
        set -e
        launchctl bootout system/\(label) 2>/dev/null || true
        mkdir -p /Library/PrivilegedHelperTools
        cp "$1" "\(installedBinary)"
        chown root:wheel "\(installedBinary)"
        chmod 755 "\(installedBinary)"
        cat > "\(plistPath)" <<'PLIST'
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>Label</key><string>\(label)</string>
          <key>Program</key><string>\(installedBinary)</string>
          <key>MachServices</key><dict><key>\(label)</key><true/></dict>
        </dict>
        </plist>
        PLIST
        chown root:wheel "\(plistPath)"
        chmod 644 "\(plistPath)"
        launchctl bootstrap system "\(plistPath)"
        """
        try await runAsAdmin(script, argument: bundledBinary.path,
                             prompt: "mStat installe un service système pour piloter les ventilateurs.")
    }

    static func uninstall() async throws {
        let script = """
        launchctl bootout system/\(FanHelper.label) 2>/dev/null || true
        rm -f "\(installedBinary)" "\(plistPath)"
        """
        try await runAsAdmin(script, argument: "", prompt: "mStat supprime son service de contrôle des ventilateurs.")
    }

    /// Runs a shell script as root through osascript (standard macOS administrator prompt).
    private static func runAsAdmin(_ script: String, argument: String, prompt: String) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("mstat-helper-\(UUID().uuidString).sh")
        try script.write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        func q(_ s: String) -> String { "quoted form of \"\(s.replacingOccurrences(of: "\"", with: "\\\""))\"" }
        let apple = "do shell script \"/bin/sh \" & \(q(file.path)) & \" \" & \(q(argument)) "
            + "with prompt \"\(prompt)\" with administrator privileges"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", apple]
        let errors = Pipe()
        process.standardError = errors
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { p in
                if p.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    let text = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    let cancelled = text.contains("-128")
                    continuation.resume(throwing: Failure(errorDescription: cancelled ? "Installation annulée." : text))
                }
            }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
    }
}
