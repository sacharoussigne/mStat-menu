import Foundation

/// App-wide settings that are not part of the layout.
enum Settings {
    static let refreshKey = "refreshInterval"

    static func register() {
        UserDefaults.standard.register(defaults: [refreshKey: 2.0])
    }

    /// Bundle identifier before the public release. Settings saved under it are copied once.
    static let legacyDomain = "local.mstat.menu"

    /// Copies preferences from the old bundle identifier (layout, refresh rate, update choice)
    /// the first time the app runs under the new one.
    static func migrateLegacyDomain(into defaults: UserDefaults = .standard) {
        let migratedKey = "migratedFromLegacyDomain"
        guard Bundle.main.bundleIdentifier != legacyDomain, !defaults.bool(forKey: migratedKey) else { return }
        defaults.set(true, forKey: migratedKey)
        guard let old = UserDefaults.standard.persistentDomain(forName: legacyDomain) else { return }
        for (key, value) in old where defaults.object(forKey: key) == nil && !key.hasPrefix("NSStatusItem") {
            defaults.set(value, forKey: key)
        }
    }

    static var refreshInterval: TimeInterval {
        max(1, UserDefaults.standard.double(forKey: refreshKey))
    }
}
