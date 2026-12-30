import CoreLocation
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Synchronization
import Testing
@testable import Oscar_

struct WeatherSnapshotCoordinateTests {
    @Test
    func canonicalCoordinatesMatchSubPrecisionMovement() {
        let snapshot = CodableCoordinate(
            CLLocationCoordinate2D(latitude: 51.3397, longitude: 12.3731)
        )

        #expect(WeatherSnapshotStore.coordinatesMatch(
            snapshot: snapshot,
            current: CLLocationCoordinate2D(latitude: 51.33971, longitude: 12.37312)
        ))
    }

    @Test
    func movementInsideTheAreaStillMatches() {
        let snapshot = CodableCoordinate(
            CLLocationCoordinate2D(latitude: 51.3397, longitude: 12.3731)
        )

        #expect(WeatherSnapshotStore.coordinatesMatch(
            snapshot: snapshot,
            current: CLLocationCoordinate2D(latitude: 51.35, longitude: 12.38)
        ))
    }

    @Test
    func distantLocationDoesNotMatch() {
        let snapshot = CodableCoordinate(
            CLLocationCoordinate2D(latitude: 51.3397, longitude: 12.3731)
        )

        #expect(!WeatherSnapshotStore.coordinatesMatch(
            snapshot: snapshot,
            current: CLLocationCoordinate2D(latitude: 51.0504, longitude: 13.7373)
        ))
    }
}

struct PersistentCacheTests {
    @Test
    func staleResponseIsReturnedAfterNetworkFailure() async throws {
        let directory = try temporaryDirectory()
        let store = CacheStore(cacheDirectory: directory)
        let middleware = CachingMiddleware(cacheTime: -1, cacheStore: store)
        let request = HTTPRequest(
            method: .get,
            scheme: nil,
            authority: nil,
            path: "/forecast"
        )
        let baseURL = try #require(URL(string: "https://example.com"))

        _ = try await middleware.intercept(
            request,
            body: nil,
            baseURL: baseURL,
            operationID: "forecast"
        ) { _, _, _ in
            (HTTPResponse(status: .ok), HTTPBody(Data("last known good".utf8)))
        }

        let (_, fallbackBody) = try await middleware.intercept(
            request,
            body: nil,
            baseURL: baseURL,
            operationID: "forecast"
        ) { _, _, _ in
            throw URLError(.notConnectedToInternet)
        }
        let fallbackData = try await Data(
            collecting: #require(fallbackBody),
            upTo: 1_024
        )
        #expect(String(decoding: fallbackData, as: UTF8.self) == "last known good")
    }

    @Test
    func staleResponseIsReturnedAfterServerFailure() async throws {
        let directory = try temporaryDirectory()
        let store = CacheStore(cacheDirectory: directory)
        let middleware = CachingMiddleware(cacheTime: -1, cacheStore: store)
        let request = HTTPRequest(method: .get, scheme: nil, authority: nil, path: "/forecast")
        let baseURL = try #require(URL(string: "https://example.com"))

        _ = try await middleware.intercept(
            request,
            body: nil,
            baseURL: baseURL,
            operationID: "forecast"
        ) { _, _, _ in
            (HTTPResponse(status: .ok), HTTPBody(Data("cached".utf8)))
        }

        let (response, fallbackBody) = try await middleware.intercept(
            request,
            body: nil,
            baseURL: baseURL,
            operationID: "forecast"
        ) { _, _, _ in
            (HTTPResponse(status: .internalServerError), nil)
        }
        let fallbackData = try await Data(
            collecting: #require(fallbackBody),
            upTo: 1_024
        )
        #expect(response.status == .ok)
        #expect(String(decoding: fallbackData, as: UTF8.self) == "cached")
    }

