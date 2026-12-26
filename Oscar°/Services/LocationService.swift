import Foundation
import CoreLocation
import SwiftUI
import OSLog
import MapKit

@MainActor
@Observable
final class LocationService: NSObject, @preconcurrency CLLocationManagerDelegate {
    static let shared = LocationService()
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Oscar", category: "Location")
    nonisolated static let outboundCoordinateDecimalPlaces = 3
    var city = CityService.shared
    var authStatus: CLAuthorizationStatus?
    var gpsLocation: CLLocationCoordinate2D = LocationService.cachedGPSLocation() ?? CLLocationCoordinate2D(latitude: 52.52, longitude: 13.4) {
        didSet { Self.cacheGPSLocation(gpsLocation) }
    }
    private let manager = CLLocationManager()
    private let notificationCenter = NotificationCenter.default
    private var lastGeocoded: (
        coordinate: CLLocationCoordinate2D,
        name: String,
        countryCode: String?
    )?
    @ObservationIgnored private var countryCodes: [String: String] = [:]

    private override init() {
        super.init()
        self.manager.delegate = self
        self.manager.desiredAccuracy = kCLLocationAccuracyKilometer
        self.manager.distanceFilter = 2_500
        self.authStatus = self.manager.authorizationStatus

        #if os(watchOS)
        self.manager.requestWhenInUseAuthorization()
        self.manager.startUpdatingLocation()
        #else
        if isAuthorized {
            self.manager.startUpdatingLocation()
        }
        #endif

        updateGPSCoordinates()
    }

    private var isAuthorized: Bool {
        manager.authorizationStatus == .authorizedAlways
            || manager.authorizationStatus == .authorizedWhenInUse
    }

    var gpsAuthorized: Bool {
        authStatus == .authorizedWhenInUse || authStatus == .authorizedAlways
    }

    nonisolated private static var sharedDefaults: UserDefaults { AppGroup.defaults }
    nonisolated private static let cachedGPSLatitudeKey = "lastKnownGPSLatitude"
    nonisolated private static let cachedGPSLongitudeKey = "lastKnownGPSLongitude"

    nonisolated private static func cachedGPSLocation() -> CLLocationCoordinate2D? {
        guard let latitude = sharedDefaults.object(forKey: cachedGPSLatitudeKey) as? Double,
              let longitude = sharedDefaults.object(forKey: cachedGPSLongitudeKey) as? Double else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    nonisolated private static func cacheGPSLocation(_ coordinate: CLLocationCoordinate2D) {
        sharedDefaults.set(coordinate.latitude, forKey: cachedGPSLatitudeKey)
        sharedDefaults.set(coordinate.longitude, forKey: cachedGPSLongitudeKey)
    }
    
    func requestAuthorization() {
        #if os(watchOS)
        manager.requestWhenInUseAuthorization()
        #else
        manager.requestAlwaysAuthorization()
        #endif
    }

    func update() {
        city.update()
        updateGPSCoordinates()
    }

    func updateGPSCoordinates() {
        guard let newGPSCoordinates = getGPSCoordinates() else { return }
        guard newGPSCoordinates.latitude != gpsLocation.latitude
            || newGPSCoordinates.longitude != gpsLocation.longitude else { return }
        gpsLocation = newGPSCoordinates
    }

    func getGPSCoordinates() -> CLLocationCoordinate2D? {
        applyManagerAuthorizationStatus()
        
        if (manager.authorizationStatus == CLAuthorizationStatus.authorizedAlways || manager.authorizationStatus == CLAuthorizationStatus.authorizedWhenInUse) {
            #if os(watchOS)
            return newestGPSLocation()
            #else
            return manager.location?.coordinate
            #endif
        }
        return nil
    }

    func knownGPSCoordinates() -> CLLocationCoordinate2D? {
        if let coordinates = getGPSCoordinates() { return coordinates }
        return gpsAuthorized ? Self.cachedGPSLocation() : nil
    }

    func awaitGPSCoordinates(timeout: Duration) async -> CLLocationCoordinate2D? {
        if let known = knownGPSCoordinates() { return known }
        guard gpsAuthorized else { return nil }
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            do {
                try await Task.sleep(for: .milliseconds(500))
            } catch {
                return nil
            }
            if let coordinates = getGPSCoordinates() {
                updateGPSCoordinates()
                notificationCenter.post(name: .weatherRefreshNeeded, object: nil)
                return coordinates
            }
        }
        return nil
    }

