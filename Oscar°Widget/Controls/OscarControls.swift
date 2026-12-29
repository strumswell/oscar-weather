// Control Center controls: radar shortcut and current weather for the app's place.
#if os(iOS)
import AppIntents
import SwiftUI
import WidgetKit

struct RadarControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "RadarControl") {
            ControlWidgetButton(action: OpenRadarIntent()) {
                Label("Regenradar", systemImage: "cloud.rain")
            }
        }
        .displayName("Regenradar")
        .description("Öffnet die Karten mit dem Regenradar.")
    }
}

struct WeatherControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "WeatherControl", provider: WeatherControlProvider()) { value in
            ControlWidgetButton(action: OpenWeatherIntent()) {
                Label {
                    Text(value.title)
                    if let subtitle = value.subtitle {
                        Text(subtitle)
                    }
                } icon: {
                    Image(systemName: value.symbol)
                }
            }
        }
        .displayName("Wetter")
        .description("Zeigt Ort, Temperatur und Regen in Sicht.")
    }
}

struct WeatherControlValue {
    var title: String
    var subtitle: String?
    var symbol: String
}

struct WeatherControlProvider: ControlValueProvider {
    var previewValue: WeatherControlValue {
        WeatherControlValue(title: "Berlin 7°", subtitle: String(localized: "Kein Regen in Sicht"), symbol: "cloud.sun.fill")
    }

    func currentValue() async throws -> WeatherControlValue {
        let place = await widgetPlace(for: nil)
        let coordinates = place.coordinates
        async let forecastRequest = WidgetForecast.forecast(coordinates)
        async let radarRequest = WidgetForecast.radar(coordinates)
        let name = await place.locationName()
        let fetched = try? await forecastRequest
        let forecast = fetched?.value
        let series = try? await radarRequest

        let now = Date()
        let time = trueTime(now)
        let timeZone = forecast?.locationTimeZone ?? .current
        let points = RainNowcastSummary.points(from: series, now: time)
        let rain = points.isEmpty ? nil : RainNowcastSummary.headline(for: points, now: time, timeZone: timeZone)
        let subtitle = fetched.flatMap { staleText($0.fetchedAt, at: now, timeZone: timeZone) } ?? rain
        guard let current = forecast?.synced(to: now).current else {
            return WeatherControlValue(title: name, subtitle: subtitle, symbol: "cloud.sun")
        }
        let radarRate = series?.rate(at: time)
        let precipitation = radarRate ?? (current.precipitation ?? 0) * 4
        let code = WeatherConditionLabel.code(
            weathercode: current.weathercode, radarRate: radarRate, radarKind: series?.kind(at: time))
        let symbol = WeatherSymbol.sfSymbol(
            weathercode: Double(code),
            isDay: current.is_day ?? 1,
            isRaining: code >= 51 || precipitation > 0,
            precipitation: precipitation
        )
        let title = "\(name) \(SettingService.resolvedUnits.temperatureString(current.temperature))"
        return WeatherControlValue(title: title, subtitle: subtitle, symbol: symbol)
    }
}
#endif
