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
        let today = weather.forecast.dayIndex(at: DeviceClock.now)
        let days = displayedDays(daily, from: today)
        let scale = temperatureScale(daily, days: days)
        let units = SettingService.shared.units
        let timeZone = weather.forecast.locationTimeZone
        let weekdayFormatter = Self.weekdayFormatter(timeZone: timeZone)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                Text("7 Tage")
                    .font(.title3.weight(.semibold))
                    .padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)

                if days.isEmpty {
                    Text("Keine Daten")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(days, id: \.self) { day in
                        row(
                            day: day,
                            isToday: day == today,
                            daily: daily,
                            scale: scale,
                            units: units,
                            weekdayFormatter: weekdayFormatter
                        )
                    }
                }

                if let text = weather.outdatedText {
                    Text(text)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func row(
        day: Int,
        isToday: Bool,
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
            Text(isToday ? String(localized: "Heute") : weekdayFormatter.string(from: date))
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
            isToday ? String(localized: "Heute") : date.formatted(spokenWeekday),
            WeatherConditionLabel.text(for: Int(code ?? 0)),
            "\(String(localized: "Tiefstwert")) \(units.temperatureString(low))",
            "\(String(localized: "Höchstwert")) \(units.temperatureString(high))"
        ].joined(separator: ", "))
    }

    private func displayedDays(_ daily: Components.Schemas.DailyResponse?, from today: Int?) -> Range<Int> {
        guard let daily, let today else { return 0..<0 }
        let availableCount = [
            daily.time.count,
            daily.temperature_2m_min?.count ?? 0,
            daily.temperature_2m_max?.count ?? 0,
            daily.weathercode?.count ?? 0
        ].min() ?? 0
        return today..<max(today, min(availableCount, today + Self.maxDays))
    }

    private func temperatureScale(
        _ daily: Components.Schemas.DailyResponse?,
        days: Range<Int>
    ) -> (min: Double, max: Double) {
        guard !days.isEmpty,
              let lows = daily?.temperature_2m_min?[days],
              let highs = daily?.temperature_2m_max?[days],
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
