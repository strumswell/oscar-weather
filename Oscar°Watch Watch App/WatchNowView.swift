import SwiftUI

struct WatchNowView: View {
    @Environment(Weather.self) private var weather: Weather
    @Environment(Location.self) private var location: Location
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize: CGFloat = 64
    @ScaledMetric(relativeTo: .body) private var titleSize: CGFloat = 16
    @ScaledMetric(relativeTo: .body) private var detailSize: CGFloat = 15

    var body: some View {
        if weather.loadState == .failed && !weather.hasContent {
            retryView
        } else if !weather.hasContent {
            ProgressView()
        } else {
            conditions
        }
    }

    private var conditions: some View {
        let units = SettingService.shared.units
        let current = weather.forecast.current
        let daily = weather.forecast.daily
        let today = weather.forecast.dayIndex(at: DeviceClock.now)
        let radarRate = weather.precipSeries?.currentRate
        let forecastPrecipitation = (current?.precipitation ?? 0) * 4
        let isRaining = (radarRate ?? forecastPrecipitation) > 0
        let rainRate = radarRate ?? forecastPrecipitation
        let radarKind = (radarRate ?? 0) > 0 ? weather.precipSeries?.kind(at: DeviceClock.now) : nil
        let placeName = location.name.isEmpty ? String(localized: "Mein Standort") : location.name
        let temperature = units.temperatureString(current?.temperature, placeholder: "–")
        let condition = current.map {
            conditionDescription(weathercode: $0.weathercode, isRaining: isRaining, rate: rainRate, radarKind: radarKind)
        } ?? String(localized: "Keine Wetterdaten")
        let high = units.temperatureString(daily?.temperature_2m_max?[safe: today], placeholder: "–")
        let low = units.temperatureString(daily?.temperature_2m_min?[safe: today], placeholder: "–")
        let spoken = [
            placeName,
            temperature,
            condition,
            "\(String(localized: "Höchstwert")) \(high)",
            "\(String(localized: "Tiefstwert")) \(low)",
            rainRate > 0 ? "\(String(localized: "Niederschlag")) \(units.rateString(rainRate))" : nil
        ]

        return VStack(spacing: 0) {
            Text(placeName)
                .font(.system(size: titleSize, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Spacer()

            Text(temperature)
                .font(.system(size: temperatureSize, weight: .thin, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())

            Text(condition)
                .font(.system(size: titleSize, weight: .medium, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.top, -2)

            Spacer()

            HStack(spacing: 14) {
                Label(high, systemImage: "arrow.up")
                Label(low, systemImage: "arrow.down")
                if rainRate > 0 {
                    Label(
                        units.rateString(rainRate),
                        systemImage: radarKind == "snow" ? "cloud.snow.fill"
                            : radarKind == "sleet" ? "cloud.sleet.fill" : "cloud.rain.fill"
                    )
                }
            }
            .font(.system(size: detailSize, weight: .medium, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .labelStyle(WatchCompactLabelStyle())
            .padding(.bottom, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .shadow(color: .black.opacity(0.35), radius: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken.compactMap { $0 }.joined(separator: ", "))
    }

    private var retryView: some View {
        VStack(spacing: 8) {
            Image(systemName: "cloud.slash")
                .font(.title3)
                .foregroundStyle(.secondary)
            Text("Keine Wetterdaten")
                .font(.footnote)
            Button("Erneut versuchen") {
                Task { await weather.refresh(location: location) }
            }
            .font(.footnote)
        }
    }

    private func conditionDescription(weathercode: Double, isRaining: Bool, rate: Double, radarKind: String?) -> String {
        var code = Int(weathercode)
        if isRaining, code < 51 {
            code = rate >= 2.5 ? 61 : 51
        }
        return WeatherConditionLabel.text(for: WeatherConditionLabel.code(code, radarKind: radarKind))
    }
}

private struct WatchCompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.icon
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            configuration.title
        }
    }
}

#Preview {
    WatchNowView()
        .environment(Weather.mock)
        .environment(Location())
        .background(.black)
}
