import AppKit
import MStatCore

/// Checks the GitHub releases of mStat and installs signed updates on demand.
/// Same flow as Valkyrie: `latest.json` from the latest release, checked shortly after launch
/// and then periodically; the user decides when to install.
@MainActor
final class Updater: ObservableObject {
    enum State: Equatable {
        case idle
        case checking
        case upToDate(Date)
        case available(UpdateManifest)
        case downloading(Double)
        case installing
        case failed(String)
    }

    static let releasesPage = URL(string: "https://github.com/sacharoussigne/mStat-menu/releases")!
    private static let defaultFeed = URL(string:
        "https://github.com/sacharoussigne/mStat-menu/releases/latest/download/latest.json")!
    static let autoCheckKey = "updates.autoCheck"

    @Published private(set) var state: State = .idle
    /// Last update found, kept while downloading or after a failed install.
    @Published private(set) var available: UpdateManifest?
    private var timer: Timer?

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    /// `defaults write io.github.sacharoussigne.mstat updateURL <url>` points to another feed (testing).
    private var feed: URL {
        UserDefaults.standard.string(forKey: "updateURL").flatMap(URL.init(string:)) ?? Self.defaultFeed
    }

    var autoCheck: Bool {
        get { UserDefaults.standard.object(forKey: Self.autoCheckKey) as? Bool ?? true }
        set {
            objectWillChange.send()
            UserDefaults.standard.set(newValue, forKey: Self.autoCheckKey)
        }
    }

    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, self.autoCheck else { return }
            Task { await self.check(userInitiated: false) }
        }
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.autoCheck else { return }
                Task { await self.check(userInitiated: false) }
            }
        }
        t.tolerance = 600
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private var session: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        return URLSession(configuration: config)
    }

    /// Background checks stay silent on errors (offline, no release yet); manual ones report them.
    func check(userInitiated: Bool) async {
        switch state {
        case .checking, .downloading, .installing: return
        default: break
        }
        let previous = state
        if userInitiated { state = .checking }
        do {
            let (data, response) = try await session.data(from: feed)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw UpdateError.badManifest
            }
            let manifest = try UpdateVerifier.decodeManifest(data)
            if UpdateVerifier.isNewer(manifest.version, than: currentVersion) {
                try UpdateVerifier.checkSystem(manifest)
                available = manifest
                state = .available(manifest)
                // End-to-end test hook: only with a test feed (updateURL) and -autoInstallUpdate YES.
                if UserDefaults.standard.string(forKey: "updateURL") != nil,
                   UserDefaults.standard.bool(forKey: "autoInstallUpdate") {
                    await install()
                }
            } else {
                available = nil
                state = .upToDate(Date())
            }
        } catch {
            state = userInitiated ? .failed(Self.message(error)) : previous
        }
    }

    func install() async {
        guard let manifest = available else { return }
        do {
            let target = Bundle.main.bundleURL
            try Self.checkWritable(target)
            state = .downloading(0)
            let archive = try await download(manifest.url)
            try UpdateVerifier.verify(archive, manifest: manifest)
            state = .installing
            let newApp = try Self.extract(archive, expectedVersion: manifest.version)
            // Notes for the "What's new" window shown by the new version (works offline).
            UserDefaults.standard.set(["version": manifest.version, "notes": manifest.notes],
                                      forKey: WhatsNewController.pendingKey)
            try Self.relaunch(replacing: target, with: newApp)
        } catch {
            state = .failed(Self.message(error))
        }
    }

    private func download(_ url: URL) async throws -> Data {
        let (bytes, response) = try await session.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.badManifest }
        let expected = max(response.expectedContentLength, 1)
        var data = Data()
        data.reserveCapacity(Int(max(expected, 0)))
        for try await byte in bytes {
            data.append(byte)
            if data.count % 65_536 == 0 { state = .downloading(min(1, Double(data.count) / Double(expected))) }
        }
        state = .downloading(1)
        return data
    }

    // MARK: Install steps

    private struct InstallError: LocalizedError {
        var errorDescription: String?
    }

    private static func checkWritable(_ app: URL) throws {
        if app.path.contains("/AppTranslocation/") {
            throw InstallError(errorDescription:
                "macOS exécute mStat depuis un emplacement temporaire. Déplace mStat.app dans Applications, relance-le, puis réessaie.")
        }
        let fm = FileManager.default
        guard fm.isWritableFile(atPath: app.deletingLastPathComponent().path), fm.isWritableFile(atPath: app.path) else {
            throw InstallError(errorDescription: "Pas le droit de remplacer \(app.path). Installe la mise à jour depuis la page des versions.")
        }
    }

    /// Unzips into a fresh temporary folder and checks it is a newer mStat.
    private static func extract(_ archive: Data, expectedVersion: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mstat-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let zip = dir.appendingPathComponent("update.zip")
        try archive.write(to: zip)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, dir.path]
        try ditto.run()
        ditto.waitUntilExit()
        let app = dir.appendingPathComponent("mStat.app")
        guard ditto.terminationStatus == 0, let bundle = Bundle(url: app),
              bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              bundle.infoDictionary?["CFBundleShortVersionString"] as? String == expectedVersion else {
            throw InstallError(errorDescription: "L'archive de mise à jour ne contient pas la bonne application.")
        }
        return app
    }

    /// A detached shell script waits for this process to quit, swaps the app bundles
    /// (restoring the old one on failure) and opens the new version.
    private static func relaunch(replacing target: URL, with newApp: URL) throws {
        let script = newApp.deletingLastPathComponent().appendingPathComponent("install.sh")
        let text = """
        #!/bin/sh
        pid="$1"; target="$2"; new="$3"; backup="$4"
        while kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
        mv "$target" "$backup" || exit 1
        if mv "$new" "$target"; then
          rm -rf "$backup"
        else
          mv "$backup" "$target"
        fi
        open "$target"
        """
        try text.write(to: script, atomically: true, encoding: .utf8)
        let backup = newApp.deletingLastPathComponent().appendingPathComponent("previous.app")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path, String(ProcessInfo.processInfo.processIdentifier),
                             target.path, newApp.path, backup.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        NSApp.terminate(nil)
    }

    private static func message(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
