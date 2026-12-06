// Override state that replaces live weather in the simulation while debugging.

import Foundation
import Observation

@Observable
final class AtmosphereDebugState {
    var overrideEnabled = false
    var timeOfDay: Double = 0.5
    var condition: AtmosphereConditionFamily = .clear
    var intensity: Double = 0.5
    var cloudCoverage: Double = 0.3
    var windSpeed: Double = 0.2
    var windDirectionDegrees: Double = 90
    var aqiHaze: Double = 0
    var moonPhase: Double = 0.5

    var snapshot: AtmosphereSnapshot {
        AtmosphereWeatherMapper.debugSnapshot(
            timeOfDay: Float(timeOfDay),
            condition: condition,
            intensity: Float(intensity),
            cloudCoverage: Float(cloudCoverage),
            windSpeed: Float(windSpeed),
            windDirectionDegrees: Float(windDirectionDegrees),
            aqiHaze: Float(aqiHaze)
        )
    }
}

extension AtmosphereConditionFamily {
    var debugLabel: String {
        switch self {
        case .clear: return "Clear"
        case .partlyCloudy: return "Partly Cloudy"
        case .overcast: return "Overcast"
        case .fog: return "Fog"
        case .drizzle: return "Drizzle"
        case .rain: return "Rain"
        case .freezingRain: return "Freezing Rain"
        case .sleet: return "Sleet"
        case .snow: return "Snow"
        case .showers: return "Showers"
        case .thunderstorm: return "Thunderstorm"
        }
    }
}
