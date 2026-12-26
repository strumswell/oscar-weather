import CoreLocation
import Foundation
import SwiftUI

enum WeatherLoadingQuery: String, CaseIterable, Comparable {
    case forecast
    case airQuality
    case rainRadar
    case alerts

    var displayName: String {
        switch self {
        case .forecast:
            return "Forecast"
        case .airQuality:
            return "Air quality"
        case .rainRadar:
            return "Rain radar"
        case .alerts:
            return "Alerts"
        }
    }

    static func < (lhs: WeatherLoadingQuery, rhs: WeatherLoadingQuery) -> Bool {
        let lhsIndex = allCases.firstIndex(of: lhs) ?? allCases.endIndex
        let rhsIndex = allCases.firstIndex(of: rhs) ?? allCases.endIndex
        return lhsIndex < rhsIndex
    }
}

enum WeatherLoadState {
    case idle
    case loading
    case loaded
    case failed
}

@MainActor
@Observable
final class Weather {
    var isLoading: Bool = false
    var loadState: WeatherLoadState = .idle
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var refreshRequestedWhileBusy = false
    @ObservationIgnored private var queuedRefreshOnlyIfStale = true
    @ObservationIgnored private var forecastFetchedAt: Date?
    @ObservationIgnored private var forecastModel: ForecastModelPreference?
    @ObservationIgnored private var airFetchedAt: Date?
    @ObservationIgnored private var nameIsFromGPS = true
    @ObservationIgnored private var geocodedName = ""
    var loadingQueries: Set<WeatherLoadingQuery> = []
    var forecast: Operations.getForecast.Output.Ok.Body.jsonPayload
    var alerts: AlertResponse
    var air: Operations.getAirQuality.Output.Ok.Body.jsonPayload
    var time: Double
    var precipSeries: PrecipSeriesResponse?
    var cloudSeries: CloudSeriesResponse?
    var stations: [Components.Schemas.NearbyStation] = []
    @ObservationIgnored private var heldDataCoordinates: CLLocationCoordinate2D?
    @ObservationIgnored private(set) var refreshGeneration = 0
    @ObservationIgnored private(set) var alertsGeneration = 0
    var error: String = ""
    var lastUpdated: Date?
    var debug = false

    var hasContent: Bool {
        lastUpdated != nil
    }
    
    init() {
        time = 0
        forecast = Operations.getForecast.Output.Ok.Body.jsonPayload.init(
            latitude: 0.0,
            longitude: 0.0,
            current: .init(cloudcover: 0.0, time: 0.0, temperature: 20.0, windspeed: 0.0, wind_direction_10m: 0.0, weathercode: 0.0)
        )
        alerts = .oscar(.empty)
        air = Operations.getAirQuality.Output.Ok.Body.jsonPayload.init(latitude: 0, longitude: 0, hourly: nil)
        precipSeries = nil
    }
    
    func updateTime() {
        let dayBegin = self.forecast.hourly?.time.first ?? 0
        self.time = (Date.now.timeIntervalSince1970-dayBegin)/86400.0
    }

    func markLoading(_ query: WeatherLoadingQuery) {
        loadingQueries.insert(query)
    }

    func markFinished(_ query: WeatherLoadingQuery) {
        loadingQueries.remove(query)
    }

    func clearLoadingQueries() {
        loadingQueries.removeAll()
    }
}

extension Weather {
    private enum RadarOutcome {
        case fetched(PrecipSeriesResponse?)
        case failed
    }

    private enum CloudOutcome {
        case fetched(CloudSeriesResponse?)
        case failed
    }

    private enum UpdateResponse {
        case forecast(Operations.getForecast.Output.Ok.Body.jsonPayload)
        case airQuality(Operations.getAirQuality.Output.Ok.Body.jsonPayload?)
        case precipSeries(RadarOutcome)
        case cloudSeries(CloudOutcome)
    }

    private struct Fetched {
        let forecast: Operations.getForecast.Output.Ok.Body.jsonPayload
        let air: Operations.getAirQuality.Output.Ok.Body.jsonPayload?
        let radar: RadarOutcome
        let cloud: CloudOutcome
    }

