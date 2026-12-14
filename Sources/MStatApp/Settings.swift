import Foundation

/// App-wide settings that are not part of the layout.
enum Settings {
    static let refreshKey = "refreshInterval"

    static func register() {
        UserDefaults.standard.register(defaults: [refreshKey: 2.0])
    }

    static var refreshInterval: TimeInterval {
        max(1, UserDefaults.standard.double(forKey: refreshKey))
    }
}
