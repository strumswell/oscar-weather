import Foundation
import HTTPTypes
import OpenAPIRuntime

nonisolated final class ForecastSanitizingMiddleware: ClientMiddleware {
  private static let nullableHourly: Set<String> = [
    "precipitation_probability",
    "windspeed_80m", "windspeed_180m", "winddirection_180m", "windgusts_10m",
    "soil_temperature_0cm", "soil_temperature_6cm", "soil_temperature_18cm", "soil_temperature_54cm",
    "soil_moisture_0_1cm", "soil_moisture_1_3cm", "soil_moisture_3_9cm",
    "soil_moisture_9_27cm", "soil_moisture_27_81cm",
  ]
  private static let nullableDaily: Set<String> = ["precipitation_probability_max", "sunshine_duration"]
  private static let coreHourly: Set<String> = [
    "temperature_2m", "weathercode", "precipitation", "snowfall", "is_day",
  ]
  private static let coreDaily: Set<String> = [
    "temperature_2m_max", "temperature_2m_min", "weathercode", "precipitation_sum",
  ]
  private static let requiredCurrent: Set<String> = [
    "cloudcover", "time", "temperature", "windspeed", "wind_direction_10m", "weathercode",
  ]

  func intercept(
    _ request: HTTPRequest,
    body: HTTPBody?,
    baseURL: URL,
    operationID: String,
    next: (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
  ) async throws -> (HTTPResponse, HTTPBody?) {
    let (response, responseBody) = try await next(request, body, baseURL)

    guard operationID == "getForecast",
      (200...299).contains(response.status.code),
      let responseBody
    else {
      return (response, responseBody)
    }
    let data = try await Data(collecting: responseBody, upTo: 10 * 1024 * 1024)
    guard var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
      return (response, HTTPBody(data))
    }

    if root["current"] == nil,
      let temperatures = (root["hourly"] as? [String: Any])?["temperature_2m"] as? [Any],
      temperatures.allSatisfy({ $0 is NSNull })
    {
      return (HTTPResponse(status: .badGateway), nil)
    }
    sanitizeMinutely(&root)

    let models = queryParameters(from: request)["models"]
    if let models, models != "best_match" {
      sanitizeSeries(&root, key: "hourly", coreFields: Self.coreHourly, nullableFields: Self.nullableHourly)
      sanitizeSeries(&root, key: "daily", coreFields: Self.coreDaily, nullableFields: Self.nullableDaily)
    }
    guard sanitizeCurrent(&root) else {
      return (HTTPResponse(status: .badGateway), nil)
    }
    sanitizeUnits(&root, request: request)

    guard let cleaned = try? JSONSerialization.data(withJSONObject: root) else {
      return (response, HTTPBody(data))
    }
    return (response, HTTPBody(cleaned))
  }

  private func sanitizeMinutely(_ root: inout [String: Any]) {
    guard let block = root["minutely_15"] as? [String: Any], let time = block["time"] as? [NSNumber] else {
      root.removeValue(forKey: "minutely_15")
      return
    }
    root["minutely_15"] = block.filter { _, values in
      guard let values = values as? [Any], values.count == time.count else { return false }
      return values.allSatisfy { $0 is NSNumber || $0 is NSNull }
    }
  }

  private func sanitizeSeries(
    _ root: inout [String: Any], key: String, coreFields: Set<String>, nullableFields: Set<String>
  ) {
    guard var block = root[key] as? [String: Any],
      let time = block["time"] as? [Any]
    else { return }

    var validLength = time.count

    for field in Array(block.keys) where field != "time" {
      guard let array = block[field] as? [Any] else { continue }
      if nullableFields.contains(field) {
        validLength = min(validLength, array.count)
        continue
      }
      let firstNull = array.firstIndex { $0 is NSNull } ?? array.count
      if firstNull == 0 {
        block.removeValue(forKey: field)
      } else if coreFields.contains(field) {
        validLength = min(validLength, firstNull)
      } else {
        block[field] = Array(array.prefix(firstNull))
      }
    }

    validLength = max(0, validLength)
    for field in Array(block.keys) {
      guard let array = block[field] as? [Any], array.count > validLength else { continue }
      block[field] = Array(array.prefix(validLength))
    }

    root[key] = block
  }

  private static let currentToHourly: [String: String] = [
    "time": "time",
    "temperature": "temperature_2m",
    "cloudcover": "cloudcover",
    "windspeed": "windspeed_10m",
    "wind_direction_10m": "winddirection_10m",
    "weathercode": "weathercode",
    "precipitation": "precipitation",
    "is_day": "is_day",
  ]

  private func sanitizeCurrent(_ root: inout [String: Any]) -> Bool {
    guard var current = root["current"] as? [String: Any] else { return true }

    let hourly = root["hourly"] as? [String: Any]
    let hourlyTime = hourly?["time"] as? [Any]
    let currentTime = (current["time"] as? NSNumber)?.doubleValue
    let index = hourlyIndex(for: currentTime, in: hourlyTime)

    var fieldsToFill = Set(current.keys.filter { (current[$0] as? NSNull) != nil })
    for required in Self.requiredCurrent where current[required] == nil {
      fieldsToFill.insert(required)
    }

    for field in fieldsToFill {
      if let value = hourlyValue(for: field, at: index, hourly: hourly) {
        current[field] = value
      } else if field == "temperature" {
        return false
      } else if Self.requiredCurrent.contains(field) {
        current[field] = 0
      } else {
        current.removeValue(forKey: field)
      }
    }
    root["current"] = current
    return true
  }

  private func sanitizeUnits(_ root: inout [String: Any], request: HTTPRequest) {
    let query = queryParameters(from: request)
    let speedUnit = Self.speedUnit(query["windspeed_unit"] ?? query["wind_speed_unit"])
    let tempUnit = Self.temperatureUnit(query["temperature_unit"])
    let precipUnit = Self.precipitationUnit(query["precipitation_unit"])

    for key in ["hourly_units", "daily_units", "current_units"] {
      guard var units = root[key] as? [String: Any] else { continue }
      for field in Array(units.keys) where (units[field] as? String) == "undefined" {
        units[field] = Self.resolvedUnit(
          for: field, speed: speedUnit, temperature: tempUnit, precipitation: precipUnit)
      }
      root[key] = units
    }
  }

  private func queryParameters(from request: HTTPRequest) -> [String: String] {
    guard let path = request.path, let components = URLComponents(string: path) else { return [:] }
    var parameters: [String: String] = [:]
    for item in components.queryItems ?? [] {
      if let value = item.value { parameters[item.name] = value }
    }
    return parameters
  }

  private static func speedUnit(_ raw: String?) -> String {
    switch raw {
    case "ms": return "m/s"
    case "mph": return "mph"
    case "kn": return "kn"
    default: return "km/h"
    }
  }

  private static func temperatureUnit(_ raw: String?) -> String {
    raw == "fahrenheit" ? "°F" : "°C"
  }

  private static func precipitationUnit(_ raw: String?) -> String {
    raw == "inch" ? "inch" : "mm"
  }

  private static func resolvedUnit(
    for field: String, speed: String, temperature: String, precipitation: String
  ) -> String {
    let name = field.lowercased()
    if name.contains("winddirection") || name.contains("wind_direction") { return "°" }
    if name.contains("windspeed") || name.contains("wind_speed")
      || name.contains("windgust") || name.contains("wind_gust") { return speed }
    if name.contains("soil_moisture") { return "m³/m³" }
    if name.contains("temperature") || name.contains("dewpoint") || name.contains("dew_point") {
      return temperature
    }
    if name.contains("humidity") || name.contains("cloudcover") || name.contains("cloud_cover") {
      return "%"
    }
    if name.contains("pressure") { return "hPa" }
    if name.contains("snowfall") || name.contains("snow_depth") || name.contains("snow_height") {
      return "cm"
    }
    if name.contains("precipitation") || name.contains("rain") || name.contains("showers") {
      return precipitation
    }
    return ""
  }

  private func hourlyIndex(for time: Double?, in hourlyTime: [Any]?) -> Int? {
    guard let hourlyTime, !hourlyTime.isEmpty else { return nil }
    guard let time else { return 0 }
    var index = 0
    for (i, value) in hourlyTime.enumerated() {
      guard let stamp = (value as? NSNumber)?.doubleValue, stamp <= time else { break }
      index = i
    }
    return index
  }

  private func hourlyValue(for currentField: String, at index: Int?, hourly: [String: Any]?) -> Any? {
    guard let index,
      let hourlyField = Self.currentToHourly[currentField],
      let array = hourly?[hourlyField] as? [Any],
      array.indices.contains(index)
    else { return nil }
    let value = array[index]
    return value is NSNull ? nil : value
  }
}