    #if os(watchOS)
    @ObservationIgnored private var nextGPSRestart = ContinuousClock.now
    private static let cachedGPSDateKey = "lastKnownGPSDate"

    private func newestGPSLocation() -> CLLocationCoordinate2D? {
        guard let location = manager.location else { return Self.cachedGPSLocation() }
        let cachedDate = Self.sharedDefaults.object(forKey: Self.cachedGPSDateKey) as? Date
        if let cachedDate, cachedDate <= .now, location.timestamp < cachedDate { return Self.cachedGPSLocation() }
        Self.cacheGPSLocation(location.coordinate)
        Self.sharedDefaults.set(location.timestamp, forKey: Self.cachedGPSDateKey)
        return location.coordinate
    }

    func awaitRecentGPSLocation(maxAge: TimeInterval, timeout: Duration) async {
        guard gpsAuthorized else { return }
        let now = ContinuousClock.now
        let deadline = now + timeout
        if !hasGPSLocation(youngerThan: maxAge), now >= nextGPSRestart {
            nextGPSRestart = deadline
            manager.stopUpdatingLocation()
            manager.startUpdatingLocation()
        }
        while !hasGPSLocation(youngerThan: maxAge), ContinuousClock.now < deadline {
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
        }
        updateGPSCoordinates()
    }

    private func hasGPSLocation(youngerThan maxAge: TimeInterval) -> Bool {
        guard let location = manager.location else { return false }
        return Date.now.timeIntervalSince(location.timestamp) < maxAge
    }
    #endif

    func getCoordinates() -> CLLocationCoordinate2D {
        if let selectedCity = city.getSelectedCity() {
            return CLLocationCoordinate2D(latitude: selectedCity.lat, longitude: selectedCity.lon)
        }
        return gpsLocation
    }

    func knownCoordinates() -> CLLocationCoordinate2D? {
        city.getSelectedCityCoordinates() ?? getGPSCoordinates()
    }
    
    private static let localityOverrides: [(name: String, minLat: Double, maxLat: Double, minLon: Double, maxLon: Double)] = [
        ("Hessen", 52.00414699991591, 52.02869882742752, 10.763293296975537, 10.797439784181817),
    ]

    private static func localityOverride(for coordinate: CLLocationCoordinate2D) -> String? {
        localityOverrides.first {
            coordinate.latitude >= $0.minLat && coordinate.latitude <= $0.maxLat &&
            coordinate.longitude >= $0.minLon && coordinate.longitude <= $0.maxLon
        }?.name
    }

    func getLocationName() async -> String {
        await getPlacemarkInfo().name
    }

    func getPlacemarkInfo() async -> (name: String, countryCode: String?) {
        if let selectedCity = city.getSelectedCity() {
            return (selectedCity.label ?? "", nil)
        }
        return await getGPSPlacemarkInfo()
    }

    func getGPSPlacemarkInfo() async -> (name: String, countryCode: String?) {
        let coordinates = gpsLocation
        if let lastGeocoded {
            let currentLocation = CLLocation(
                latitude: coordinates.latitude,
                longitude: coordinates.longitude
            )
            let cachedLocation = CLLocation(
                latitude: lastGeocoded.coordinate.latitude,
                longitude: lastGeocoded.coordinate.longitude
            )
            if currentLocation.distance(from: cachedLocation) < 2_000 {
                return (lastGeocoded.name, lastGeocoded.countryCode)
            }
        }

        if let override = LocationService.localityOverride(for: coordinates) {
            return (override, nil)
        }

        let latitude = coordinates.latitude
        let longitude = coordinates.longitude
        do {
            let geocoded = try await withTimeout(seconds: 6) {
                try await mapKitReverseGeocode(CLLocation(latitude: latitude, longitude: longitude))
            }
            if !geocoded.name.isEmpty {
                lastGeocoded = (coordinates, geocoded.name, geocoded.countryCode)
            }
            return (geocoded.name, geocoded.countryCode)
        } catch {
            Self.logger.error("Error reverse geocoding: \(error.localizedDescription, privacy: .public)")
        }

        return ("", nil)
    }

