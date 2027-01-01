import SwiftUI

enum HeadMetric: String, CaseIterable, Identifiable {
    case cloudCover, wind, windDirection, feelsLike, humidity, uvIndex, pressure, precipitationChance, gusts, dewPoint, sun, highLow, rainToday, sunshine
    // `measured` is the station's temperature. It keeps its old raw value because that is what settings store.
    case stationWind, stationWindDirection, stationHumidity, stationPressure, stationGusts, measured, stationDewPoint, stationRain, stationCondition

    enum Source { case forecast, station }

    static let maxShown = 4
    static let defaultHidden = Set(allCases).subtracting([.cloudCover, .wind, .windDirection])

    var id: String { rawValue }

    var source: Source {
        switch self {
        case .cloudCover, .wind, .windDirection, .feelsLike, .humidity, .uvIndex, .pressure, .precipitationChance,
             .gusts, .dewPoint, .sun, .highLow, .rainToday, .sunshine: .forecast
        case .measured, .stationWind, .stationWindDirection, .stationGusts, .stationHumidity, .stationDewPoint,
             .stationPressure, .stationRain, .stationCondition: .station
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .cloudCover: "Bewölkung"
        case .wind, .stationWind: "Wind"
        case .windDirection, .stationWindDirection: "Windrichtung"
        case .feelsLike: "Gefühlt"
        case .humidity, .stationHumidity: "Luftfeuchtigkeit"
        case .uvIndex: "UV-Index"
        case .pressure, .stationPressure: "Luftdruck"
        case .precipitationChance: "Regenwahrscheinlichkeit"
        case .gusts, .stationGusts: "Böen"
        case .measured: "Temperatur"
        case .dewPoint, .stationDewPoint: "Taupunkt"
        case .sun: "Sonne"
        case .highLow: "Hoch/Tief"
        case .rainToday: "Regen heute"
        case .sunshine: "Sonnenstunden"
        case .stationRain: "Regen 24 h"
        case .stationCondition: "Wetterlage"
        }
    }

    @MainActor
    func systemImage(in weather: Weather) -> String {
        switch self {
        case .cloudCover: "cloud"
        case .wind, .stationWind: "wind"
        case .windDirection, .stationWindDirection: "location"
        case .feelsLike: "thermometer.medium"
        case .humidity, .stationHumidity: "humidity"
        case .uvIndex: "sun.max"
        case .pressure, .stationPressure: "barometer"
        case .precipitationChance: "umbrella"
        case .gusts, .stationGusts: "wind.snow"
        case .measured: "sensor"
        case .dewPoint, .stationDewPoint: "drop.degreesign"
        case .sun: weather.forecast.nextSunEvent()?.kind.imageName ?? "sun.horizon"
        case .highLow: "arrow.up.arrow.down"
        case .rainToday, .stationRain: "drop"
        case .sunshine: "sun.max"
        case .stationCondition:
            weather.headStation?.current.weather_code.map {
                WeatherSymbol.sfSymbol(weathercode: Double($0), isDay: (weather.forecast.current?.is_day ?? 1) > 0)
                    .replacing(".fill", with: "")
            } ?? "cloud.sun"
        }
    }

    var tint: Color {
        switch self {
        case .cloudCover: .gray
        case .wind, .stationWind: .teal
        case .windDirection, .stationWindDirection: .cyan
        case .feelsLike: .orange
        case .humidity, .stationHumidity: .mint
        case .uvIndex: .purple
        case .pressure, .stationPressure: .indigo
        case .precipitationChance: .blue
        case .gusts, .stationGusts: .green
        case .measured: .brown
        case .dewPoint, .stationDewPoint: .pink
        case .sun: .yellow
        case .highLow: .red
        case .rainToday, .stationRain: .blue
        case .sunshine: .yellow
        case .stationCondition: .teal
        }
    }

