import SwiftUI

struct EnvironmentDetailView: View {
    @Environment(Weather.self) private var weather: Weather
    @Environment(\.dismiss) private var dismiss

    @State private var selectedSection: EnvironmentDetailSection
    @State private var chartScrollSynchronizer = ChartScrollSynchronizer()
    @State private var chartTimelineVersion = 0

    init(scrollTo: EnvironmentDetailSection) {
        _selectedSection = State(initialValue: scrollTo)
    }

    private var time: [Double] {
        weather.air.hourly?.time ?? []
    }

    private var maxTimeRange: ClosedRange<Date> {
        guard let start = time.first, let end = time.last else {
            return DeviceClock.now...DeviceClock.now.addingTimeInterval(86_400)
        }

        return Date(timeIntervalSince1970: start)...Date(timeIntervalSince1970: end)
    }

    private var currentIndex: Int? {
        currentEnvironmentHourIndex(time: time)
    }

    private var referenceDate: Date {
        guard let currentIndex else { return DeviceClock.now }
        return Date(timeIntervalSince1970: time[currentIndex])
    }

    private var initialChartScrollPosition: Date {
        let paddedDate = referenceDate.addingTimeInterval(-36_000)
        if paddedDate < maxTimeRange.lowerBound {
            return maxTimeRange.lowerBound
        }
        if paddedDate > maxTimeRange.upperBound {
            return maxTimeRange.upperBound
        }
        return paddedDate
    }

    private var currentAQI: Double? {
        currentValue(from: weather.air.hourly?.european_aqi)
    }

    private var currentAQIColor: Color {
        EnvironmentMetric.forAQI(id: "aqi", label: "AQI", value: currentAQI)?.color ?? .secondary
    }

    private var aqiComponents: [AQIComponentSnapshot] {
        [
            aqiComponentSnapshot(
                id: "pm25",
                label: "PM2.5",
                value: currentValue(from: weather.air.hourly?.european_aqi_pm2_5),
                accentColor: .blue,
                explanationBodyKey: "PM2.5 entsteht vor allem durch Verkehr, Holzfeuer und Industrie. Die feinen Partikel dringen tief in die Lunge ein und belasten Atemwege und Herz-Kreislauf-System."
            ),
            aqiComponentSnapshot(
                id: "pm10",
                label: "PM10",
                value: currentValue(from: weather.air.hourly?.european_aqi_pm10),
                accentColor: .cyan,
                explanationBodyKey: "PM10 stammt oft aus Straßenstaub, Baustellen und Landwirtschaft. Die Partikel reizen Augen und Atemwege und können Beschwerden bei empfindlichen Personen verstärken."
            ),
            aqiComponentSnapshot(
                id: "no2",
                label: "NO₂",
                value: currentValue(from: weather.air.hourly?.european_aqi_no2),
                accentColor: .orange,
                explanationBodyKey: "Stickstoffdioxid entsteht vor allem bei Verbrennungsprozessen im Straßenverkehr und in Heizungen. Es reizt die Atemwege und kann Asthma sowie andere Lungenerkrankungen verschlimmern."
            ),
            aqiComponentSnapshot(
                id: "o3",
                label: "O₃",
                value: currentValue(from: weather.air.hourly?.european_aqi_o3),
                accentColor: .green,
                explanationBodyKey: "Bodennahes Ozon bildet sich bei starker Sonneneinstrahlung aus Abgasen. Es kann Husten, Reizungen und eine verringerte Lungenfunktion auslösen."
            ),
            aqiComponentSnapshot(
                id: "so2",
                label: "SO₂",
                value: currentValue(from: weather.air.hourly?.european_aqi_so2),
                accentColor: .scaleYellow,
                explanationBodyKey: "Schwefeldioxid entsteht vor allem bei der Verbrennung schwefelhaltiger Brennstoffe in Industrie und Energieerzeugung. Es reizt die Atemwege und belastet besonders Menschen mit Asthma."
            ),
        ]
        .sorted { ($0.value ?? -.infinity) > ($1.value ?? -.infinity) }
    }

    private var mainPollutant: AQIComponentSnapshot? {
        aqiComponents.first(where: { ($0.value ?? 0) > 0 })
    }

    private var currentUV: Double? {
        currentValue(from: weather.air.hourly?.uv_index)
    }

    private var currentUVColor: Color {
        EnvironmentMetric.forUV(value: currentUV)?.color ?? .secondary
    }

    private var currentPollen: [PollenSnapshot] {
        [
            pollenSnapshot(type: .alder, label: String(localized: "Erle"), values: weather.air.hourly?.alder_pollen),
            pollenSnapshot(type: .birch, label: String(localized: "Birke"), values: weather.air.hourly?.birch_pollen),
            pollenSnapshot(type: .grass, label: String(localized: "Gräser"), values: weather.air.hourly?.grass_pollen),
            pollenSnapshot(type: .mugwort, label: String(localized: "Beifuß"), values: weather.air.hourly?.mugwort_pollen),
            pollenSnapshot(type: .ragweed, label: String(localized: "Ambrosia"), values: weather.air.hourly?.ragweed_pollen),
        ]
        .compactMap { $0 }
        .sorted {
            if $0.tier == $1.tier {
                return $0.value > $1.value
            }
            return $0.tier > $1.tier
        }
    }

    private var dominantPollen: PollenSnapshot? {
        currentPollen.first
    }

