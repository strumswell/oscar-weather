//
//  WeatherAtmosphericAdapter.swift
//  Oscar°
//
//  Compatibility facade for widget and legacy background callers.
//

import CoreLocation
import OSLog
import SwiftUI

@MainActor
final class WeatherAtmosphericAdapter {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Oscar", category: "Atmosphere")

    func getWidgetFullGradient(
        from weather: Weather,
        at location: CLLocationCoordinate2D,
        for date: Date? = nil
    ) -> LinearGradient {
        let snapshot = AtmosphereWeatherMapper.snapshot(from: weather, at: location, for: date)

        if weather.debug {
            Self.logger.debug("AtmosphericAdapter: condition=\(String(describing: snapshot.condition), privacy: .public) cloud=\(snapshot.cloudCoverage, privacy: .public) precip=\(snapshot.precipitationAmount, privacy: .public)")
        }

        return AtmosphereSampler.skyGradient(snapshot: snapshot, sampleCount: 12)
    }
}