    @MainActor
    func value(in weather: Weather) -> String? {
        let units = SettingService.shared.units
        let current = weather.forecast.current
        let hourly = weather.forecast.hourly
        let time = hourly?.time ?? []
        switch self {
        case .cloudCover:
            return current.map { Int($0.cloudcover.rounded()).formatted(.percent) }
        case .wind:
            return current.map { units.windString($0.windspeed) }
        case .windDirection:
            return current.map { SettingService.shared.windDirectionFormat.string($0.wind_direction_10m) }
        case .feelsLike:
            return environmentValue(from: hourly?.apparent_temperature, time: time)
                .map { units.temperatureString($0) }
        case .humidity:
            return environmentValue(from: hourly?.relativehumidity_2m, time: time)
                .map { Int($0.rounded()).formatted(.percent) }
        case .uvIndex:
            return environmentValue(from: weather.air.hourly?.uv_index, time: weather.air.hourly?.time ?? [])
                .map { "UV \(Int($0.rounded()))" }
        case .pressure:
            return environmentValue(from: hourly?.pressure_msl, time: time)
                .map { units.pressureString($0) }
        case .precipitationChance:
            return (environmentValue(from: hourly?.precipitation_probability, time: time) ?? nil)
                .map { Int($0.rounded()).formatted(.percent) }
        case .gusts:
            return (environmentValue(from: hourly?.windgusts_10m, time: time) ?? nil)
                .map { units.windString($0) }
        // The dew point is the temperature at which the air's moisture starts to condense.
        // We calculate it from temperature and humidity with the Magnus formula instead of requesting
        // dewpoint_2m: both values are already loaded, and an extra field would make every forecast call
        // more expensive for everyone. Compared with the API over 14 days in 12 cities, the result was
        // 0.05 °C off on average and 0.5 °C at most.
        case .dewPoint:
            guard let temperature = environmentValue(from: hourly?.temperature_2m, time: time),
                  let humidity = environmentValue(from: hourly?.relativehumidity_2m, time: time),
                  humidity > 0 else { return nil }
            let gamma = log(humidity / 100) + 17.625 * temperature / (243.04 + temperature)
            return units.temperatureString(243.04 * gamma / (17.625 - gamma))
        case .sun:
            return weather.forecast.nextSunEvent()
                .map { SettingService.formattedTime($0.date, timeZone: weather.forecast.locationTimeZone) }
        case .highLow:
            return weather.todayTemperatures.map {
                let high = String(localized: "H: \(units.temperatureString($0.labelHigh))", comment: "Höchste Temperatur")
                let low = String(localized: "T: \(units.temperatureString($0.labelLow))", comment: "Niedrigste Temperatur")
                return "\(high) \(low)"
            }
        case .rainToday:
            let daily = weather.forecast.daily
            let today = weather.forecast.dayIndex(at: DeviceClock.now)
            return daily?.precipitation_sum?[safe: today]
                .map { units.precipitationString($0, weatherCode: daily?.weathercode?[safe: today]) }
        case .sunshine:
            return weather.sunshineHours.map { "\($0.value.formatted(.number.precision(.fractionLength(0...1)))) h" }
        case .measured, .stationWind, .stationWindDirection, .stationGusts, .stationHumidity, .stationDewPoint,
             .stationPressure, .stationRain, .stationCondition:
            return weather.headStation.flatMap(value(from:))
        }
    }

    // nil when the station doesn't report this value. We never fill the gap from the forecast,
    // because the value is labelled as measured.
    @MainActor
    func value(from station: Components.Schemas.NearbyStation) -> String? {
        let units = SettingService.shared.units
        let current = station.current
        return switch self {
        case .measured: current.temperature_c.map { units.preciseTemperatureString($0) }
        case .stationWind: current.wind_speed_ms.map { units.windString($0 * 3.6) }
        case .stationWindDirection: current.wind_direction_deg.map { SettingService.shared.windDirectionFormat.string($0) }
        case .stationGusts: current.wind_gust_ms.map { units.windString($0 * 3.6) }
        case .stationHumidity: current.humidity_pct.map { Int($0.rounded()).formatted(.percent) }
        case .stationDewPoint: current.dew_point_c.map { units.preciseTemperatureString($0) }
        case .stationPressure: current.pressure_hpa.map { units.pressureString($0) }
        case .stationRain: station.precipitation_24h_mm.map { units.precipitationString($0) }
        case .stationCondition: current.weather_code.map { WeatherConditionLabel.text(for: $0) }
        default: nil
        }
    }

