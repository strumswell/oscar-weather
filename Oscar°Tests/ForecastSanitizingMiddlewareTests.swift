import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing
@testable import Oscar_

struct ForecastSanitizingMiddlewareTests {
    private let body = """
    {"hourly":{"time":[1,2,3],"temperature_2m":[10.5,null,12.0]},"hourly_units":{"temperature_2m":"undefined"}}
    """

    private func respond(path: String, body: String) async throws -> (HTTPResponse, [String: Any]?) {
        let middleware = ForecastSanitizingMiddleware()
        let request = HTTPRequest(method: .get, scheme: nil, authority: nil, path: path)
        let baseURL = try #require(URL(string: "https://example.com"))
        let (response, responseBody) = try await middleware.intercept(
            request,
            body: nil,
            baseURL: baseURL,
            operationID: "getForecast"
        ) { _, _, _ in
            (HTTPResponse(status: .ok), HTTPBody(Data(body.utf8)))
        }
        guard let responseBody else { return (response, nil) }
        let data = try await Data(collecting: responseBody, upTo: 1_024 * 1_024)
        return (response, try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func intercept(path: String) async throws -> [String: Any] {
        let (_, json) = try await respond(path: path, body: body)
        return try #require(json)
    }

    @Test
    func forcedModelSeriesAreCutAtTheFirstNull() async throws {
        let root = try await intercept(path: "/v1/forecast?models=icon_seamless&temperature_unit=fahrenheit")
        let hourly = try #require(root["hourly"] as? [String: Any])
        #expect((hourly["time"] as? [Any])?.count == 1)
        #expect((hourly["temperature_2m"] as? [Any])?.count == 1)
        let units = try #require(root["hourly_units"] as? [String: Any])
        #expect(units["temperature_2m"] as? String == "°F")
    }

    @Test
    func bestMatchBodiesPassThroughUntouched() async throws {
        let root = try await intercept(path: "/v1/forecast?models=best_match")
        let hourly = try #require(root["hourly"] as? [String: Any])
        #expect((hourly["time"] as? [Any])?.count == 3)
        #expect((hourly["temperature_2m"] as? [Any])?.contains { $0 is NSNull } == true)
    }

    @Test
    func lateSecondaryNullOnlyShortensThatField() async throws {
        let (_, json) = try await respond(path: "/v1/forecast?models=ukmo_seamless", body: """
        {"hourly":{"time":[1,2,3,4],"temperature_2m":[1.0,2.0,3.0,4.0],"et0_fao_evapotranspiration":[0.1,0.2,null,null]}}
        """)
        let hourly = try #require(json?["hourly"] as? [String: Any])
        #expect((hourly["time"] as? [Any])?.count == 4)
        #expect((hourly["temperature_2m"] as? [Any])?.count == 4)
        #expect((hourly["et0_fao_evapotranspiration"] as? [Any])?.count == 2)
    }

    @Test
    func missingSunshineKeepsTheDays() async throws {
        let (_, json) = try await respond(path: "/v1/forecast?models=ukmo_seamless", body: """
        {"daily":{"time":[1,2,3],"temperature_2m_max":[1.0,2.0,3.0],"sunshine_duration":[3600.0,null,null]}}
        """)
        var daily = try #require(json?["daily"] as? [String: Any])
        func decoded() throws -> Components.Schemas.DailyResponse {
            try JSONDecoder().decode(
                Components.Schemas.DailyResponse.self, from: JSONSerialization.data(withJSONObject: daily))
        }
        #expect(try decoded().time.count == 3)
        #expect(try decoded().sunshine_duration == [3_600, nil, nil])
        daily["sunshine_duration"] = nil
        #expect(try decoded().sunshine_duration == nil)
    }

    @Test
    func allNullCurrentBecomesBadGateway() async throws {
        let (response, _) = try await respond(path: "/v1/forecast?models=kma_seamless", body: """
        {"current":{"time":1797192000,"cloudcover":null,"temperature":null,"wind_direction_10m":null,"weathercode":null,"windspeed":null,"precipitation":null,"is_day":0},"hourly":{"time":[1797188400,1797192000],"temperature_2m":[null,null],"weathercode":[null,null],"is_day":[0,0]}}
        """)
        #expect(response.status == .badGateway)
    }

    @Test
    func missingCurrentNeedsHourlyTemperatures() async throws {
        let (empty, _) = try await respond(path: "/v1/forecast?models=dmi_seamless", body: """
        {"hourly":{"time":[1,2],"temperature_2m":[null,null]}}
        """)
        #expect(empty.status == .badGateway)
        let (dailyOnly, _) = try await respond(path: "/v1/forecast?models=best_match", body: """
        {"daily":{"time":[1,2],"temperature_2m_max":[1.0,2.0]}}
        """)
        #expect(dailyOnly.status == .ok)
    }

    @Test(arguments: ["best_match", "icon_seamless"])
    func quarterHoursKeepNullsAndLoseBrokenFields(model: String) async throws {
        let (_, json) = try await respond(path: "/v1/forecast?models=\(model)", body: """
        {"minutely_15":{"time":[1,2,3],"temperature_2m":[1.0,null,3.0],"weathercode":["a",1,2],"precipitation":[0.1]}}
        """)
        let block = try #require(json?["minutely_15"] as? [String: Any])
        #expect(block.keys.sorted() == ["temperature_2m", "time"])
        #expect((block["temperature_2m"] as? [Any])?.count == 3)
        let (_, broken) = try await respond(path: "/v1/forecast?models=\(model)", body: """
        {"minutely_15":{"time":[1,null],"temperature_2m":[1.0,2.0]},"latitude":1.0}
        """)
        #expect(broken?["minutely_15"] == nil)
        #expect(broken?["latitude"] != nil)
    }

    @Test(arguments: ForecastModelPreference.allCases)
    func everyModelIsKnownToTheForecastQuery(_ model: ForecastModelPreference) {
        #expect(Operations.getForecast.Input.Query.modelsPayload(rawValue: model.apiValue) != nil)
    }
}
