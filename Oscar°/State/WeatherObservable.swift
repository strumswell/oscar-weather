import CoreLocation
import Foundation
import OSLog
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
    typealias ForecastPayload = Operations.getForecast.Output.Ok.Body.jsonPayload
    typealias AirPayload = Operations.getAirQuality.Output.Ok.Body.jsonPayload

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Oscar", category: "Weather")

    var isLoading: Bool = false
    var loadState: WeatherLoadState = .idle
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var refreshRequestedWhileBusy = false
    @ObservationIgnored private var queuedRefreshOnlyIfStale = true
    @ObservationIgnored private var rawForecast = ForecastPayload(latitude: 0, longitude: 0)
    @ObservationIgnored private(set) var forecastFetchedAt: Date?
    @ObservationIgnored private var forecastModel: ForecastModelPreference?
    @ObservationIgnored private var forecastCoordinates: CLLocationCoordinate2D?
    @ObservationIgnored private(set) var airFetchedAt: Date?
    @ObservationIgnored private var airCoordinates: CLLocationCoordinate2D?
    @ObservationIgnored private var nameIsFromGPS = true
    @ObservationIgnored private var geocodedName = ""
    var loadingQueries: Set<WeatherLoadingQuery> = []
    var forecast = ForecastPayload(latitude: 0, longitude: 0)
    private(set) var outdatedDataTime: Date?
    var alerts: AlertResponse
    var air = AirPayload(latitude: 0, longitude: 0)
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
        alerts = .oscar(.empty)
        precipSeries = nil
    }
    
    func setForecast(_ raw: ForecastPayload) {
        rawForecast = raw
        forecast = raw.synced(to: .now)
        let outdated = raw.dataTime.flatMap { DeviceClock.now.timeIntervalSince($0) > 2 * 3600 ? $0 : nil }
        outdatedDataTime = outdated
    }

    func updateNow() {
        setForecast(rawForecast)
    }

    func keepUpdating(at location: Location) async {
        while !Task.isCancelled {
            updateNow()
            try? await Task.sleep(for: .seconds(5 * 60))
            if !Task.isCancelled, !Self.isRecent(forecastFetchedAt, within: 30 * 60) {
                await Task { await refresh(location: location, onlyIfStale: true) }.value
            }
        }
    }

    var outdatedText: String? {
        guard let outdatedDataTime else { return nil }
        let timeZone = forecast.locationTimeZone
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var time = SettingService.formattedTime(outdatedDataTime, timeZone: timeZone)
        if !calendar.isDate(outdatedDataTime, inSameDayAs: DeviceClock.now) {
            time = SettingService.formattedShortWeekday(outdatedDataTime, timeZone: timeZone) + " " + time
        }
        return String(localized: "Stand \(time)", comment: "Widget: Daten von HH:MM")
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
        case forecast(ForecastPayload)
        case airQuality(AirPayload?)
        case precipSeries(RadarOutcome)
        case cloudSeries(CloudOutcome)
    }

    private struct Fetched {
        let forecast: ForecastPayload
        let air: AirPayload?
        let radar: RadarOutcome
        let cloud: CloudOutcome
    }

    func refresh(
        location: Location,
        onlyIfStale: Bool = false,
        client: APIClient = .shared,
        locationService: LocationService = .shared
    ) async {
        updateNow()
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
        let model = SettingService.resolvedForecastModelPreference
        let reuseForecast = onlyIfStale && canReuseForecast(at: coordinates, model: model)
        let reuseAir = onlyIfStale && canReuseAir(at: coordinates)

        do {
            let fetched = try await fetchAll(
                coordinates: coordinates,
                client: client,
                reusedForecast: reuseForecast ? rawForecast : nil,
                reusedAir: reuseAir ? air : nil
            )
            if !reuseForecast {
                forecastFetchedAt = Self.fetchTime(of: fetched.forecast)
                forecastModel = model
                forecastCoordinates = coordinates
                #if DEBUG
                Self.logDifference(in: fetched.forecast)
                #endif
            }
            if !reuseAir {
                let airIsCurrent = (reuseForecast || fetched.forecast.isFresh)
                    && fetched.air.map { Self.startsToday($0, in: fetched.forecast.locationTimeZone) } == true
                airFetchedAt = airIsCurrent ? .now : nil
                airCoordinates = coordinates
                #if os(iOS)
                if airIsCurrent, let air = fetched.air {
                    WidgetCache.store(air, WidgetCache.key("air2", coordinates))
                }
                #endif
            }
            applyFetched(fetched, coordinates: coordinates, location: location, locationService: locationService)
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
        reusedForecast: ForecastPayload?,
        reusedAir: AirPayload?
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
        let samePlace = Self.isNear(heldDataCoordinates, coordinates)
        setForecast(fetched.forecast)
        if let airQualityResponse = fetched.air {
            air = airQualityResponse
        } else if !samePlace {
            air = AirPayload(latitude: 0, longitude: 0)
        }
        if outdatedDataTime == nil, !Self.startsToday(air, in: forecast.locationTimeZone) {
            air = AirPayload(latitude: 0, longitude: 0)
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

        if locationService.knownCoordinates() != nil {
            let snapshot = WeatherSnapshot(
                forecast: fetched.forecast,
                air: air,
                precipSeries: precipSeries,
                coordinates: CodableCoordinate(LocationService.outboundCoordinate(forecastCoordinates ?? coordinates)),
                locationName: location.name,
                savedAt: forecastFetchedAt ?? .distantPast,
                forecastFetchedAt: forecastFetchedAt,
                forecastModel: forecastModel,
                airFetchedAt: airFetchedAt,
                airCoordinates: airCoordinates.map { CodableCoordinate(LocationService.outboundCoordinate($0)) }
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

    func canReuseForecast(at coordinates: CLLocationCoordinate2D, model: ForecastModelPreference) -> Bool {
        model == forecastModel
            && Self.isNear(forecastCoordinates, coordinates)
            && Self.isRecent(forecastFetchedAt, within: 30 * 60)
            && rawForecast.dayIndex(at: DeviceClock.now) == 0
    }

    func canReuseAir(at coordinates: CLLocationCoordinate2D) -> Bool {
        Self.isNear(airCoordinates, coordinates)
            && Self.isRecent(airFetchedAt, within: 6 * 3600)
            && Self.startsToday(air, in: rawForecast.locationTimeZone)
    }

    private static func isNear(_ held: CLLocationCoordinate2D?, _ coordinates: CLLocationCoordinate2D) -> Bool {
        held.map {
            CLLocation(latitude: $0.latitude, longitude: $0.longitude)
                .distance(from: CLLocation(latitude: coordinates.latitude, longitude: coordinates.longitude)) < 1_000
        } ?? false
    }

    private static func isRecent(_ fetchedAt: Date?, within limit: TimeInterval) -> Bool {
        fetchedAt.map { (0..<limit).contains(Date.now.timeIntervalSince($0)) } ?? false
    }

    static func fetchTime(of forecast: ForecastPayload) -> Date? {
        forecast.isFresh ? .now : forecast.dataTime?.addingTimeInterval(-DeviceClock.offset)
    }

    static func startsToday(_ air: AirPayload, in timeZone: TimeZone, now: Date = DeviceClock.now) -> Bool {
        guard let first = air.hourly?.time?.first else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.isDate(Date(timeIntervalSince1970: first + 3600), inSameDayAs: now)
    }

    #if DEBUG
    private static func logDifference(in raw: ForecastPayload) {
        guard raw.isFresh, let current = raw.current else { return }
        let calculated = raw.synced(to: .now).current
        guard calculated?.temperature != current.temperature
            || calculated?.weathercode != current.weathercode
            || calculated?.is_day != current.is_day else { return }
        logger.notice("Calculated now \(String(describing: calculated), privacy: .public) differs from \(String(describing: current), privacy: .public)")
    }
    #endif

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
            setForecast(snapshot.forecast)
            forecastFetchedAt = snapshot.forecastFetchedAt
            forecastModel = snapshot.forecastModel
            forecastCoordinates = snapshot.coordinates.coordinate
            air = snapshot.air
            airFetchedAt = snapshot.airFetchedAt
            airCoordinates = (snapshot.airCoordinates ?? snapshot.coordinates).coordinate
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
        
        mockWeather.setForecast(ForecastPayload(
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
        ))
        
        mockWeather.time = 0.5
        mockWeather.alerts = .oscar(.empty)
        mockWeather.air = AirPayload(latitude: 51.34, longitude: 12.379999)
        mockWeather.precipSeries = nil

        return mockWeather
    }
}