    func refresh(
        location: Location,
        onlyIfStale: Bool = false,
        client: APIClient = .shared,
        locationService: LocationService = .shared
    ) async {
        guard !isRefreshing else {
            refreshRequestedWhileBusy = true
            queuedRefreshOnlyIfStale = queuedRefreshOnlyIfStale && onlyIfStale
            return
        }
        isRefreshing = true
        refreshGeneration += 1
        let generation = refreshGeneration
        defer {
            if refreshRequestedWhileBusy {
                let queuedOnlyIfStale = queuedRefreshOnlyIfStale
                refreshRequestedWhileBusy = false
                queuedRefreshOnlyIfStale = true
                Task { await refresh(location: location, onlyIfStale: queuedOnlyIfStale, client: client, locationService: locationService) }
            }
        }
        isLoading = true
        error = ""
        if loadState == .idle { loadState = .loading }
        clearLoadingQueries()
        defer {
            isRefreshing = false
            isLoading = false
            clearLoadingQueries()
        }

        let newPlace = await resolvePlace(of: location, locationService: locationService)
        let coordinates = location.coordinates
        if !onlyIfStale {
            forecastFetchedAt = nil
            airFetchedAt = nil
        }
        let model = SettingService.resolvedForecastModelPreference
        let samePlace = onlyIfStale && holdsData(for: coordinates)
        let reuseForecast = samePlace && model == forecastModel
            && forecastFetchedAt.map { Date.now.timeIntervalSince($0) < 10 * 60 } == true
        let reuseAir = samePlace && airFetchedAt.map { Date.now.timeIntervalSince($0) < 3 * 3600 } == true

        do {
            let fetched = try await fetchAll(
                coordinates: coordinates,
                client: client,
                reusedForecast: reuseForecast ? forecast : nil,
                reusedAir: reuseAir ? air : nil
            )
            applyFetched(fetched, coordinates: coordinates, location: location, locationService: locationService)
            let fresh = fetched.forecast.isFresh
            if !reuseForecast {
                forecastFetchedAt = fresh ? .now : nil
                forecastModel = model
            }
            if !reuseAir {
                airFetchedAt = fresh && fetched.air != nil ? .now : nil
                #if os(iOS)
                if fresh, let air = fetched.air {
                    WidgetCache.store(air, WidgetCache.key("air", coordinates))
                }
                #endif
            }
            try await loadAlertsAndStations(
                coordinates: coordinates, location: location, client: client, locationService: locationService,
                generation: generation)
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            self.error = error.localizedDescription
            if newPlace { lastUpdated = nil }
            if !hasContent { loadState = .failed }
        }
    }

    private func resolvePlace(of location: Location, locationService: LocationService) async -> Bool {
        locationService.update()
        let isGPS = locationService.city.getSelectedCity() == nil
        let previousName = location.name
        let info = await locationService.getPlacemarkInfo()
        location.coordinates = locationService.getCoordinates()
        geocodedName = info.name
        if !info.name.isEmpty || location.name.isEmpty || (isGPS && !nameIsFromGPS) {
            location.name = info.name
        }
        location.countryCode = info.countryCode
        let wasGPS = nameIsFromGPS
        nameIsFromGPS = isGPS
        return location.name != previousName && !(previousName.isEmpty && isGPS && wasGPS)
    }

