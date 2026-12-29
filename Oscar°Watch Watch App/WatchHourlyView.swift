import SwiftUI

struct WatchHourlyView: View {
    @Environment(Weather.self) private var weather: Weather
    @ScaledMetric(relativeTo: .body) private var timeSize: CGFloat = 15
    @ScaledMetric(relativeTo: .body) private var temperatureSize: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var sunTimeSize: CGFloat = 14
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 22

    private static let maxRows = 14

    var body: some View {
        let timeZone = weather.forecast.locationTimeZone
        let hourFormatter = Self.hourFormatter(timeZone: timeZone)
        let items = HourlyForecastBuilder.makeItems(
            forecast: weather.forecast,
            precipSeries: weather.precipSeries,
            units: SettingService.shared.units,
            isLoading: weather.isLoading
        ).prefix(Self.maxRows)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                Text("Stündlich")
                    .font(.title3.weight(.semibold))
                    .padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)

                if items.isEmpty {
                    Text("Keine Daten")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(items) { item in
                        VStack(spacing: 0) {
                            switch item {
                            case .forecast(let forecast):
                                forecastRow(forecast, hourFormatter: hourFormatter)
                            case .sunEvent(let sunEvent):
                                sunEventRow(sunEvent)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func forecastRow(_ item: HourlyForecastItem, hourFormatter: DateFormatter) -> some View {
        HStack(spacing: 6) {
            Text(hourLabel(for: item, formatter: hourFormatter))
                .font(.system(size: timeSize, weight: item.isNow ? .bold : .medium, design: .rounded))
                .frame(minWidth: 44, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Image(decorative: item.iconName)
                .resizable()
                .scaledToFit()
                .frame(width: iconSize, height: iconSize)

            if item.precipitationValue > 0 {
                Text(item.precipitation)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.cyan)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            Spacer(minLength: 2)

            Text(item.temperature)
                .font(.system(size: temperatureSize, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(.white.opacity(item.isNow ? 0.16 : 0.08), in: .rect(cornerRadius: 10))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [item.hour, item.condition, item.precipitationValue > 0 ? item.precipitation : nil, item.temperature]
                .compactMap { $0 }
                .joined(separator: ", ")
        )
    }

    private func sunEventRow(_ item: HourlySunEventItem) -> some View {
        HStack(spacing: 6) {
            Text(item.time)
                .font(.system(size: sunTimeSize, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Image(decorative: item.kind.imageName)
                .resizable()
                .scaledToFit()
                .frame(width: iconSize, height: iconSize)

            Spacer(minLength: 2)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.kind.title, item.time].joined(separator: " "))
    }

    private func hourLabel(for item: HourlyForecastItem, formatter: DateFormatter) -> String {
        if item.isNow {
            return String(localized: "Jetzt")
        }
        let date = Date(timeIntervalSince1970: item.timestamp)
        if SettingService.isPartialHour(date, timeZone: formatter.timeZone) {
            return SettingService.formattedTime(date, timeZone: formatter.timeZone)
        }
        return formatter.string(from: date)
    }

    private static func hourFormatter(timeZone: TimeZone) -> DateFormatter {
        let uses12h: Bool
        switch SettingService.resolvedTimeFormatPreference {
        case .h12:
            uses12h = true
        case .h24:
            uses12h = false
        default:
            uses12h = TimeFormatPreference.systemUses12Hour()
        }

        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.timeZone = timeZone
        formatter.dateFormat = uses12h ? TimeFormatPreference.twelveHourFormat("h") : "H"
        return formatter
    }
}

#Preview {
    WatchHourlyView()
        .environment(Weather.mock)
        .environment(Location())
        .background(.black)
}
