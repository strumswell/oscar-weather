import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing
@testable import Oscar_

private typealias Response = Components.Schemas.ClimateTmaxResponse

private let firstDay = "2015-01-01"
private let today = localNoon(year: 2026, month: 12, day: 13)
private let todayString = "2026-12-13"
private let recent = "2026-09-14"
private let tomorrow = localNoon(year: 2026, month: 12, day: 14)
private let tomorrowString = "2026-12-14"
private let recentTomorrow = "2026-09-15"

private func localNoon(year: Int, month: Int, day: Int) -> Date {
    Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
}

private func days(from start: String, through end: String) -> [String] {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.timeZone = .gmt
    formatter.dateFormat = "yyyy-MM-dd"
    guard let first = formatter.date(from: start), let last = formatter.date(from: end) else { return [] }
    return stride(from: first, through: last, by: 86_400).map { formatter.string(from: $0) }
}

private func series(
    from start: String, through end: String = todayString, value: Double = 10, cellLatitude: Double = 52.5,
    offset: Int = 3600
) -> Response {
    Response(
        latitude: cellLatitude, longitude: 13.5, elevation: 50, utc_offset_seconds: offset, start: start,
        temperature_2m_max: [Double?](repeating: value, count: days(from: start, through: end).count))
}

private final class Stage: @unchecked Sendable {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
    private let lock = NSLock()
    private var answers: [Result<Response, any Error>]
    private var time = Date(timeIntervalSince1970: 0)
    private var gate: AsyncStream<Void>?
    private(set) var sinces: [String?] = []
    private(set) var offsets: [Int] = []
    private(set) var slept: [TimeInterval] = []
    private(set) var hostedCalls: [String] = []
    private(set) var waitingCalls = 0

    init(_ answers: [Result<Response, any Error>]) {
        self.answers = answers
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    func hold(_ gate: AsyncStream<Void>) {
        lock.withLock { self.gate = gate }
    }

    func store() -> ClimateArchiveStore {
        ClimateArchiveStore(
            directory: directory,
            proxy: { query in
                let answer = self.lock.withLock {
                    self.sinces.append(query.since)
                    self.offsets.append(query.utc_offset_seconds)
                    return self.answers.count > 1 ? self.answers.removeFirst() : self.answers[0]
                }
                if let gate = self.lock.withLock({ self.gate }) {
                    for await _ in gate {}
                }
                return try answer.get()
            },
            hosted: { _, _, _, _, _, elevation in
                self.lock.withLock { self.hostedCalls.append(elevation == nil ? "resolve" : "full") }
                let time = elevation == nil ? [] : days(from: firstDay, through: todayString)
                return Components.Schemas.ArchiveResponse(
                    latitude: 52.5, longitude: 13.5, timezone: "Europe/Berlin", elevation: 50,
                    daily: .init(time: time, temperature_2m_max: [Double?](repeating: 10, count: time.count)))
            },
            clock: { self.lock.withLock { self.time } },
            sleep: { seconds in
                self.lock.withLock {
                    self.slept.append(seconds)
                    self.time += seconds
                }
            }
        )
    }

    func load(
        _ store: ClimateArchiveStore, latitude: Double = 52.52, elevation: Double? = nil,
        on day: Date = today, todayHigh: Double? = 7, offset: Int = 3600
    ) async throws -> ClimateSummary? {
        try await store.summary(
            latitude: latitude, longitude: 13.41, elevation: elevation, timezone: "Europe/Berlin",
            utcOffsetSeconds: offset, today: day, todayHigh: todayHigh
        ) {
            self.lock.withLock { self.waitingCalls += 1 }
        }
    }
}

struct ClimateArchiveStoreTests {
    @Test
    func newPlaceLearnsTheCellThenLoadsTheFullSeries() async throws {
        let stage = Stage([.success(series(from: recent)), .success(series(from: firstDay))])
        let store = stage.store()

        let summary = try await stage.load(store, elevation: 250)
        #expect(stage.sinces == [recent, nil])
        #expect(summary?.firstYear == 2015)
        #expect(summary?.pastStripes.first?.value == 8.7)

        _ = try await stage.load(store)
        #expect(stage.sinces.count == 2)
        #expect(stage.hostedCalls.isEmpty)

        let widget = ClimateArchiveStore.cachedSummary(
            latitude: 52.52, longitude: 13.41, today: today, todayHigh: 7, in: stage.directory)
        #expect(widget?.pastStripes.first?.value == 8.7)
    }

