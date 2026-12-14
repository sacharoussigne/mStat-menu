import Foundation
import MStatCore
import Security

/// Privileged fan helper: a root LaunchDaemon started on demand by launchd through its Mach service.
/// It only obeys mStat (code signing check) and always falls back to macOS automatic control:
/// at start, when mStat disconnects, and when mStat stops sending commands (watchdog).
final class Helper: NSObject, NSXPCListenerDelegate, FanHelperProtocol {
    private let control: FanControl?
    private let queue = DispatchQueue(label: "mstat.helper")
    private var targets: [Int: Double] = [:]
    private var lastCommand = Date()
    private var lastAssert = Date.distantPast
    private var connections = 0
    private var idleSince = Date()
    private var timer: DispatchSourceTimer?
    let clientRequirement: String

    override init() {
        control = SMC().map(FanControl.init)
        clientRequirement = Helper.makeClientRequirement()
        super.init()
        control?.resetAll()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    /// Accept only the mStat app signed with the same certificate as this helper.
    /// Ad-hoc builds (no certificate) fall back to the bundle identifier.
    private static func makeClientRequirement() -> String {
        let identifier = #"identifier "io.github.sacharoussigne.mstat""#
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let certs = (info as? [String: Any])?[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let leaf = certs.first else {
            NSLog("mstat-fan-helper: unsigned build, accepting clients by identifier only")
            return identifier
        }
        let der = SecCertificateCopyData(leaf) as Data
        let sha1 = Insecure.SHA1Digest.hex(der)
        return #"\#(identifier) and certificate leaf = H"\#(sha1)""#
    }

    private func tick() {
        let now = Date()
        if !targets.isEmpty {
            if now.timeIntervalSince(lastCommand) > FanHelper.watchdogSeconds {
                NSLog("mstat-fan-helper: no command for %.0f s, back to automatic", FanHelper.watchdogSeconds)
                resetAllLocked()
            } else if now.timeIntervalSince(lastAssert) >= 3 {
                // macOS thermal management may take the fans back: re-apply the targets.
                for (fan, rpm) in targets { control?.setTarget(fan: fan, rpm: rpm) }
                lastAssert = now
            }
        }
        // Nothing to hold and nobody connected for a minute: exit, launchd restarts on demand.
        if targets.isEmpty, connections == 0, now.timeIntervalSince(idleSince) > 60 { exit(0) }
    }

    private func resetAllLocked() {
        control?.resetAll()
        targets = [:]
        idleSince = Date()
    }

    // MARK: NSXPCListenerDelegate

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.setCodeSigningRequirement(clientRequirement)
        connection.exportedInterface = NSXPCInterface(with: FanHelperProtocol.self)
        connection.exportedObject = self
        connection.invalidationHandler = { [weak self] in
            guard let self else { return }
            self.queue.async {
                self.connections -= 1
                if self.connections <= 0 { self.resetAllLocked() }
            }
        }
        queue.async { self.connections += 1 }
        connection.resume()
        return true
    }

    // MARK: FanHelperProtocol

    func version(reply: @escaping (String) -> Void) {
        reply(FanHelper.version)
    }

    func setFan(_ index: Int, rpm: Double, reply: @escaping (Bool) -> Void) {
        queue.async {
            self.lastCommand = Date()
            guard let applied = self.control?.setTarget(fan: index, rpm: rpm) else { return reply(false) }
            self.targets[index] = applied
            self.lastAssert = Date()
            reply(true)
        }
    }

    func setAutomatic(_ index: Int, reply: @escaping (Bool) -> Void) {
        queue.async {
            self.lastCommand = Date()
            self.control?.setAutomatic(fan: index)
            self.targets[index] = nil
            if self.targets.isEmpty {
                self.control?.resetAll()
                self.idleSince = Date()
            }
            reply(true)
        }
    }

    func resetAll(reply: @escaping (Bool) -> Void) {
        queue.async {
            self.lastCommand = Date()
            self.resetAllLocked()
            reply(true)
        }
    }
}

import CryptoKit

extension Insecure.SHA1Digest {
    static func hex(_ data: Data) -> String {
        Insecure.SHA1.hash(data: data).map { String(format: "%02X", $0) }.joined()
    }
}

let helper = Helper()
let listener = NSXPCListener(machServiceName: FanHelper.label)
listener.delegate = helper
listener.resume()
dispatchMain()
