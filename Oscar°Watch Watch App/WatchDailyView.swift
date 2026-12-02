//
//  WatchDailyView.swift
//  Oscar°Watch Watch App
//

import SwiftUI

struct WatchDailyView: View {
    @Environment(Weather.self) private var weather: Weather
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var textSize: CGFloat = 15
    @ScaledMetric(relativeTo: .body) private var highSize: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 22

    private static let maxDays = 7

    var body: some View {
        let daily = weather.forecast.daily
        let count = dayCount(daily)
        let scale = temperatureScale(daily, count: count)
        let units = SettingService.shared.units
        let timeZone = weather.forecast.locationTimeZone
        let weekdayFormatter = Self.weekdayFormatter(timeZone: timeZone)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                Text("7 Tage")
                    .font(.title3.weight(.semibold))
                    .padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)

                if count == 0 {
                    Text("Keine Daten")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(0..<count, id: \.self) { day in
                        row(
                            day: day,
                            daily: daily,
                            scale: scale,
                            units: units,
                            weekdayFormatter: weekdayFormatter
                        )
                    }
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func row(
        day: Int,
        daily: Components.Schemas.DailyResponse?,
        scale: (min: Double, max: Double),
        units: Units,
        weekdayFormatter: DateFormatter
    ) -> some View {
        let low = daily?.temperature_2m_min?[day] ?? 0
        let high = daily?.temperature_2m_max?[day] ?? 0
        let date = Date(timeIntervalSince1970: daily?.time[day] ?? 0)
        let code = daily?.weathercode?[day]
        var spokenWeekday = Date.FormatStyle.dateTime.weekday(.wide)
        spokenWeekday.timeZone = weekdayFormatter.timeZone

        return HStack(spacing: 6) {
            Text(day == 0 ? String(localized: "Heute") : weekdayFormatter.string(from: date))
                .font(.system(size: textSize, weight: .medium, design: .rounded))
                .frame(minWidth: 42, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Image(decorative: weatherIcon(for: code))
                .resizable()
                .scaledToFit()
                .frame(width: iconSize, height: iconSize)

            if dynamicTypeSize.isAccessibilitySize {
                Spacer(minLength: 2)
            }

            Text(units.temperatureString(low))
                .font(.system(size: textSize, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .frame(minWidth: 30, alignment: .trailing)

            if !dynamicTypeSize.isAccessibilitySize {
                TemperatureRangeView(
                    low: low,
                    high: high,
                    focusLow: nil,
                    focusHigh: nil,
                    minTemp: scale.min,
                    maxTemp: scale.max,
                    unit: units.temperature
                )
                .frame(height: 5)
            }

            Text(units.temperatureString(high))
                .font(.system(size: highSize, weight: .semibold, design: .rounded))
                .frame(minWidth: 30, alignment: .leading)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(.white.opacity(0.08), in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([
            day == 0 ? String(localized: "Heute") : date.formatted(spokenWeekday),
            WeatherConditionLabel.text(for: Int(code ?? 0)),
            "\(String(localized: "Tiefstwert")) \(units.temperatureString(low))",
            "\(String(localized: "Höchstwert")) \(units.temperatureString(high))"
        ].joined(separator: ", "))
    }

    private func dayCount(_ daily: Components.Schemas.DailyResponse?) -> Int {
        guard let daily else { return 0 }
        return min(
            Self.maxDays,
            [
                daily.time.count,
                daily.temperature_2m_min?.count ?? 0,
                daily.temperature_2m_max?.count ?? 0,
                daily.weathercode?.count ?? 0
            ].min() ?? 0
        )
    }

    private func temperatureScale(
        _ daily: Components.Schemas.DailyResponse?,
        count: Int
    ) -> (min: Double, max: Double) {
        guard count > 0,
              let lows = daily?.temperature_2m_min?.prefix(count),
              let highs = daily?.temperature_2m_max?.prefix(count),
              let min = lows.min(),
              let max = highs.max()
        else {
            return (0, 1)
        }
        return (min, max)
    }

    private static func weekdayFormatter(timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("E")
        return formatter
    }

    private func weatherIcon(for code: Double?) -> String {
        HourlyFormatting.weatherIconName(weatherCode: code ?? 0, isDay: 1)
    }
}

#Preview {
    WatchDailyView()
        .environment(Weather.mock)
        .environment(Location())
        .background(.black)
}