    @Test
    func busyAnswersOnProbeAndFullFetchAreRetriedAfterTheGivenDelay() async throws {
        let busy = ClimateProxyError.busy(retryAfter: 5)
        let stage = Stage([
            .failure(busy), .success(series(from: recent)), .failure(busy), .success(series(from: firstDay)),
        ])

        let summary = try await stage.load(stage.store())
        #expect(summary != nil)
        #expect(stage.sinces == [recent, recent, nil, nil])
        #expect(stage.slept == [5, 5])
        #expect(stage.waitingCalls == 1)
        #expect(stage.hostedCalls.isEmpty)
    }

    @Test
    func twoMinutesOfBusyAnswersFallBackToHosted() async throws {
        let stage = Stage([.failure(ClimateProxyError.busy(retryAfter: 5))])

        let summary = try await stage.load(stage.store())
        #expect(summary?.firstYear == 2015)
        #expect(stage.slept.reduce(0, +) == 120)
        #expect(stage.waitingCalls == 1)
        #expect(stage.hostedCalls == ["resolve", "full"])
    }

    @Test
    func aServerThatIsDownFallsBackToHostedAtOnce() async throws {
        let stage = Stage([.failure(ClimateProxyError.down)])
        let store = stage.store()

        let summary = try await stage.load(store)
        #expect(summary?.firstYear == 2015)
        #expect(stage.sinces == [recent])
        #expect(stage.slept.isEmpty)
        #expect(stage.hostedCalls == ["resolve", "full"])

        _ = try await stage.load(store)
        #expect(stage.sinces == [recent])
        #expect(stage.hostedCalls.count == 2)
    }

    @Test
    func anOfflineRequestFailsWithoutFallback() async {
        let stage = Stage([.failure(ClimateProxyError.offline)])

        await #expect(throws: ClimateProxyError.offline) {
            _ = try await stage.load(stage.store())
        }
        #expect(stage.hostedCalls.isEmpty)
    }

    @Test
    func anEmptyFullSeriesFallsBackToHosted() async throws {
        let empty = Response(
            latitude: 52.5, longitude: 13.5, elevation: 50, utc_offset_seconds: 3600, start: firstDay,
            temperature_2m_max: [])
        let stage = Stage([.success(series(from: recent)), .success(empty)])

        let summary = try await stage.load(stage.store())
        #expect(summary?.firstYear == 2015)
        #expect(stage.sinces == [recent, nil])
        #expect(stage.hostedCalls == ["resolve", "full"])
    }