    @Test
    func staleResponseIsNotServedWhenDisabled() async throws {
        let store = CacheStore(cacheDirectory: try temporaryDirectory())
        let middleware = CachingMiddleware(cacheTime: -1, cacheStore: store, servesStale: false)
        let request = HTTPRequest(method: .get, scheme: nil, authority: nil, path: "/forecast")
        let baseURL = try #require(URL(string: "https://example.com"))
        _ = try await middleware.intercept(request, body: nil, baseURL: baseURL, operationID: "forecast") { _, _, _ in
            (HTTPResponse(status: .ok), HTTPBody(Data("cached".utf8)))
        }

        let (response, _) = try await middleware.intercept(
            request, body: nil, baseURL: baseURL, operationID: "forecast"
        ) { _, _, _ in
            (HTTPResponse(status: .internalServerError), nil)
        }
        #expect(response.status == .internalServerError)
        await #expect(throws: URLError.self) {
            try await middleware.intercept(request, body: nil, baseURL: baseURL, operationID: "forecast") { _, _, _ in
                throw URLError(.notConnectedToInternet)
            }
        }
    }

    @Test
    func onlyNetworkResponsesSetTheClockOffset() async throws {
        let offsets = Mutex<[TimeInterval]>([])
        let store = CacheStore(cacheDirectory: try temporaryDirectory())
        let middleware = CachingMiddleware(cacheTime: 60, cacheStore: store) { offset in
            offsets.withLock { $0.append(offset) }
        }
        let request = HTTPRequest(method: .get, scheme: nil, authority: nil, path: "/forecast")
        let baseURL = try #require(URL(string: "https://example.com"))
        for _ in 0..<2 {
            _ = try await middleware.intercept(request, body: nil, baseURL: baseURL, operationID: "forecast") { _, _, _ in
                let headers: HTTPFields = [.date: "Tue, 29 Dec 2020 00:26:36 GMT"]
                return (HTTPResponse(status: .ok, headerFields: headers), HTTPBody(Data("cached".utf8)))
            }
        }
        #expect(offsets.withLock { $0.count } == 1)
        #expect(offsets.withLock { $0.first ?? 0 } < -86_400)
    }

    @Test
    func responseFromTheFutureIsFetchedAgain() async throws {
        let store = CacheStore(cacheDirectory: try temporaryDirectory())
        let request = HTTPRequest(method: .get, scheme: nil, authority: nil, path: "/forecast")
        let baseURL = try #require(URL(string: "https://example.com"))
        await store.set(
            "GET https://example.com/forecast",
            value: (.now.addingTimeInterval(3_600), HTTPResponse(status: .ok), Data("future".utf8))
        )
        let (_, body) = try await CachingMiddleware(cacheTime: 60, cacheStore: store).intercept(
            request, body: nil, baseURL: baseURL, operationID: "forecast"
        ) { _, _, _ in
            (HTTPResponse(status: .ok), HTTPBody(Data("fetched".utf8)))
        }
        let data = try await Data(collecting: #require(body), upTo: 1_024)
        #expect(String(decoding: data, as: UTF8.self) == "fetched")
    }

    @Test
    func widgetCacheIgnoresAFetchTimeInTheFuture() async throws {
        let key = "test_" + UUID().uuidString
        WidgetCache.store(1, key, fetchedAt: .now.addingTimeInterval(3_600))
        let refetched = try await WidgetCache.fetch(key, maxAge: 600) { 2 }
        let reused = try await WidgetCache.fetch(key, maxAge: 600) { 3 }
        #expect(refetched.value == 2)
        #expect(reused.value == 2)

        WidgetCache.store(1, key, fetchedAt: .now.addingTimeInterval(3_600))
        await #expect(throws: URLError.self) {
            try await WidgetCache.fetch(key) { () async throws -> Int in throw URLError(.notConnectedToInternet) }
        }
    }

    @Test
    func persistedResponseLoadsLazilyInANewStore() async throws {
        let directory = try temporaryDirectory()
        let firstStore = CacheStore(cacheDirectory: directory)
        let response = HTTPResponse(status: .ok)
        let body = Data("cached forecast".utf8)
        await firstStore.set("forecast-key", value: (.now, response, body))

        let relaunchedStore = CacheStore(cacheDirectory: directory)
        let cached = await relaunchedStore.get("forecast-key")

        #expect(cached?.1.status == .ok)
        #expect(cached?.2 == body)
    }

    @Test
    func expiredResponseIsRejectedAndRemoved() async throws {
        let directory = try temporaryDirectory()
        let writer = CacheStore(
            cacheDirectory: directory,
            persistentEntryLifetime: 1
        )
        await writer.set(
            "expired-key",
            value: (.now.addingTimeInterval(-60), HTTPResponse(status: .ok), Data("old".utf8))
        )

        let reader = CacheStore(
            cacheDirectory: directory,
            persistentEntryLifetime: 1
        )
        #expect(await reader.get("expired-key") == nil)
        #expect((try FileManager.default.contentsOfDirectory(atPath: directory.path)).isEmpty)
    }

    @Test
    func corruptMetadataFailsSafely() async throws {
        let directory = try temporaryDirectory()
        let writer = CacheStore(cacheDirectory: directory)
        await writer.set(
            "corrupt-key",
            value: (.now, HTTPResponse(status: .ok), Data("body".utf8))
        )
        let metadata = try #require(
            FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            ).first(where: { $0.pathExtension == "json" })
        )
        try Data("not json".utf8).write(to: metadata, options: .atomic)

        let reader = CacheStore(cacheDirectory: directory)
        #expect(await reader.get("corrupt-key") == nil)
        #expect((try FileManager.default.contentsOfDirectory(atPath: directory.path)).isEmpty)
    }

    @Test
    func maintenanceKeepsOnlyNewestEntries() async throws {
        let directory = try temporaryDirectory()
        let store = CacheStore(cacheDirectory: directory, maxEntryCount: 2)
        let response = HTTPResponse(status: .ok)
        await store.set("oldest", value: (.now.addingTimeInterval(-30), response, Data("1".utf8)))
        await store.set("middle", value: (.now.addingTimeInterval(-20), response, Data("2".utf8)))
        await store.set("newest", value: (.now.addingTimeInterval(-10), response, Data("3".utf8)))
        await store.performPersistentMaintenance()

        let reader = CacheStore(cacheDirectory: directory, maxEntryCount: 2)
        #expect(await reader.get("oldest") == nil)
        #expect(await reader.get("middle") != nil)
        #expect(await reader.get("newest") != nil)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "OscarOfflineCacheTests")
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

struct DeviceClockTests {
    private let serverTime = Date(timeIntervalSince1970: 1_798_503_996)
    private let headers: HTTPFields = [.date: "Tue, 29 Dec 2026 00:26:36 GMT"]

    @Test(arguments: [(0.0, 0.0), (299, 0), (-299, 0), (7_200, -7_200), (-86_400, 86_400)])
    func offsetCountsOnlyAboveFiveMinutes(deviceError: TimeInterval, expected: TimeInterval) {
        let deviceTime = serverTime.addingTimeInterval(deviceError)
        #expect(DeviceClock.measuredOffset(from: headers, sentAt: deviceTime, at: deviceTime) == expected)
    }

    @Test
    func agedOrUnreadableDatesAreIgnored() {
        var aged = headers
        aged[.age] = "7200"
        #expect(DeviceClock.measuredOffset(from: aged, sentAt: .now) == nil)
        #expect(DeviceClock.measuredOffset(from: [.date: "yesterday"], sentAt: .now) == nil)
        #expect(DeviceClock.measuredOffset(from: [:], sentAt: .now) == nil)
    }

    @Test(arguments: [(59.0, true), (61, false), (1_500, false), (-1, false)])
    func lateResponsesDoNotMoveTheClock(delay: TimeInterval, counts: Bool) {
        let received = serverTime.addingTimeInterval(delay)
        let offset = DeviceClock.measuredOffset(from: headers, sentAt: serverTime, at: received)
        #expect((offset != nil) == counts)
    }
}

struct SyncedForecastTests {
    private typealias Payload = Operations.getForecast.Output.Ok.Body.jsonPayload
    private let start = 1_798_502_400.0

    private func payload(utcOffset: Int = 0) -> Payload {
        let slots = 8
        return Payload(
            utc_offset_seconds: utcOffset,
            timezone: "GMT",
            hourly: .init(
                time: (0..<6).map { start + Double($0) * 3_600 },
                temperature_2m: [0, 10, 20, 30, 40, 50],
                cloudcover: [0, 100, 0, 0, 0, 0],
                windspeed_10m: [10, 20, 30, 40, 50, 60],
                winddirection_10m: [350, 10, 20, 30, 40, 50],
                precipitation: [0, 4, 8, 0, 0, 0],
                weathercode: [0, 1, 2, 3, 45, 48],
                is_day: [0, 0, 1, 1, 1, 0]
            ),
            minutely_15: .init(
                time: (0..<slots).map { start + Double($0) * 900 },
                temperature_2m: (0..<slots).map { 100 + Double($0) },
                weathercode: (0..<slots).map { 60 + Double($0) },
                precipitation: (0..<slots).map { Double($0) / 10 }
            )
        )
    }

    private func current(_ payload: Payload, _ seconds: Double) -> Components.Schemas.CurrentWeather? {
        payload.synced(to: Date(timeIntervalSince1970: start + seconds), clockOffset: 0).current
    }

    @Test
    func slotIsValidForExactlyFifteenMinutes() {
        #expect(current(payload(), 899)?.temperature == 100)
        #expect(current(payload(), 900)?.temperature == 101)
        #expect(current(payload(), 900)?.time == start + 900)
        #expect(current(payload(), 900)?.precipitation == 0.1)
        #expect(current(payload(), 900)?.weathercode == 61)
    }

    @Test
    func windAndCloudsComeFromTheHours() {
        let current = current(payload(), 1_800)
        #expect(current?.windspeed == 15)
        #expect(current?.cloudcover == 50)
        #expect(current?.wind_direction_10m == 10)
    }

    @Test
    func missingOrNullSlotFallsBackToTheHours() {
        var forecast = payload()
        forecast.minutely_15?.temperature_2m?[2] = nil
        forecast.minutely_15?.weathercode?[1] = nil
        forecast.minutely_15?.precipitation?[2] = nil
        #expect(current(forecast, 1_800)?.temperature == 5)
        #expect(current(forecast, 1_800)?.weathercode == 62)
        #expect(current(forecast, 900)?.weathercode == 0)
        #expect(current(forecast, 1_800)?.precipitation == 1)
        #expect(current(forecast, 2 * 3_600)?.temperature == 20)
        #expect(current(forecast, 2 * 3_600)?.precipitation == 2)
        #expect(current(forecast, 2.5 * 3_600)?.temperature == 25)
    }

    @Test
    func shortenedArraysAreSafe() {
        var forecast = payload()
        forecast.minutely_15?.temperature_2m = [100]
        forecast.minutely_15?.weathercode = []
        forecast.hourly?.windspeed_10m = [10]
        #expect(current(forecast, 900)?.temperature == 2.5)
        #expect(current(forecast, 900)?.weathercode == 0)
        forecast.hourly?.temperature_2m = [0]
        #expect(current(forecast, 900) == nil)
        forecast.hourly = nil
        #expect(current(forecast, 0) == nil)
    }

    @Test
    func datesOutsideTheDataHaveNoCurrent() {
        #expect(current(payload(), 5 * 3_600)?.temperature == 50)
        #expect(current(payload(), 5 * 3_600 + 900) == nil)
        #expect(current(payload(), -3_600) == nil)
        #expect(current(payload(), 86_400) == nil)
    }

    @Test
    func clockOffsetMovesTheDate() {
        let wrongDate = Date(timeIntervalSince1970: start + 900 - 86_400)
        #expect(payload().synced(to: wrongDate, clockOffset: 86_400).current?.temperature == 101)
    }

    @Test
    func sunsetAfterMidnightStaysDay() {
        var forecast = payload()
        forecast.daily = .init(
            time: [start - 86_400, start],
            sunrise: [start - 80_000, start + 7_200],
            sunset: [start + 600, start + 90_000]
        )
        #expect(current(forecast, 599)?.is_day == 1)
        #expect(current(forecast, 600)?.is_day == 0)
        #expect(current(forecast, 7_200)?.is_day == 1)
    }

    @Test
    func polarDayAndNightAreRecognised() {
        var forecast = payload()
        forecast.daily = .init(time: [start], sunrise: [start], sunset: [start + 86_400])
        #expect(current(forecast, 0)?.is_day == 1)
        forecast.daily = .init(
            time: [start, start + 86_400], sunrise: [start, start + 86_400], sunset: [start, start + 86_400])
        #expect(current(forecast, 3 * 3_600)?.is_day == 0)
        forecast.daily = nil
        #expect(current(forecast, 3 * 3_600)?.is_day == 1)
    }

    @Test
    func nextSunEventFollowsTheDay() {
        var forecast = payload()
        func event(_ seconds: Double) -> (kind: HourlySunEventItem.Kind, date: Date)? {
            forecast.nextSunEvent(after: Date(timeIntervalSince1970: start + seconds))
        }
        let day = 86_400.0
        let sunrise = 8 * 3_600.0
        let sunset = 16 * 3_600.0
        forecast.daily = .init(
            time: [start, start + day],
            sunrise: [start + sunrise, start + day + sunrise + 60],
            sunset: [start + sunset, start + day + sunset + 60]
        )
        for (seconds, kind, expected) in [
            (3_600, .sunrise, sunrise),
            (sunrise, .sunset, sunset),
            (12 * 3_600, .sunset, sunset),
            (sunset, .sunrise, day + sunrise + 60),
            (20 * 3_600, .sunrise, day + sunrise + 60),
        ] as [(Double, HourlySunEventItem.Kind, Double)] {
            #expect(event(seconds)?.kind == kind)
            #expect(event(seconds)?.date == Date(timeIntervalSince1970: start + expected))
        }
        #expect(event(2 * day) == nil)
        #expect(event(-day) == nil)

        forecast.daily = .init(time: [start, start + day], sunrise: [start, start + day], sunset: [start + day, start + 2 * day])
        #expect(event(3_600) == nil)
        forecast.daily = .init(time: [start, start + day], sunrise: [start, start + day], sunset: [start, start + day])
        #expect(event(3_600) == nil)
        forecast.daily = nil
        #expect(event(3_600) == nil)
    }

    @Test(arguments: [(0, 0.0), (3_600, 0), (19_800, 1_800), (20_700, 2_700), (-12_600, -1_800)])
    func hoursAreCorrectedInPartialHourZones(utcOffset: Int, shift: Double) {
        #expect(APIClient.trueHours([start, start + 3_600], utcOffset: utcOffset) == [start + shift, start + 3_600 + shift])
    }

    @Test
    func firstPartialHourStillHasACurrent() {
        var forecast = payload()
        forecast.minutely_15 = nil
        forecast.hourly?.time = APIClient.trueHours((0..<6).map { start + Double($0) * 3_600 }, utcOffset: 20_700)
        #expect(current(forecast, 0)?.temperature == 0)
        #expect(current(forecast, 2_700 + 1_800)?.temperature == 5)
    }

    @Test(arguments: [0, 19_800, 20_700, -12_600])
    func freshnessWorksWithoutCurrent(utcOffset: Int) {
        let slot = (DeviceClock.now.timeIntervalSince1970 / 900).rounded(.down) * 900
        let shift = Double(utcOffset % 3_600)
        var forecast = payload(utcOffset: utcOffset)
        forecast.minutely_15?.time = (0..<8).map { slot - shift - 1_800 + Double($0) * 900 }
        #expect(forecast.dataTime == Date(timeIntervalSince1970: slot))
        #expect(forecast.isFresh)
        forecast.minutely_15?.time = (0..<8).map { slot - shift - 5_400 + Double($0) * 900 }
        #expect(!forecast.isFresh)
        forecast.minutely_15 = nil
        #expect(!forecast.isFresh)
    }

    @Test(arguments: [(-60.0, true), (-1_140, true), (-1_260, false), (60, true), (600, false)])
    func freshnessToleratesOnlyASlightlyFutureTime(age: Double, fresh: Bool) {
        var forecast = payload()
        forecast.current = current(forecast, 0)
        forecast.current?.time = DeviceClock.now.timeIntervalSince1970 + age
        #expect(forecast.isFresh == fresh)
    }
}

@MainActor
struct WeatherReuseTests {
    private let place = CLLocationCoordinate2D(latitude: 51.34, longitude: 12.37)

    fileprivate func midnight(daysAgo: Int = 0) throws -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = try #require(calendar.date(byAdding: .day, value: -daysAgo, to: DeviceClock.now))
        return calendar.startOfDay(for: date).timeIntervalSince1970
    }

    fileprivate func forecast(daysAgo: Int = 0, dataTime: Date = DeviceClock.now) throws -> Weather.ForecastPayload {
        let start = try midnight(daysAgo: daysAgo)
        return .init(
            utc_offset_seconds: 0,
            timezone: "GMT",
            hourly: .init(
                time: (0..<96).map { start + Double($0) * 3_600 },
                temperature_2m: (0..<96).map(Double.init),
                weathercode: Array(repeating: 1, count: 96)
            ),
            daily: .init(
                time: (0..<4).map { start + Double($0) * 86_400 },
                temperature_2m_max: [10, 20, 30, 40]
            ),
            current: .init(
                cloudcover: 0, time: dataTime.timeIntervalSince1970, temperature: 99, windspeed: 0,
                wind_direction_10m: 0, weathercode: 0)
        )
    }

    fileprivate func air(daysAgo: Int = 0) throws -> Weather.AirPayload {
        let start = try midnight(daysAgo: daysAgo)
        return .init(hourly: .init(time: (0..<72).map { start + Double($0) * 3_600 }))
    }

    private func makeWeather(
        forecast: Weather.ForecastPayload, air: Weather.AirPayload, fetchedAt: Date?
    ) -> Weather {
        let weather = Weather()
        weather.apply(
            snapshot: WeatherSnapshot(
                forecast: forecast, air: air, precipSeries: nil, coordinates: CodableCoordinate(place),
                locationName: "Leipzig", savedAt: .now, forecastFetchedAt: fetchedAt, forecastModel: .bestMatch,
                airFetchedAt: fetchedAt),
            location: Location())
        return weather
    }

    @Test(arguments: [(0.0, true, true), (29, true, true), (31, false, true), (361, false, false), (-1, false, false)])
    func ageDecidesAboutReuse(minutes: Double, forecastReused: Bool, airReused: Bool) throws {
        let fetchedAt = Date.now.addingTimeInterval(-minutes * 60 - 1)
        let weather = makeWeather(forecast: try forecast(), air: try air(), fetchedAt: minutes < 0 ? .now.addingTimeInterval(60) : fetchedAt)
        #expect(weather.canReuseForecast(at: place, model: .bestMatch) == forecastReused)
        #expect(weather.canReuseAir(at: place) == airReused)
    }

    @Test
    func reusedForecastKeepsItsFetchTime() throws {
        let fetchedAt = Date.now.addingTimeInterval(-20 * 60)
        let weather = makeWeather(forecast: try forecast(), air: try air(), fetchedAt: fetchedAt)
        weather.updateNow()
        #expect(weather.forecastFetchedAt == fetchedAt)
        #expect(weather.airFetchedAt == fetchedAt)
    }

    @Test
    func modelAndDistancePreventReuse() throws {
        let weather = makeWeather(forecast: try forecast(), air: try air(), fetchedAt: .now)
        let near = CLLocationCoordinate2D(latitude: 51.345, longitude: 12.37)
        let far = CLLocationCoordinate2D(latitude: 51.35, longitude: 12.37)
        #expect(weather.canReuseForecast(at: near, model: .bestMatch))
        #expect(!weather.canReuseForecast(at: far, model: .bestMatch))
        #expect(!weather.canReuseForecast(at: place, model: .dwdICON))
        #expect(!weather.canReuseAir(at: far))
    }

    @Test
    func yesterdaysDataIsNotReused() throws {
        let weather = makeWeather(forecast: try forecast(daysAgo: 1), air: try air(daysAgo: 1), fetchedAt: .now)
        #expect(!weather.canReuseForecast(at: place, model: .bestMatch))
        #expect(!weather.canReuseAir(at: place))
        let today = weather.forecast.dayIndex(at: DeviceClock.now)
        #expect(weather.forecast.daily?.temperature_2m_max?[safe: today] == 20)
    }

    @Test
    func dailyMetricsUseTodayInOldData() throws {
        let weather = Weather()
        var old = try forecast(daysAgo: 1)
        weather.setForecast(old)
        for metric in [HeadMetric.highLow, .rainToday, .sunshine] {
            #expect(metric.value(in: weather) == nil)
        }
        old.daily?.temperature_2m_min = [1, 2, 3, 4]
        old.daily?.precipitation_sum = [5, 0, 5, 5]
        old.daily?.sunshine_duration = [3_600, 0, 3_600, 3_600]
        weather.setForecast(old)
        #expect(weather.todayTemperatures?.labelHigh == 20)
        #expect(weather.todayTemperatures?.labelLow == 2)
        #expect(HeadMetric.rainToday.value(in: weather) == SettingService.shared.units.precipitationString(0))
        #expect(HeadMetric.sunshine.value(in: weather)?.hasPrefix("0") == true)
        old.daily?.sunshine_duration = [3_600, nil, 3_600, 3_600]
        weather.setForecast(old)
        #expect(HeadMetric.sunshine.value(in: weather) == nil)
    }

    @Test
    func oldResponseKeepsItsOwnTimeAndIsLabelled() throws {
        let dataTime = Date(timeIntervalSince1970: DeviceClock.now.timeIntervalSince1970.rounded() - 3 * 3_600)
        let old = try forecast(dataTime: dataTime)
        let fetchTime = try #require(Weather.fetchTime(of: old))
        #expect(abs(fetchTime.addingTimeInterval(DeviceClock.offset).timeIntervalSince(dataTime)) < 1)
        let weather = makeWeather(forecast: old, air: try air(), fetchedAt: fetchTime)
        #expect(weather.outdatedText != nil)
        #expect(!weather.canReuseForecast(at: place, model: .bestMatch))
        weather.setForecast(try forecast())
        #expect(weather.outdatedText == nil)
    }

    @Test
    func repeatedUpdatesStartFromTheRawForecast() throws {
        let dataTime = Date(timeIntervalSince1970: DeviceClock.now.timeIntervalSince1970.rounded() - 3 * 3_600)
        let raw = try forecast(dataTime: dataTime)
        let weather = Weather()
        let before = raw.synced(to: .now)
        weather.setForecast(raw)
        weather.updateNow()
        weather.updateNow()
        #expect([before, raw.synced(to: .now)].contains(weather.forecast))
        #expect(weather.outdatedDataTime == dataTime)
    }

    @Test
    func snapshotWithoutFetchTimesDecodesAndIsNotReused() throws {
        let snapshot = WeatherSnapshot(
            forecast: try forecast(), air: try air(), precipSeries: nil, coordinates: CodableCoordinate(place),
            locationName: "Leipzig", savedAt: .now)
        let data = try JSONEncoder().encode(snapshot)
        #expect(!String(decoding: data, as: UTF8.self).contains("FetchedAt"))
        let weather = Weather()
        weather.apply(snapshot: try JSONDecoder().decode(WeatherSnapshot.self, from: data), location: Location())
        #expect(weather.forecast.current?.temperature != 99)
        #expect(weather.hasContent)
        #expect(!weather.canReuseForecast(at: place, model: .bestMatch))
        #expect(!weather.canReuseAir(at: place))
    }

    @Test(arguments: [(0.0, "GMT"), (1_800, "Asia/Kolkata"), (-1_800, "America/St_Johns")])
    func airStartsTodayInPartialHourZones(shift: Double, zone: String) throws {
        let timeZone = try #require(TimeZone(identifier: zone))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let noon = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12)))
        let first = calendar.startOfDay(for: noon).timeIntervalSince1970 + shift
        let air = Weather.AirPayload(hourly: .init(time: [first]))
        #expect(Weather.startsToday(air, in: timeZone, now: noon))
        #expect(!Weather.startsToday(air, in: timeZone, now: noon.addingTimeInterval(86_400)))
    }
}