    func countryCode(at coordinate: CLLocationCoordinate2D) async -> String? {
        let key = String(format: "%.2f,%.2f", coordinate.latitude, coordinate.longitude)
        if let code = countryCodes[key] { return code }
        let latitude = coordinate.latitude
        let longitude = coordinate.longitude
        let code = try? await withTimeout(seconds: 6) {
            try await mapKitReverseGeocode(CLLocation(latitude: latitude, longitude: longitude)).countryCode
        }
        if let code { countryCodes[key] = code }
        return code
    }
    
    private func applyManagerAuthorizationStatus() {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "screenshotScene") != nil { return }
        #endif
        authStatus = manager.authorizationStatus
    }

    internal func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        applyManagerAuthorizationStatus()
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            manager.startUpdatingLocation()
            updateGPSCoordinates()
            notificationCenter.post(name: .weatherRefreshNeeded, object: nil)
        }
    }
    
    internal func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        #if os(watchOS)
        let newest = newestGPSLocation().map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        #else
        let newest = locations.last
        #endif
        if let location = newest {
            if (location.distance(from: CLLocation(latitude: gpsLocation.latitude , longitude: gpsLocation.longitude )) > 2500) {
                gpsLocation = location.coordinate
                notificationCenter.post(name: .weatherRefreshNeeded, object: nil)
            }
        }
    }

    nonisolated static func outboundCoordinate(_ coordinate: CLLocationCoordinate2D) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(
            latitude: roundedOutboundCoordinate(coordinate.latitude),
            longitude: roundedOutboundCoordinate(coordinate.longitude)
        )
    }

    nonisolated static func roundedOutboundCoordinate(_ value: Double) -> Double {
        let scale = pow(10.0, Double(outboundCoordinateDecimalPlaces))
        return (value * scale).rounded() / scale
    }
}

private struct SendableGeocodingRequest: @unchecked Sendable {
    let request: MKReverseGeocodingRequest?
}

extension MKMapItem {
    var townName: String {
        let address = addressRepresentations
        let city = address?.cityName ?? ""
        if city == address?.regionName, self.address?.shortAddress?.hasSuffix(city) != true { return "" }
        guard city.contains(","),
              let town = self.address?.shortAddress?.components(separatedBy: ", ").last,
              !town.isEmpty else { return city }
        return town
    }
}

private let sovereignCountryCodes = [
    "PR": "US", "GU": "US", "VI": "US",
    "JE": "GB", "GG": "GB", "IM": "GB",
    "AX": "FI", "SJ": "NO",
]

private func mapKitReverseGeocode(_ location: CLLocation) async throws -> (name: String, countryCode: String?) {
    let box = SendableGeocodingRequest(request: MKReverseGeocodingRequest(location: location))
    guard let request = box.request else {
        return ("", nil)
    }
    return try await withTaskCancellationHandler {
        let mapItems = try await request.mapItems
        guard let item = mapItems.first else {
            return ("", String?.none)
        }
        let region = item.addressRepresentations?.region?.identifier
        var name = item.townName
        #if os(watchOS)
        if name.isEmpty, item.addressRepresentations?.cityName == nil { name = item.name ?? "" }
        #endif
        return (name, region.map { sovereignCountryCodes[$0] ?? $0 })
    } onCancel: {
        box.request?.cancel()
    }
}

private struct TimeoutError: Error {}

private func withTimeout<T: Sendable>(
    seconds: Double,
    _ operation: @escaping @Sendable () async throws -> T
) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw TimeoutError()
        }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}
