// Values below the temperature that come from a weather station.

import Foundation
import Testing
@testable import Oscar_

@MainActor
@Suite(.serialized)
struct HeadMetricStationTests {
    private func station(_ id: String, km: Double, current: Components.Schemas.StationReading,
                         rain: Double? = nil) -> Components.Schemas.NearbyStation {
        .init(id: id, name: id, source: "dwd", latitude: 51, longitude: 12, distance_km: km, bearing_deg: 0,
              last_report_at: .now, current: current, precipitation_24h_mm: rain, history: [])
    }

    private var near: Components.Schemas.NearbyStation {
        station("near", km: 1, current: .init(time: .now, temperature_c: 4.1, humidity_pct: 81))
    }

    private var far: Components.Schemas.NearbyStation {
        station("far", km: 6, current: .init(time: .now, temperature_c: 3.8, wind_speed_ms: 5, wind_direction_deg: 240), rain: 5.8)
    }

    private func withCleanSettings(_ body: (SettingService) throws -> Void) rethrows {
        let settings = SettingService.shared
        let saved = (settings.headMetricOrderRaw, settings.shownHeadMetricsRaw, settings.favoriteStationIDs, settings.chosenStationIDs)
        defer {
            settings.headMetricOrderRaw = saved.0
            settings.shownHeadMetricsRaw = saved.1
            settings.favoriteStationIDs = saved.2
            settings.chosenStationIDs = saved.3
        }
        settings.headMetricOrderRaw = nil
        settings.shownHeadMetricsRaw = nil
        settings.favoriteStationIDs = []
        settings.chosenStationIDs = []
        try body(settings)
    }

    @Test
    func missingStationValuesStayEmpty() {
        withCleanSettings { settings in
            let weather = Weather()
            weather.stations = [near, far]
            #expect(HeadMetric.stationHumidity.value(in: weather) == 81.formatted(.percent))
            #expect(HeadMetric.stationWind.value(in: weather) == nil)
            #expect(HeadMetric.stationRain.value(in: weather) == nil)

            weather.chooseStation("far")
            #expect(HeadMetric.stationWind.value(in: weather) == settings.units.windString(18))
            #expect(HeadMetric.stationRain.value(in: weather) == settings.units.precipitationString(5.8))
            #expect(HeadMetric.stationHumidity.value(in: weather) == nil)
        }
    }

    @Test
    func chosenStationWinsOverFavoriteAndNearest() {
        withCleanSettings { settings in
            let weather = Weather()
            weather.stations = [near, far]
            #expect(weather.headStation?.id == "near")
            settings.favoriteStationIDs = ["far"]
            #expect(weather.headStation?.id == "far")
            weather.chooseStation("near")
            #expect(weather.headStation?.id == "near")
            weather.chooseStation(nil)
            #expect(weather.headStation?.id == "far")
        }
    }

    @Test
    func choosingKeepsChoicesForOtherPlaces() {
        withCleanSettings { settings in
            let weather = Weather()
            weather.stations = [near, far]
            settings.chosenStationIDs = ["elsewhere", "near"]
            weather.chooseStation("far")
            #expect(settings.chosenStationIDs == ["elsewhere", "far"])
            weather.chooseStation(nil)
            #expect(settings.chosenStationIDs == ["elsewhere"])
        }
    }

    @Test
    func storedOrderIsSplitIntoForecastAndStations() {
        withCleanSettings { settings in
            settings.headMetricOrderRaw = ["measured", "wind", "cloudCover"]
            settings.shownHeadMetricsRaw = ["measured", "wind", "cloudCover"]
            #expect(settings.headMetrics == [.wind, .cloudCover, .measured])
            #expect(Set(settings.headMetricOrder) == Set(HeadMetric.allCases))
        }
    }

    @Test
    func movingStaysInsideItsSection() {
        withCleanSettings { settings in
            let forecast = HeadMetric.allCases.filter { $0.source == .forecast }
            #expect(settings.headMetricOrder == HeadMetric.allCases)
            settings.moveHeadMetrics(in: .station, from: [3], to: 0)
            #expect(Array(settings.headMetricOrder.prefix(forecast.count)) == forecast)
            #expect(settings.headMetricOrder[forecast.count] == .stationPressure)
            settings.moveHeadMetrics(in: .forecast, from: [0], to: 2)
            #expect(Array(settings.headMetricOrder.prefix(2)) == [.wind, .cloudCover])
            #expect(settings.headMetricOrder[forecast.count] == .stationPressure)
        }
    }
}