@MainActor
struct PartialHourZoneTests {
    private let kolkata = TimeZone(identifier: "Asia/Kolkata") ?? .gmt

    @Test
    func hourLabelsShowMinutesOnlyInPartialHours() {
        let hour = Date(timeIntervalSince1970: 1_798_502_400)
        #expect(SettingService.formattedHour(hour, timeZone: kolkata).contains("30"))
        #expect(HourlyFormatting.hourString(timestamp: hour.timeIntervalSince1970, timeZone: kolkata).contains("30"))
        #expect(!SettingService.isPartialHour(hour.addingTimeInterval(1_800), timeZone: kolkata))
        #expect(!SettingService.isPartialHour(hour.addingTimeInterval(1_800), timeZone: .gmt))
        #expect(!HourlyFormatting.hourString(timestamp: hour.timeIntervalSince1970, timeZone: .gmt).contains(":"))
    }

    @Test
    func sunEventFollowsTheHourThatContainsIt() throws {
        let start = (DeviceClock.now.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
        let sunset = start + 3 * 3_600 + 2_400
        let forecast = Weather.ForecastPayload(
            utc_offset_seconds: 19_800,
            timezone: "Asia/Kolkata",
            hourly: .init(
                time: (0..<8).map { start + Double($0) * 3_600 },
                temperature_2m: Array(repeating: 20, count: 8),
                precipitation: Array(repeating: 0, count: 8),
                weathercode: Array(repeating: 0, count: 8),
                is_day: Array(repeating: 1, count: 8)
            ),
            daily: .init(time: [start], sunrise: [start - 36_000], sunset: [sunset])
        )
        let items = HourlyForecastBuilder.makeItems(forecast: forecast, units: .metric, isLoading: false)
        let index = try #require(items.firstIndex { $0.timestamp == sunset })
        #expect(items[index - 1].timestamp == start + 3 * 3_600)
        #expect(items[index + 1].timestamp == start + 4 * 3_600)
        #expect(!items.contains { $0.id == "forecast-now" })
    }

    @Test
    func dayMarksSkipThePreviousDay() throws {
        let stJohns = try #require(TimeZone(identifier: "America/St_Johns"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = stJohns
        let midnight = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_798_502_400)).timeIntervalSince1970
        let marks = HourlyTimelineModel.dayMarks(times: (0..<48).map { midnight - 1_800 + Double($0) * 3_600 }, timeZone: stJohns)
        #expect(marks.map(\.start) == [midnight, midnight + 86_400])
    }

    @Test
    func environmentHourMustContainTheTime() {
        let times = [1_800.0, 5_400, 9_000]
        func index(_ time: Double) -> Int? {
            currentEnvironmentHourIndex(time: times, now: Date(timeIntervalSince1970: time))
        }
        #expect(index(0) == 0)
        #expect(index(5_399) == 0)
        #expect(index(5_400) == 1)
        #expect(index(12_599) == 2)
        #expect(index(12_600) == nil)
    }
}

