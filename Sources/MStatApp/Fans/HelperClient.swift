import Foundation
import MStatCore

/// XPC connection to the privileged fan helper.
@MainActor
final class FanHelperClient {
    private var connection: NSXPCConnection?

    private func makeConnection() -> NSXPCConnection {
        if let connection { return connection }
        let c = NSXPCConnection(machServiceName: FanHelper.label, options: .privileged)
        c.remoteObjectInterface = NSXPCInterface(with: FanHelperProtocol.self)
        let drop: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in self?.connection = nil }
        }
        c.invalidationHandler = drop
        c.interruptionHandler = drop
        c.resume()
        connection = c
        return c
    }

    /// Calls the helper; `fallback` is returned if it is unreachable or rejects us.
    private func call<T: Sendable>(_ fallback: T, timeout: TimeInterval = 3,
                                   _ body: @escaping (FanHelperProtocol, @escaping (T) -> Void) -> Void) async -> T {
        let c = makeConnection()
        return await withCheckedContinuation { continuation in
            let once = Once()
            let finish: (T) -> Void = { value in if once.claim() { continuation.resume(returning: value) } }
            guard let proxy = c.remoteObjectProxyWithErrorHandler({ _ in finish(fallback) }) as? FanHelperProtocol else {
                return finish(fallback)
            }
            body(proxy, finish)
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { finish(fallback) }
        }
    }

    func version() async -> String? {
        await call(String?.none) { proxy, done in proxy.version { done($0) } }
    }

    func setFan(_ index: Int, rpm: Double) async -> Bool {
        await call(false) { proxy, done in proxy.setFan(index, rpm: rpm) { done($0) } }
    }

    func setAutomatic(_ index: Int) async -> Bool {
        await call(false) { proxy, done in proxy.setAutomatic(index) { done($0) } }
    }

    func resetAll() async -> Bool {
        await call(false) { proxy, done in proxy.resetAll { done($0) } }
    }

    /// Blocking reset for app termination (the helper's watchdog is the backup).
    func resetAllSynchronously() {
        guard let proxy = makeConnection().synchronousRemoteObjectProxyWithErrorHandler({ _ in }) as? FanHelperProtocol
        else { return }
        proxy.resetAll { _ in }
    }

    func disconnect() {
        connection?.invalidate()
        connection = nil
    }
}

/// Thread-safe "first caller wins" flag.
private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}
