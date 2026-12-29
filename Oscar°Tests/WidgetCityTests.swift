import CoreLocation
import Foundation
import Testing
@testable import Oscar_

struct WidgetCityTests {
    @Test(arguments: ["São Paulo, Centro", "Leipzig 🌧️", "Zürich,,_+/="])
    func madeIDRoundTripsNames(name: String) throws {
        let id = WidgetCity.makeID(latitude: -33.86882, longitude: -70.66927, name: name)
        let city = try #require(WidgetCity(id: id))
        #expect(city.id == id)
        #expect(city.name == name)
        #expect(city.latitude == -33.86882)
        #expect(city.longitude == -70.66927)
        #expect(city.isCurrentLocation == false)
    }

    @Test(arguments: zip([-33.86882, 51.3397, -0.00001], [151.20929, -12.3731, 0.0]))
    func madeIDRoundTripsCoordinates(latitude: Double, longitude: Double) throws {
        let city = try #require(WidgetCity(id: WidgetCity.makeID(latitude: latitude, longitude: longitude, name: "X")))
        #expect(city.latitude == latitude)
        #expect(city.longitude == longitude)
    }

    @Test
    func madeIDUsesSignedScaledCoordinates() {
        #expect(WidgetCity.makeID(latitude: -33.86882, longitude: 151.20929, name: "") == "city_m3386882_p15120929_")
    }

    @Test(arguments: ["current", "__current__"])
    func currentLocationIDsNormalizeToCurrent(id: String) throws {
        let city = try #require(WidgetCity(id: id))
        #expect(city.id == WidgetCity.currentLocationID)
        #expect(city.isCurrentLocation)
        #expect(city.latitude.isNaN)
        #expect(city.longitude.isNaN)
    }

    @Test
    func legacyCommaIDKeepsIDAndName() throws {
        let city = try #require(WidgetCity(id: "52.52,13.405,Berlin, Mitte"))
        #expect(city.id == "52.52,13.405,Berlin, Mitte")
        #expect(city.name == "Berlin, Mitte")
        #expect(city.latitude == 52.52)
        #expect(city.longitude == 13.405)
    }

    @Test
    func legacyCommaIDWithoutNameFallsBack() throws {
        let unnamed = try #require(WidgetCity(id: "-1.5,2"))
        let emptyName = try #require(WidgetCity(id: "-1.5,2,"))
        #expect(unnamed.latitude == -1.5)
        #expect(unnamed.longitude == 2)
        #expect(unnamed.name == emptyName.name)
        #expect(unnamed.name.isEmpty == false)
    }

    @Test
    func legacyCommaIDAcceptsNonFiniteCoordinates() throws {
        let city = try #require(WidgetCity(id: "nan,inf"))
        #expect(city.latitude.isNaN)
        #expect(city.longitude == .infinity)
    }

    @Test(arguments: ["", "Berlin", "52.52", "52.52;13.405", "abc,13.405", "city_x1_p1_QQ", "city_p1_p1_%%%", "city_p1_p1", "CURRENT"])
    func garbageIsRejected(id: String) {
        #expect(WidgetCity(id: id) == nil)
    }

    @Test
    func basemapFrameSnapsToDevicePixelsAroundPlace() {
        let center = CLLocationCoordinate2D(latitude: 51.3397, longitude: 12.3731)
        let size = RadarSnapshotRenderer.largeCompositeSize
        let frame = RadarSnapshotRenderer.MercatorFrame(center: center, zoom: 9, size: size)
        let world = 512 * pow(2, 9.0)
        #expect(frame.x0 * world == (frame.x0 * world).rounded())
        #expect(frame.y0 * world == (frame.y0 * world).rounded())
        #expect((frame.x1 - frame.x0) * world == 688)
        #expect((frame.y1 - frame.y0) * world == 720)
        let point = frame.point(for: center)
        #expect(abs(point.x - size.width / 2) <= 0.5)
        #expect(abs(point.y - size.height / 2) <= 0.5)
    }
}

@MainActor
struct CityConditionsTests {
    private let start = 1_798_502_400.0
    private let leipzig = CLLocationCoordinate2D(latitude: 51.34, longitude: 12.373)

    private func entry(temperature: [Double?] = [1, 2, 3], weathercode: [Double?] = [0, 3, 61]) -> BatchEntry {
        BatchEntry(
            latitude: 51.34,
            longitude: 12.373,
            utc_offset_seconds: 3_600,
            minutely_15: .init(
                time: (0..<3).map { start + Double($0) * 900 },
                temperature: temperature,
                weathercode: weathercode,
                is_day: [1, 0, 0]
            )
        )
    }