private final class WeatherStub: ClientMiddleware {
    struct State {
        var forecasts = 0
        var airs = 0
        var isOffline = false
    }

    let state = Mutex(State())
    private let forecast: Data
    private let air: Data

    init(forecast: Weather.ForecastPayload, air: Weather.AirPayload) throws {
        self.forecast = try JSONEncoder().encode(forecast)
        self.air = try JSONEncoder().encode(air)
    }

    var forecasts: Int { state.withLock { $0.forecasts } }
    var airs: Int { state.withLock { $0.airs } }

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let isForecast = operationID == Operations.getForecast.id
        let isAir = operationID == Operations.getAirQuality.id
        let isOffline = state.withLock {
            if isForecast, request.path?.contains("current=") == true { $0.forecasts += 1 }
            if isAir { $0.airs += 1 }
            return $0.isOffline
        }
        if isOffline { throw URLError(.notConnectedToInternet) }
        guard isForecast || isAir else { return (HTTPResponse(status: .notFound), nil) }
        return (
            HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
            HTTPBody(isForecast ? forecast : air)
        )
    }
}

@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
struct WeatherRefreshTests {
    private func makeStub() throws -> (stub: WeatherStub, client: APIClient) {
        let data = WeatherReuseTests()
        let stub = try WeatherStub(forecast: data.forecast(), air: data.air())
        _ = APIClient.shared
        let previous = APIClient.stagingMiddlewares
        defer { APIClient.stagingMiddlewares = previous }
        APIClient.stagingMiddlewares = [stub]
        return (stub, APIClient())
    }