    @Test
    func aCancelledLoadDoesNotFallBack() async {
        let stage = Stage([.failure(ClimateProxyError.down)])
        let store = stage.store()
        let task = Task {
            withUnsafeCurrentTask { current in
                guard let current else { return }
                current.cancel()
            }
            _ = try await stage.load(store)
        }

        await #expect(throws: CancellationError.self) {
            try await task.value
        }
        #expect(stage.hostedCalls.isEmpty)
    }

    @Test
    func aLaterDayAsksForRecentDaysAndMergesThem() async throws {
        let stage = Stage([
            .success(series(from: recent)), .success(series(from: firstDay)),
            .success(series(from: recentTomorrow, through: tomorrowString, value: 20)),
        ])
        let store = stage.store()
        _ = try await stage.load(store)

        _ = try await stage.load(store, on: tomorrow)
        await store.waitForRefresh()
        #expect(stage.sinces == [recent, nil, recentTomorrow])

        let summary = try await stage.load(store, on: tomorrow, todayHigh: nil)
        #expect(stage.sinces.count == 3)
        #expect(summary?.todayHigh == 20)
        #expect(summary?.pastStripes.first?.value == 10)
    }

    @Test(.timeLimit(.minutes(1)))
    func aLoadWithACachedSeriesDoesNotWaitForTheRefresh() async throws {
        let stage = Stage([
            .success(series(from: recent)), .success(series(from: firstDay)),
            .success(series(from: recentTomorrow, through: tomorrowString, value: 20)),
        ])
        let store = stage.store()
        _ = try await stage.load(store)

        let (gate, open) = AsyncStream<Void>.makeStream()
        stage.hold(gate)
        let cached = try await stage.load(store, on: tomorrow)
        #expect(cached?.firstYear == 2015)
        #expect(cached?.todayHigh == 7)

        open.finish()
        await store.waitForRefresh()
        #expect(stage.sinces == [recent, nil, recentTomorrow])
        let refreshed = try await stage.load(store, on: tomorrow, todayHigh: nil)
        #expect(refreshed?.todayHigh == 20)
    }

    @Test(arguments: [ClimateProxyError.busy(retryAfter: 5), .down])
    func aFailedRefreshKeepsTheCachedSeries(_ error: ClimateProxyError) async throws {
        let stage = Stage([.success(series(from: recent)), .success(series(from: firstDay)), .failure(error)])
        let store = stage.store()
        _ = try await stage.load(store)

        _ = try await stage.load(store, on: tomorrow)
        await store.waitForRefresh()
        #expect(stage.sinces.count == 3)

        let summary = try await stage.load(store, on: tomorrow)
        await store.waitForRefresh()
        #expect(summary?.firstYear == 2015)
        #expect(stage.sinces.count == 4)
        #expect(stage.slept.isEmpty)
        #expect(stage.waitingCalls == 0)
        #expect(stage.hostedCalls.isEmpty)
    }

    @Test
    func aSecondPlaceInAKnownCellNeedsOnlyTheProbe() async throws {
        let stage = Stage([
            .success(series(from: recent)), .success(series(from: firstDay)), .success(series(from: recent)),
        ])
        let store = stage.store()
        _ = try await stage.load(store)

        let summary = try await stage.load(store, latitude: 52.53)
        #expect(summary?.firstYear == 2015)
        #expect(stage.sinces == [recent, nil, recent])
    }

    @Test
    func aKnownCellWithAnOldSeriesIsFilledFromItsLastDay() async throws {
        let later = localNoon(year: 2027, month: 7, day: 1)
        let stage = Stage([
            .success(series(from: recent)), .success(series(from: firstDay)),
            .success(series(from: "2027-04-02", through: "2027-07-01", value: 20)),
            .success(series(from: todayString, through: "2027-07-01", value: 20)),
        ])
        let store = stage.store()
        _ = try await stage.load(store)

        let summary = try await stage.load(store, latitude: 52.53, on: later, todayHigh: nil)
        #expect(stage.sinces == [recent, nil, "2027-04-02", todayString])
        #expect(summary?.todayHigh == 20)
    }

    @Test
    func aChangedCellDropsTheReferenceAndStartsOver() async throws {
        let moved = series(from: recentTomorrow, through: tomorrowString, value: 30, cellLatitude: 52.75)
        let stage = Stage([
            .success(series(from: recent)), .success(series(from: firstDay)),
            .success(moved), .success(moved),
            .success(series(from: firstDay, through: tomorrowString, value: 30, cellLatitude: 52.75)),
        ])
        let store = stage.store()
        _ = try await stage.load(store)

        let cached = try await stage.load(store, on: tomorrow)
        await store.waitForRefresh()
        #expect(cached?.pastStripes.first?.value == 10)
        #expect(stage.sinces == [recent, nil, recentTomorrow])

        let summary = try await stage.load(store, on: tomorrow)
        #expect(stage.sinces == [recent, nil, recentTomorrow, recentTomorrow, nil])
        #expect(summary?.pastStripes.first?.value == 30)

        _ = try await stage.load(store, on: tomorrow)
        await store.waitForRefresh()
        #expect(stage.sinces.count == 5)
    }

    @Test
    func aRefreshKeepsTheOffsetTheSeriesWasStoredWith() async throws {
        let stage = Stage([
            .success(series(from: recent, offset: 18000)), .success(series(from: firstDay, offset: 18000)),
            .success(series(from: recentTomorrow, through: tomorrowString, offset: 18000)),
        ])
        let store = stage.store()
        _ = try await stage.load(store, offset: 19800)

        _ = try await stage.load(store, on: tomorrow, offset: 23400)
        await store.waitForRefresh()
        #expect(stage.sinces == [recent, nil, recentTomorrow])
        #expect(stage.offsets == [19800, 19800, 18000])
    }

    @Test
    func aProbeCutAtAnotherOffsetIsNotMergedIntoAKnownCell() async throws {
        let stage = Stage([
            .success(series(from: recent)), .success(series(from: firstDay)),
            .success(series(from: recentTomorrow, through: tomorrowString, value: 30, offset: 7200)),
            .success(series(from: recentTomorrow, through: tomorrowString, value: 20)),
        ])
        let store = stage.store()
        _ = try await stage.load(store)

        let summary = try await stage.load(store, latitude: 52.53, on: tomorrow, todayHigh: nil, offset: 7200)
        #expect(stage.sinces == [recent, nil, recentTomorrow, recentTomorrow])
        #expect(stage.offsets == [3600, 3600, 7200, 3600])
        #expect(summary?.todayHigh == 20)
    }

    @Test
    func aTimeoutCountsAsBusyUntilThePatienceIsOver() async throws {
        let timeout = APIClient.climateProxyError(URLError(.timedOut))
        let recovering = Stage([
            .failure(timeout), .success(series(from: recent)), .success(series(from: firstDay)),
        ])
        _ = try await recovering.load(recovering.store())
        #expect(recovering.slept == [5])
        #expect(recovering.hostedCalls.isEmpty)

        let hanging = Stage([.failure(timeout)])
        let summary = try await hanging.load(hanging.store())
        #expect(summary?.firstYear == 2015)
        #expect(hanging.sinces.count == 25)
        #expect(hanging.slept == [TimeInterval](repeating: 5, count: 24))
        #expect(hanging.hostedCalls == ["resolve", "full"])
    }

    @Test
    func aReferenceWithoutItsSeriesIsTreatedAsANewPlace() async throws {
        let stage = Stage([
            .success(series(from: recent)), .success(series(from: firstDay)),
            .success(series(from: recent)), .success(series(from: firstDay)),
        ])
        _ = try await stage.load(stage.store())

        let files = try FileManager.default.contentsOfDirectory(at: stage.directory, includingPropertiesForKeys: nil)
        #expect(files.count == 2)
        for file in files {
            if try String(contentsOf: file, encoding: .utf8).contains("lastFetchDay") {
                try FileManager.default.removeItem(at: file)
            }
        }

        let summary = try await stage.load(stage.store())
        #expect(summary?.firstYear == 2015)
        #expect(stage.sinces == [recent, nil, recent, nil])
        #expect(stage.hostedCalls.isEmpty)
    }

    @Test
    func theHostedFallbackForACellTheDeviceHoldsOnlyResolvesIt() async throws {
        let stage = Stage([
            .success(series(from: recent)), .success(series(from: firstDay)), .failure(ClimateProxyError.down),
        ])
        let store = stage.store()
        _ = try await stage.load(store)

        let summary = try await stage.load(store, latitude: 52.53)
        #expect(summary?.firstYear == 2015)
        #expect(stage.sinces == [recent, nil, recent])
        #expect(stage.hostedCalls == ["resolve"])
    }

    @Test
    func everyFailureButNoNetworkOrCancellationIsDown() {
        func sorted(_ code: URLError.Code) -> ClimateProxyError? {
            let wrapped = ClientError(
                operationID: "getClimateTmax", operationInput: "", causeDescription: "",
                underlyingError: URLError(code))
            return APIClient.climateProxyError(wrapped) as? ClimateProxyError
        }
        #expect(sorted(.timedOut) == .busy(retryAfter: 5))
        #expect(sorted(.cannotConnectToHost) == .down)
        #expect(sorted(.cannotFindHost) == .down)
        #expect(sorted(.secureConnectionFailed) == .down)
        #expect(sorted(.notConnectedToInternet) == .offline)
        #expect(sorted(.networkConnectionLost) == .down)
        #expect(sorted(.serverCertificateUntrusted) == .down)
        #expect(sorted(.dataNotAllowed) == .offline)
        #expect(sorted(.internationalRoamingOff) == .offline)
        #expect(sorted(.badServerResponse) == .down)
        #expect(sorted(.cancelled) == nil)

        let undecodable = ClientError(
            operationID: "getClimateTmax", operationInput: "", causeDescription: "",
            underlyingError: CocoaError(.coderReadCorrupt))
        #expect(APIClient.climateProxyError(undecodable) as? ClimateProxyError == .down)

        let unreadableBusy = ClientError(
            operationID: "getClimateTmax", operationInput: "", response: HTTPResponse(status: .tooManyRequests),
            causeDescription: "", underlyingError: URLError(.badServerResponse))
        #expect(APIClient.climateProxyError(unreadableBusy) as? ClimateProxyError == .busy(retryAfter: 5))
    }
}
