import CoreLocation

@MainActor
final class AtmosphereSnapshotCache {
    private struct Key: Equatable {
        let lastUpdated: Date?
        let currentTime: Double?
        let latitude: Double
        let longitude: Double
        let timeBucket: Int
    }

    private var key: Key?
    private var cached: AtmosphereSnapshot?

    func snapshot(from weather: Weather, at location: CLLocationCoordinate2D) -> AtmosphereSnapshot {
        let key = Key(
            lastUpdated: weather.lastUpdated,
            currentTime: weather.forecast.current?.time,
            latitude: location.latitude,
            longitude: location.longitude,
            timeBucket: Int(Date.now.timeIntervalSince1970 / 60)
        )
        if key == self.key, let cached {
            return cached
        }

        let snapshot = AtmosphereWeatherMapper.snapshot(from: weather, at: location)
        self.key = key
        self.cached = snapshot
        return snapshot
    }
}
