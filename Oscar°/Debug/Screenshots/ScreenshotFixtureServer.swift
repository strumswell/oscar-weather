#if DEBUG

import Foundation
import HTTPTypes
import OpenAPIRuntime

final class ScreenshotFixtureServer: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool {
        guard ScreenshotMode.active, let url = request.url else { return false }
        return route(for: url) != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let staged = Self.stagedFetch(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let (body, response) = staged
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    // MARK: - Staged responses (non-URLProtocol paths)

    static func stagedResponse(for url: URL) -> (body: Data, contentType: String)? {
        guard ScreenshotMode.active, let route = route(for: url) else { return nil }
        return try? route(url)
    }

    static func stagedFetch(_ request: URLRequest) -> (Data, HTTPURLResponse)? {
        guard let url = request.url, let staged = stagedResponse(for: url) else { return nil }
        let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": staged.contentType]
        )!
        return (staged.body, response)
    }

    // MARK: - Routing

    private typealias Route = (URL) throws -> (Data, String)

    private static func json(_ make: @escaping (URL) -> Any) -> Route {
        { url in (try JSONSerialization.data(withJSONObject: make(url)), "application/json") }
    }

    private static func radarImage(_ make: @escaping (URL) -> Data) -> Route {
        { url in (make(url), "image/webp") }
    }

    private static func rawGrid(_ make: @escaping (URL) -> Data) -> Route {
        { url in (make(url), "application/octet-stream") }
    }

    private static func isBatchForecast(_ url: URL) -> Bool {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "latitude" }?.value?.contains(",") == true
    }

    private static func route(for url: URL) -> Route? {
        guard let host = url.host() else { return nil }
        let path = url.path()

        switch host {
        case "api.open-meteo.com" where path.hasPrefix("/v1/forecast"):
            return json { url in
                if isBatchForecast(url) {
                    return ScreenshotFixtures.conditionsBatchJSON(for: url)
                }
                return ScreenshotFixtures.forecastJSON()
            }
        case "geocoding-api.open-meteo.com":
            return json { _ in ScreenshotFixtures.geocodeSearchJSON() }
        case "air-quality-api.open-meteo.com":
            return json { _ in ScreenshotFixtures.airQualityJSON() }
        case "ensemble-api.open-meteo.com":
            return json { _ in ScreenshotFixtures.ensembleJSON() }
        case "archive-api.open-meteo.com":
            return json { url in ScreenshotFixtures.archiveJSON(for: url) }
        default:
            break
        }

        guard url.absoluteString.hasPrefix(radarBaseURL) else { return nil }

        if path.hasPrefix("/radar/series") {
            return json { url in ScreenshotFixtures.precipSeriesJSON(for: url) }
        }
        if path.hasPrefix("/stations/nearby") {
            return json { _ in ScreenshotFixtures.stationsJSON() }
        }
        if path.hasPrefix("/webcams") {
            return json { _ in ["webcams": [Any]()] }
        }
        if path.hasPrefix("/weather-alerts/point") {
            return json { _ in ScreenshotFixtures.alertsJSON() }
        }
        // The notifications scene must never register against the real backend.
        if path.hasPrefix("/notifications") {
            return json { _ in
                ["subscriptionId": "screenshot-subscription", "apiKey": "screenshot-key"]
            }
        }

        let parts = path.split(separator: "/").map(String.init)
        guard parts.first == "radar" || parts.first == "clouds", parts.count >= 3 else { return nil }
        let isClouds = parts.first == "clouds"

        switch (parts.count, parts[2]) {
        case (3, "frames"):
            return json { _ in SyntheticRadar.framesJSON() }
        case (3, "motion"):
            return json { _ in SyntheticRadar.motionJSON() }
        case (3, "cells"):
            return json { _ in SyntheticRadar.cellsJSON() }
        case (3, "coverage") where !isClouds:
            return rawGrid { _ in SyntheticRadar.coverage() }
        case (4, "snow") where parts[3] == "terrain" && !isClouds:
            return rawGrid { _ in SyntheticRadar.snowTerrain() }
        case (4, "snow") where parts[3] == "relief" && !isClouds:
            return rawGrid { _ in SyntheticRadar.snowRelief() }
        case (5, "snow") where parts[3] == "field" && !isClouds:
            let key = parts[4]
            return rawGrid { _ in SyntheticRadar.snowField(key: key) }
        case (5, "frames") where parts[4] == "grid":
            let key = parts[3]
            if isClouds {
                return rawGrid { _ in SyntheticRadar.cloudRawGrid(frameKey: key) }
            }
            return rawGrid { _ in SyntheticRadar.rawGrid(frameKey: key) }
        case (8, "frames") where parts[4] == "tiles":
            let key = parts[3]
            guard let z = Int(parts[5]), let x = Int(parts[6]), let y = Int(parts[7]) else { return nil }
            return radarImage { _ in SyntheticRadar.tilePNG(frameKey: key, z: z, x: x, y: y) }
        default:
            return nil
        }
    }
}

struct ScreenshotFixtureMiddleware: ClientMiddleware {
    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        if let url = URL(string: baseURL.absoluteString + (request.path ?? "")),
           let staged = ScreenshotFixtureServer.stagedResponse(for: url) {
            var response = HTTPResponse(status: .ok)
            response.headerFields[.contentType] = staged.contentType
            return (response, HTTPBody(staged.body))
        }
        return try await next(request, body, baseURL)
    }
}
#endif
