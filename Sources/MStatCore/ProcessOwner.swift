import Darwin
import Foundation

/// Attributes processes to the application they belong to, so "Safari" is listed rather than
/// "com.apple.WebKit.WebContent" or "GitKraken Helper (Renderer)".
public final class ProcessOwnerResolver {
    public struct Owner: Equatable, Sendable {
        /// Display name: application name, or process name when it belongs to no application.
        public var name: String
        /// Outermost .app bundle, nil for plain processes (daemons, command line tools).
        public var appPath: String?
    }

    private var cache: [Int32: (processName: String, owner: Owner)] = [:]

    /// `responsibility_get_pid_responsible_for_pid`: the process macOS holds responsible for `pid`
    /// (the app behind an XPC service). Private, looked up at runtime.
    private typealias ResponsibleFn = @convention(c) (Int32) -> Int32
    private static let responsible: ResponsibleFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else {
            return nil
        }
        return unsafeBitCast(sym, to: ResponsibleFn.self)
    }()

    public init() {}

    public func owner(pid: Int32, processName: String) -> Owner {
        if let cached = cache[pid], cached.processName == processName { return cached.owner }
        let owner = resolve(pid: pid, processName: processName)
        cache[pid] = (processName, owner)
        return owner
    }

    /// Drops cached pids that no longer exist.
    public func prune(keeping pids: Set<Int32>) {
        cache = cache.filter { pids.contains($0.key) }
    }

    private func resolve(pid: Int32, processName: String) -> Owner {
        guard let path = Self.executablePath(pid) else { return Owner(name: processName, appPath: nil) }
        if let app = Self.outermostApp(path) {
            return Owner(name: Self.appName(app), appPath: app)
        }
        // XPC services and framework helpers (e.g. WebKit content processes) count for the app using them.
        // Plain command line tools keep their own name, even when started from Terminal.
        if Self.isServiceOrHelper(path), let fn = Self.responsible {
            let owner = fn(pid)
            if owner > 0, owner != pid, let ownerPath = Self.executablePath(owner), let app = Self.outermostApp(ownerPath) {
                return Owner(name: Self.appName(app), appPath: app)
            }
        }
        return Owner(name: Self.readableName(processName, path: path), appPath: nil)
    }

    /// Some tools install their binary under a version number (".../claude/versions/2.1.346"):
    /// use the first meaningful folder name instead.
    public static func readableName(_ processName: String, path: String) -> String {
        func isVersion(_ s: String) -> Bool {
            !s.isEmpty && s.allSatisfy { $0.isNumber || $0 == "." || $0 == "-" }
        }
        guard isVersion(processName) else { return processName }
        let generic: Set<String> = ["versions", "version", "bin", "libexec", "current", "latest", "lib", "share"]
        for component in path.split(separator: "/").reversed().dropFirst().map(String.init)
        where !isVersion(component) && !generic.contains(component.lowercased()) && !component.hasPrefix(".") {
            return component
        }
        return processName
    }

    static func executablePath(_ pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    /// "/Applications/A.app/Contents/Frameworks/A Helper.app/Contents/MacOS/x" → "/Applications/A.app".
    public static func outermostApp(_ path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    public static func isServiceOrHelper(_ path: String) -> Bool {
        path.contains(".xpc/") || path.contains(".framework/") || path.contains(".appex/")
    }

    static func appName(_ appPath: String) -> String {
        let display = FileManager.default.displayName(atPath: appPath)
        return display.hasSuffix(".app") ? String(display.dropLast(4)) : display
    }
}

public enum ProcessAggregator {
    /// One entry per application (or per process name for plain processes), usage summed.
    public static func byOwner(_ processes: [ProcessUsage]) -> [ProcessUsage] {
        var groups: [String: ProcessUsage] = [:]
        var order: [String] = []
        for p in processes {
            let key = p.appPath ?? "name:\(p.name)"
            if var g = groups[key] {
                g.cpu += p.cpu
                g.memory += p.memory
                g.diskRead += p.diskRead
                g.diskWrite += p.diskWrite
                g.count += p.count
                groups[key] = g
            } else {
                groups[key] = p
                order.append(key)
            }
        }
        return order.compactMap { groups[$0] }
    }
}