    private var dominantPollenSeverityColor: Color {
        dominantPollen?.color ?? .green
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                DetailSectionPicker(label: "Umweltdetails", selection: $selectedSection)

                TabView(selection: $selectedSection) {
                    ForEach(EnvironmentDetailSection.allCases) { section in
                        sectionPage(for: section)
                            .tag(section)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea(.container, edges: .bottom)
            }
            .navigationTitle("Umweltdetails")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close, action: dismiss.callAsFunction)
                }
            }
            .onChange(of: time) { _, _ in
                chartScrollSynchronizer.reset()
                chartTimelineVersion &+= 1
            }
        }
    }

    @ViewBuilder
    private func sectionPage(for section: EnvironmentDetailSection) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                sectionContent(for: section)
            }
            .padding()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    @ViewBuilder
    private func sectionContent(for section: EnvironmentDetailSection) -> some View {
        switch section {
        case .aqi:
            EnvironmentAirQualitySectionView(
                currentAQI: currentAQI,
                currentAQIBadge: currentAQI.map { LocalizedStringKey(aqiStatusKey(for: $0)) } ?? "Keine Daten",
                currentAQIColor: currentAQIColor,
                aqiComponents: aqiComponents,
                mainPollutant: mainPollutant,
                time: time,
                aqi: weather.air.hourly?.european_aqi ?? [],
                pm25: weather.air.hourly?.european_aqi_pm2_5 ?? [],
                pm10: weather.air.hourly?.european_aqi_pm10 ?? [],
                no2: weather.air.hourly?.european_aqi_no2 ?? [],
                o3: weather.air.hourly?.european_aqi_o3 ?? [],
                so2: weather.air.hourly?.european_aqi_so2 ?? [],
                maxTimeRange: maxTimeRange,
                referenceDate: referenceDate,
                timeZone: weather.forecast.locationTimeZone,
                initialChartScrollPosition: initialChartScrollPosition,
                chartScrollSynchronizer: chartScrollSynchronizer,
                chartTimelineVersion: chartTimelineVersion
            )
        case .uv:
            EnvironmentUVSectionView(
                currentUV: currentUV,
                currentUVBadge: currentUV.map { UVIndexCategory(uvIndex: $0).title } ?? "Keine Daten",
                currentUVColor: currentUVColor,
                riskTitle: currentUV.map { UVIndexCategory(uvIndex: $0).riskTitleKey } ?? "Keine Daten",
                riskBody: currentUV.map { UVIndexCategory(uvIndex: $0).riskBodyKey } ?? "Für die aktuelle Stunde liegen keine UV-Daten vor.",
                uvIndex: weather.air.hourly?.uv_index ?? [],
                time: time,
                maxTimeRange: maxTimeRange,
                referenceDate: referenceDate,
                timeZone: weather.forecast.locationTimeZone,
                initialChartScrollPosition: initialChartScrollPosition,
                chartScrollSynchronizer: chartScrollSynchronizer,
                chartTimelineVersion: chartTimelineVersion
            )
        case .pollen:
            EnvironmentPollenSectionView(
                currentPollen: currentPollen,
                dominantPollen: dominantPollen,
                dominantPollenSeverityColor: dominantPollenSeverityColor,
                time: time,
                alder: weather.air.hourly?.alder_pollen ?? [],
                birch: weather.air.hourly?.birch_pollen ?? [],
                grass: weather.air.hourly?.grass_pollen ?? [],
                mugwort: weather.air.hourly?.mugwort_pollen ?? [],
                ragweed: weather.air.hourly?.ragweed_pollen ?? [],
                maxTimeRange: maxTimeRange,
                referenceDate: referenceDate,
                timeZone: weather.forecast.locationTimeZone,
                initialChartScrollPosition: initialChartScrollPosition,
                chartScrollSynchronizer: chartScrollSynchronizer,
                chartTimelineVersion: chartTimelineVersion
            )
        }
    }

    private func currentValue(from values: [Double]?) -> Double? {
        guard let currentIndex, let values, currentIndex < values.count else { return nil }
        return values[currentIndex]
    }

    private func currentValue(from values: [Double?]?) -> Double? {
        guard let currentIndex, let values, currentIndex < values.count else { return nil }
        return values[currentIndex]
    }

    private func aqiComponentSnapshot(
        id: String,
        label: String,
        value: Double?,
        accentColor: Color,
        explanationBodyKey: String
    ) -> AQIComponentSnapshot {
        AQIComponentSnapshot(
            id: id,
            label: label,
            value: value,
            accentColor: accentColor,
            status: value.map(aqiStatusKey),
            statusColor: value.flatMap { EnvironmentMetric.forAQI(id: id, label: label, value: $0)?.color },
            explanationBodyKey: explanationBodyKey
        )
    }

    private func pollenSnapshot(type: PollenType, label: String, values: [Double?]?) -> PollenSnapshot? {
        guard let value = currentValue(from: values),
              let metric = EnvironmentMetric.forPollen(type: type, label: label, value: value) else { return nil }
        let tier = type.tier(for: value)

        return PollenSnapshot(
            id: label,
            label: label,
            value: value,
            tier: tier,
            tierLabel: pollenTierKey(tier),
            color: metric.color
        )
    }

    private func aqiStatusKey(for value: Double) -> String {
        EUAirQualityBand(value: value).statusKey
    }

    private func pollenTierKey(_ tier: PollenTier) -> String {
        switch tier {
        case .none:
            "Keine"
        case .low:
            "Gering"
        case .moderate:
            "Mäßig"
        case .high:
            "Hoch"
        case .veryHigh:
            "Sehr hoch"
        }
    }
}