    @MainActor
    func spokenText(in weather: Weather) -> String? {
        guard let value = value(in: weather) else { return nil }
        let name = String(localized: title)
        switch self {
        case .highLow:
            guard let row = weather.todayTemperatures else { return nil }
            let units = SettingService.shared.units
            return String(localized: "Höchstwert \(units.temperatureString(row.labelHigh)), Tiefstwert \(units.temperatureString(row.labelLow))")
        case .sunshine:
            guard let hours = weather.sunshineHours else { return nil }
            let spoken = hours.formatted(.measurement(
                width: .wide, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1))))
            return "\(name) \(spoken)"
        case .sun:
            return "\(weather.forecast.nextSunEvent()?.kind.title ?? name) \(value)"
        default:
            return source == .station ? "\(String(localized: "Gemessen")): \(name) \(value)" : "\(name) \(value)"
        }
    }
}

struct HeadMetricLabel: View {
    let metric: HeadMetric
    let value: String
    @Environment(Weather.self) private var weather

    var body: some View {
        HStack(spacing: 6) {
            if metric != .highLow {
                Image(systemName: metric.systemImage(in: weather))
            }
            Text(value)
            // `measured` already has the sensor as its icon.
            if metric.source == .station, metric != .measured {
                Image(systemName: "sensor")
                    .font(.system(size: 9, weight: .bold))
                    .opacity(0.6)
                    .padding(.leading, -2)
            }
        }
    }
}

extension Weather {
    var todayTemperatures: DailyTemperatureRow? {
        guard let today = forecast.dayIndex(at: DeviceClock.now),
              forecast.daily?.temperature_2m_max?[safe: today] != nil,
              forecast.daily?.temperature_2m_min?[safe: today] != nil else { return nil }
        return temperatureRow(for: today)
    }

    var sunshineHours: Measurement<UnitDuration>? {
        let today = forecast.dayIndex(at: DeviceClock.now)
        return (forecast.daily?.sunshine_duration?[safe: today] ?? nil)
            .map { Measurement(value: $0 / 3_600, unit: .hours) }
    }
}

extension Weather.ForecastPayload {
    func nextSunEvent(after now: Date = DeviceClock.now) -> (kind: HourlySunEventItem.Kind, date: Date)? {
        let day: TimeInterval = 86_400
        let realDays = zip(daily?.sunrise ?? [], daily?.sunset ?? []).filter { $0 < $1 && $1 - $0 < day }
        let sunrises = realDays.map { (kind: HourlySunEventItem.Kind.sunrise, date: Date(timeIntervalSince1970: $0.0)) }
        let sunsets = realDays.map { (kind: HourlySunEventItem.Kind.sunset, date: Date(timeIntervalSince1970: $0.1)) }
        return (sunrises + sunsets)
            .filter { $0.date > now && $0.date.timeIntervalSince(now) < day }
            .min { $0.date < $1.date }
    }
}

extension SettingService {
    var headMetricOrder: [HeadMetric] {
        get {
            let stored = (headMetricOrderRaw ?? []).compactMap(HeadMetric.init(rawValue:))
            let all = stored + HeadMetric.allCases.filter { !stored.contains($0) }
            return all.filter { $0.source == .forecast } + all.filter { $0.source == .station }
        }
        set { headMetricOrderRaw = newValue.map(\.rawValue) }
    }

    func moveHeadMetrics(in source: HeadMetric.Source, from offsets: IndexSet, to destination: Int) {
        var section = headMetricOrder.filter { $0.source == source }
        section.move(fromOffsets: offsets, toOffset: destination)
        headMetricOrder = headMetricOrder.filter { $0.source != source } + section
    }

    var hiddenHeadMetrics: Set<HeadMetric> {
        get {
            guard let shownHeadMetricsRaw else { return HeadMetric.defaultHidden }
            return Set(HeadMetric.allCases.filter { !shownHeadMetricsRaw.contains($0.rawValue) })
        }
        set { shownHeadMetricsRaw = HeadMetric.allCases.filter { !newValue.contains($0) }.map(\.rawValue) }
    }

    var headMetrics: [HeadMetric] {
        headMetricOrder.filter { !hiddenHeadMetrics.contains($0) }
    }
}