    private func restoringFiles(_ body: @MainActor () async throws -> Void) async throws {
        LocationService.shared.update()
        let coordinates = LocationService.shared.getCoordinates()
        let model = SettingService.resolvedForecastModelPreference.apiValue
        let container = try #require(
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier))
        let files = [
            container.appending(path: "lastWeatherSnapshot.json"),
            container.appending(path: "WidgetCache/\(WidgetCache.key("forecast2_" + model, coordinates)).json"),
            container.appending(path: "WidgetCache/\(WidgetCache.key("air2", coordinates)).json"),
        ]
        let contents = files.map { try? Data(contentsOf: $0) }
        var failure: (any Error)?
        do { try await body() } catch { failure = error }
        try? await Task.sleep(for: .milliseconds(500))
        for (file, content) in zip(files, contents) {
            if let content {
                try content.write(to: file, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: file)
            }
        }
        if let failure { throw failure }
    }

    @Test
    func recentDataIsReusedUnlessForced() async throws {
        try await restoringFiles {
            let (stub, client) = try makeStub()
            let weather = Weather()
            let location = Location()
            await weather.refresh(location: location, client: client)
            #expect(stub.forecasts == 1)
            #expect(stub.airs == 1)
            let forecastFetchedAt = try #require(weather.forecastFetchedAt)
            let airFetchedAt = try #require(weather.airFetchedAt)

            await weather.refresh(location: location, onlyIfStale: true, client: client)
            #expect(stub.forecasts == 1)
            #expect(stub.airs == 1)
            #expect(weather.forecastFetchedAt == forecastFetchedAt)
            #expect(weather.airFetchedAt == airFetchedAt)

            await weather.refresh(location: location, client: client)
            #expect(stub.forecasts == 2)
            #expect(stub.airs == 2)
            #expect(weather.forecastFetchedAt.map { $0 > forecastFetchedAt } == true)
            #expect(weather.airFetchedAt.map { $0 > airFetchedAt } == true)
        }
    }

    @Test
    func failedRefreshKeepsDataAndFetchTimes() async throws {
        try await restoringFiles {
            let (stub, client) = try makeStub()
            let weather = Weather()
            let location = Location()
            await weather.refresh(location: location, client: client)
            let forecastFetchedAt = try #require(weather.forecastFetchedAt)
            let airFetchedAt = try #require(weather.airFetchedAt)
            let hourly = try #require(weather.forecast.hourly)
            let air = weather.air

            stub.state.withLock { $0.isOffline = true }
            await weather.refresh(location: location, client: client)
            #expect(stub.forecasts == 2)
            #expect(!weather.error.isEmpty)
            #expect(weather.hasContent)
            #expect(weather.forecast.hourly == hourly)
            #expect(weather.forecast.current != nil)
            #expect(weather.air == air)
            #expect(weather.forecastFetchedAt == forecastFetchedAt)
            #expect(weather.airFetchedAt == airFetchedAt)
        }
    }

    @Test
    func concurrentRefreshesFetchOnce() async throws {
        try await restoringFiles {
            let (stub, client) = try makeStub()
            let weather = Weather()
            let location = Location()
            let first = Task { await weather.refresh(location: location, onlyIfStale: true, client: client) }
            let second = Task { await weather.refresh(location: location, onlyIfStale: true, client: client) }
            await first.value
            await second.value
            let deadline = ContinuousClock.now + .seconds(30)
            while weather.refreshGeneration < 2 || weather.isLoading, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(weather.refreshGeneration == 2)
            #expect(!weather.isLoading)
            #expect(stub.forecasts == 1)
            #expect(stub.airs == 1)
        }
    }
}