    private func conditions(_ entry: BatchEntry, _ seconds: Double, clockOffset: Double = 0) -> CityConditions? {
        CityConditionsStore.makeConditions(
            entry: entry, coordinate: leipzig, radar: nil,
            at: Date(timeIntervalSince1970: start + seconds), clockOffset: clockOffset
        )
    }

    @Test(arguments: [(0.0, 1.0), (899, 1), (900, 2), (2_699, 3)])
    func lastSlotAtOrBeforeTheDateCounts(seconds: Double, temperature: Double) {
        #expect(conditions(entry(), seconds)?.temperature == temperature)
    }

    @Test
    func codeAndDaylightComeFromTheSameSlot() {
        #expect(conditions(entry(), 0)?.isDay == true)
        #expect(conditions(entry(), 1_800)?.isDay == false)
        #expect(conditions(entry(), 1_800)?.weathercode == 61)
    }

    @Test(arguments: [-1.0, 2_700, 86_400])
    func datesWithoutASlotHaveNoConditions(seconds: Double) {
        #expect(conditions(entry(), seconds) == nil)
    }

    @Test
    func nullValuesHaveNoConditions() {
        #expect(conditions(entry(temperature: [1, nil, 3]), 900) == nil)
        #expect(conditions(entry(weathercode: [0, nil, 61]), 900) == nil)
        #expect(conditions(entry(temperature: [1]), 900) == nil)
        #expect(conditions(BatchEntry(latitude: 0, longitude: 0, utc_offset_seconds: 0), 0) == nil)
    }

    @Test
    func clockOffsetMovesTheSlot() {
        #expect(conditions(entry(), 900 - 7_200, clockOffset: 7_200)?.temperature == 2)
    }

    @Test
    func batchMustMatchThePlaces() throws {
        let single = #"{"latitude":1,"longitude":2,"minutely_15":{"time":[0,900],"temperature":[null,4.5]}}"#
        #expect(try CityConditionsStore.decodeBatch(Data(single.utf8), count: 1).first?.minutely_15?.temperature == [nil, 4.5])
        #expect(try CityConditionsStore.decodeBatch(Data("[\(single),\(single)]".utf8), count: 2).count == 2)
        #expect(throws: URLError.self) { try CityConditionsStore.decodeBatch(Data(single.utf8), count: 2) }
        #expect(throws: URLError.self) { try CityConditionsStore.decodeBatch(Data("[\(single),\(single)]".utf8), count: 3) }
    }

    @Test(arguments: [(0.0, true), (1_799, true), (1_800, false), (-60, false)])
    func heldPlacesAreRecentForHalfAnHour(age: Double, recent: Bool) {
        let now = Date(timeIntervalSince1970: start)
        let city = HeldCity(entry: entry(), coordinate: leipzig, fetchedAt: now.addingTimeInterval(-age))
        #expect(city.isRecent(at: now) == recent)
    }
}

struct ClassicReuseTests {
    private let day = 1_798_502_400.0
    private let leipzig = CLLocationCoordinate2D(latitude: 51.34, longitude: 12.373)
    private var now: Date { Date(timeIntervalSince1970: day + 12 * 3_600 - DeviceClock.offset) }

    private func held(age: Double = 600, firstDay: Double = 0) -> ClassicHeldForecast {
        ClassicHeldForecast(
            payload: .init(
                utc_offset_seconds: 0,
                timezone: "GMT",
                daily: .init(time: [day + firstDay * 86_400, day + (firstDay + 1) * 86_400])
            ),
            fetchedAt: now.addingTimeInterval(-age),
            coordinate: leipzig,
            model: .bestMatch
        )
    }

    @Test(arguments: [(0.0, true), (1_799, true), (1_800, false), (-60, false)])
    func forecastIsReusedForHalfAnHour(age: Double, reusable: Bool) {
        #expect(held(age: age).isReusable(at: leipzig, model: .bestMatch, now: now) == reusable)
    }

    @Test
    func travellingNeedsANewForecast() {
        let nearby = CLLocationCoordinate2D(latitude: 51.347, longitude: 12.373)
        let away = CLLocationCoordinate2D(latitude: 51.35, longitude: 12.373)
        #expect(held().isReusable(at: nearby, model: .bestMatch, now: now))
        #expect(!held().isReusable(at: away, model: .bestMatch, now: now))
    }

    @Test
    func anotherModelNeedsANewForecast() {
        #expect(!held().isReusable(at: leipzig, model: .dwdICON, now: now))
    }

    @Test
    func forecastFromYesterdayIsNotReused() {
        #expect(!held(firstDay: -1).isReusable(at: leipzig, model: .bestMatch, now: now))
    }
}
