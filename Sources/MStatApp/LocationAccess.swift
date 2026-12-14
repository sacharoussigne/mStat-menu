import CoreLocation
import AppKit

/// macOS hides the Wi-Fi name (SSID) unless the app has location permission.
/// The permission is requested only when the user clicks the button in the network panel.
@MainActor
final class LocationAccess: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationAccess()
    @Published private(set) var status: CLAuthorizationStatus
    private let manager = CLLocationManager()
    var onGranted: (() -> Void)?

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.delegate = self
    }

    var isGranted: Bool { status == .authorizedAlways || status == .authorized }

    func request() {
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            // Already denied: macOS will not prompt again, open the settings pane instead.
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let newStatus = manager.authorizationStatus
        Task { @MainActor in
            self.status = newStatus
            if self.isGranted { self.onGranted?() }
        }
    }
}