struct WidgetEntryDateTests {
    private let start = 1_798_502_400.0

    @Test(arguments: [0.0, 14, 15, 16, 59])
    func laterEntriesFollowTheTrueHours(minutes: Double) throws {
        let hours = (0..<24).map { start + Double($0) * 3_600 }
        let now = Date(timeIntervalSince1970: start + minutes * 60 - DeviceClock.offset)
        let radarDates = nowcastEntryDates(refreshMinutes: 30, now: now)
        let dates = addingLaterHours(to: radarDates, from: hours)
        #expect(zip(dates, dates.dropFirst()).allSatisfy { $0 < $1 })
        #expect(Array(dates.prefix(radarDates.count)) == radarDates)

        let later = dates.dropFirst(radarDates.count + 1).map { trueTime($0).timeIntervalSince1970 }
        #expect(later.count == 6)
        #expect(later.allSatisfy { time in hours.contains { (0...1).contains(time - $0) } })
        let handover = trueTime(dates[radarDates.count]).timeIntervalSince1970
        let firstLater = try #require(later.first)
        #expect(firstLater - handover <= 3_601)
    }

    @Test(arguments: [(24, 8), (5, 4), (1, 0)])
    func widgetHoursStartWithTheNextFullHour(available: Int, expected: Int) {
        let weather = Operations.getForecast.Output.Ok.Body.jsonPayload(
            hourly: .init(
                time: (0..<available).map { start + Double($0) * 3_600 },
                temperature_2m: (0..<available).map { Double($0) },
                precipitation: (0..<available).map { Double($0) / 10 },
                weathercode: Array(repeating: 3, count: available),
                is_day: Array(repeating: 1, count: available)
            )
        )
        let hours = HomeProvider.hours(from: weather, after: Date(timeIntervalSince1970: start + 1_800))
        #expect(hours.count == expected)
        #expect(hours.allSatisfy { $0.temperature == Double($0.id) && $0.precipitation == Double($0.id) / 10 })
        #expect(hours.first?.id ?? 1 == 1)
        #expect(hours.allSatisfy { $0.icon == WeatherSymbol.sfSymbol(weathercode: 51, isDay: true) })
    }

    @Test(arguments: [[5.0], [5, 5, 5], [2, 2, 22, 22, 3], [-3, -2, 0, 2]])
    func hourCurveStaysBetweenItsPoints(temperatures: [Double]) {
        let curve = HourCurve(temperatures: temperatures, top: 20, bottom: 80)
        for position in stride(from: 0, through: CGFloat(temperatures.count - 1), by: 0.05) {
            let ends = [curve.y(at: position.rounded(.down)), curve.y(at: position.rounded(.up))]
            #expect((20...80).contains(curve.y(at: position)))
            #expect(curve.y(at: position) >= ends.min()! - 0.001 && curve.y(at: position) <= ends.max()! + 0.001)
        }
        if Set(temperatures).count == 1 { #expect(curve.y(at: 0) == 50) }
    }

    @Test
    func missingHoursAddOnlyTheHandover() {
        let now = Date(timeIntervalSince1970: start)
        #expect(addingLaterHours(to: [now], from: nil) == [now, now.addingTimeInterval(300)])
        #expect(addingLaterHours(to: [], from: [start]).isEmpty)
    }
}
