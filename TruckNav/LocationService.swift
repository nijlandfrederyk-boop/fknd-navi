import CoreLocation
import Foundation
import TruckNavCore

struct LocationFix: Sendable {
    var coordinate: Coordinate
    var speedKmh: Double?
    var courseDegrees: Double?
    var horizontalAccuracy: Double
}

/// Callbacks the map uses between SwiftUI updates. Not observed, so a fix does not rebuild the view tree.
final class MotionFeed {
    var onFix: ((LocationFix) -> Void)?
    var onHeading: ((Double) -> Void)?
}

final class LocationService: NSObject, CLLocationManagerDelegate {
    var onFix: (@MainActor (LocationFix) -> Void)?
    var onHeading: (@MainActor (Double) -> Void)?
    var onDenied: (@MainActor () -> Void)?
    private let manager = CLLocationManager()

    func start() {
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        manager.headingFilter = 2
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let speed = location.speed >= 0 ? location.speed * 3.6 : nil
        let course = location.course >= 0 ? location.course : nil
        let fix = LocationFix(
            coordinate: Coordinate(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude),
            speedKmh: speed,
            courseDegrees: course,
            horizontalAccuracy: location.horizontalAccuracy
        )
        Task { @MainActor [weak self] in
            self?.onFix?(fix)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        guard value >= 0 else { return }
        Task { @MainActor [weak self] in
            self?.onHeading?(value)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let denied = manager.authorizationStatus == .denied || manager.authorizationStatus == .restricted
        guard denied else { return }
        Task { @MainActor [weak self] in
            self?.onDenied?()
        }
    }
}