    private func fetchAll(
        coordinates: CLLocationCoordinate2D,
        client: APIClient,
        reusedForecast: Operations.getForecast.Output.Ok.Body.jsonPayload?,
        reusedAir: Operations.getAirQuality.Output.Ok.Body.jsonPayload?
    ) async throws -> Fetched {
        var forecastResponse = reusedForecast
        var airQualityResponse = reusedAir
        var radarOutcome: RadarOutcome = .failed
        var cloudOutcome: CloudOutcome = .failed

        try await withThrowingTaskGroup(of: UpdateResponse.self) { group in
            if reusedForecast == nil {
                markLoading(.forecast)
                group.addTask {
                    .forecast(try await client.getForecast(coordinates: coordinates))
                }
            }

            if reusedAir == nil {
                markLoading(.airQuality)
                group.addTask {
                    do { return .airQuality(try await client.getAirQuality(coordinates: coordinates)) }
                    catch {
                        if Task.isCancelled { throw error }
                        return .airQuality(nil)
                    }
                }
            }

            markLoading(.rainRadar)
            group.addTask {
                do { return .precipSeries(.fetched(try await client.getRadarSeries(coordinates: coordinates))) }
                catch { return .precipSeries(.failed) }
            }

            group.addTask {
                do { return .cloudSeries(.fetched(try await client.getCloudSeries(coordinates: coordinates))) }
                catch { return .cloudSeries(.failed) }
            }

            for try await response in group {
                switch response {
                case .forecast(let response):
                    forecastResponse = response
                    markFinished(.forecast)
                case .airQuality(let response):
                    airQualityResponse = response
                    markFinished(.airQuality)
                case .precipSeries(let outcome):
                    radarOutcome = outcome
                    markFinished(.rainRadar)
                case .cloudSeries(let outcome):
                    cloudOutcome = outcome
                }
            }
        }

        guard let forecastResponse else {
            throw URLError(.badServerResponse)
        }
        return Fetched(forecast: forecastResponse, air: airQualityResponse, radar: radarOutcome, cloud: cloudOutcome)
    }

    private func applyFetched(
        _ fetched: Fetched,
        coordinates: CLLocationCoordinate2D,
        location: Location,
        locationService: LocationService
    ) {
        let samePlace = holdsData(for: coordinates)
        forecast = fetched.forecast
        if let airQualityResponse = fetched.air {
            air = airQualityResponse
        } else if !samePlace {
            air = Operations.getAirQuality.Output.Ok.Body.jsonPayload.init(latitude: 0, longitude: 0, hourly: nil)
        }
        if case .fetched(let value) = fetched.radar {
            precipSeries = value
        } else if !samePlace {
            precipSeries = nil
        }
        if case .fetched(let value) = fetched.cloud {
            cloudSeries = value
        } else if !samePlace {
            cloudSeries = nil
        }
        if !samePlace {
            alerts = .oscar(.empty)
            stations = []
            #if os(watchOS)
            location.name = geocodedName
            #endif
        }
        heldDataCoordinates = coordinates
        updateTime()
        lastUpdated = .now
        loadState = .loaded
        isLoading = false

        if let airQualityResponse = fetched.air, locationService.knownCoordinates() != nil {
            let snapshot = WeatherSnapshot(
                forecast: fetched.forecast,
                air: airQualityResponse,
                precipSeries: precipSeries,
                coordinates: CodableCoordinate(LocationService.outboundCoordinate(coordinates)),
                locationName: location.name,
                savedAt: fetched.forecast.isFresh
                    ? .now : Date(timeIntervalSince1970: fetched.forecast.current?.time ?? 0)
            )
            Task.detached {
                WeatherSnapshotStore.save(snapshot)
            }
        }
    }

    func awaitAlerts(newerThan generation: Int, timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while alertsGeneration <= generation {
            guard ContinuousClock.now < deadline else { return false }
            do {
                try await Task.sleep(for: .milliseconds(250))
            } catch {
                return false
            }
        }
        return true
    }

