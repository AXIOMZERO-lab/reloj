import Foundation
import Combine
import CoreLocation

final class GPS: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var speed: Double?
    @Published private(set) var accuracy: Double?
    @Published private(set) var permission = "Sin comprobar"
    private let manager = CLLocationManager()
    private var visible = false
    private var lastSample: Date?
    private var expiry: Timer?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        syncPermission()
    }

    func begin() {
        visible = true
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        default:
            syncPermission()
        }
        expiry?.invalidate()
        expiry = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, let sample = self.lastSample,
                  Date().timeIntervalSince(sample) > 5 else { return }
            self.speed = nil
            self.accuracy = nil
        }
    }

    func end() {
        visible = false
        manager.stopUpdatingLocation()
        expiry?.invalidate()
        expiry = nil
        speed = nil
        accuracy = nil
        lastSample = nil
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        syncPermission()
    }

    private func syncPermission() {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            permission = manager.accuracyAuthorization == .fullAccuracy ? "GPS autorizado" : "Ubicación aproximada"
            if visible { manager.startUpdatingLocation() }
        case .notDetermined:
            permission = "Permiso pendiente"
        case .denied, .restricted:
            permission = "GPS sin permiso"
            manager.stopUpdatingLocation()
            speed = nil
            accuracy = nil
        @unknown default:
            permission = "Permiso desconocido"
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard visible, let fix = locations.last,
              fix.horizontalAccuracy >= 0,
              abs(Date().timeIntervalSince(fix.timestamp)) <= 5 else { return }
        lastSample = fix.timestamp
        accuracy = fix.horizontalAccuracy
        speed = fix.speed >= 0 ? fix.speed * 3.6 : nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        speed = nil
        accuracy = nil
        if (error as? CLError)?.code == .denied { syncPermission() }
    }
}