    private func holdsData(for coordinates: CLLocationCoordinate2D) -> Bool {
        heldDataCoordinates.map {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude)
                .distance(from: CLLocation(latitude: coordinates.latitude, longitude: coordinates.longitude)) < 1_000
        } ?? false
    }

    private func loadAlertsAndStations(
        coordinates: CLLocationCoordinate2D,
        location: Location,
        client: APIClient,
        locationService: LocationService,
        generation: Int
    ) async throws {
        markLoading(.alerts)
        var countryCode = location.countryCode
        if countryCode == nil {
            countryCode = await locationService.countryCode(at: coordinates)
        }
        do {
            alerts = try await client.getAlerts(
                coordinates: coordinates,
                countryCode: countryCode
            )
            alertsGeneration = generation
        } catch is CancellationError {
            throw CancellationError()
        } catch {}
        markFinished(.alerts)

        do {
            stations = try await client.getNearbyStations(coordinates: coordinates)
        } catch is CancellationError {
            throw CancellationError()
        } catch {}
    }

    func apply(snapshot: WeatherSnapshot, location: Location) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            forecast = snapshot.forecast
            air = snapshot.air
            precipSeries = snapshot.precipSeries
            heldDataCoordinates = snapshot.coordinates.coordinate
            updateTime()
            lastUpdated = snapshot.savedAt
            location.coordinates = snapshot.coordinates.coordinate
            location.name = snapshot.locationName
        }
        loadState = .loaded
    }

    static var mock: Weather {
        let mockWeather = Weather()
        
        let hourlyTimeInterval: TimeInterval = 3600
        let hourlyStartTime = Calendar.current.startOfDay(for: .now).timeIntervalSince1970
        let hourlyTimes = (0..<36).map { hourlyStartTime + Double($0) * hourlyTimeInterval }
        
        mockWeather.forecast = Operations.getForecast.Output.Ok.Body.jsonPayload(
            latitude: 51.34,
            longitude: 12.379999,
            elevation: 109.0,
            generationtime_ms: 1.9611120223999023,
            utc_offset_seconds: 7200,
            timezone_abbreviation: "CEST",
            hourly: Operations.getForecast.Output.Ok.Body.jsonPayload.hourlyPayload(
                time: hourlyTimes,
                temperature_2m: (0..<36).map { 22 - 6 * cos(Double($0 - 2) / 24 * 2 * .pi) },
                relativehumidity_2m: (0..<36).map { 70.0 + Double($0 % 12) },
                apparent_temperature: (0..<36).map { 21 - 6 * cos(Double($0 - 2) / 24 * 2 * .pi) },
                pressure_msl: (0..<36).map { _ in 1019.0 + Double.random(in: -1...1) },
                cloudcover: (0..<36).map { _ in Double.random(in: 0...100) },
                windspeed_10m: (0..<36).map { _ in Double.random(in: 5...15) },
                winddirection_10m: (0..<36).map { _ in Double.random(in: 0...360) },
                precipitation: (0..<36).map { _ in Double.random(in: 0...0.5) },
                weathercode: (0..<36).map { _ in Double(Int.random(in: 0...3)) },
                is_day: (0..<36).map { $0 % 24 < 16 ? 1.0 : 0.0 }
            ),
            daily: Components.Schemas.DailyResponse(
                time: (0..<12).map { hourlyStartTime + Double($0 * 86400) },
                temperature_2m_max: [28.0, 29.5, 27.8, 26.3, 30.1, 24.6, 22.9, 25.4, 27.2, 28.8, 26.1, 23.7],
                temperature_2m_min: [14.8, 16.2, 15.5, 13.9, 17.3, 15.1, 12.8, 13.6, 15.9, 16.4, 14.2, 12.5],
                precipitation_sum: [0.0, 2.5, 0.8, 0.0, 5.2, 7.4, 1.1, 0.0, 0.0, 0.3, 3.9, 6.0],
                precipitation_probability_max: [0, 30, 20, 10, 60, 80, 35, 5, 0, 15, 55, 70],
                weathercode: [2.0, 3.0, 1.0, 0.0, 3.0, 61.0, 2.0, 0.0, 1.0, 2.0, 61.0, 63.0],
                sunrise: (0..<12).map { hourlyStartTime + 21600 + Double($0 * 86400) },
                sunset: (0..<12).map { hourlyStartTime + 64800 + Double($0 * 86400) }
            ),
            current: Components.Schemas.CurrentWeather(
                cloudcover: 45.0,
                time: hourlyStartTime,
                temperature: 22.5,
                windspeed: 10.0,
                wind_direction_10m: 180.0,
                weathercode: 1.0,
                precipitation: 0.0,
                is_day: 1.0
            )
        )
        
        mockWeather.time = 0.5
        mockWeather.alerts = .oscar(.empty)
        mockWeather.air = Operations.getAirQuality.Output.Ok.Body.jsonPayload(latitude: 51.34, longitude: 12.379999, hourly: nil)
        mockWeather.precipSeries = nil

        return mockWeather
    }
}
