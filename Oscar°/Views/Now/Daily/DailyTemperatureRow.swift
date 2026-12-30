import Foundation

struct DailyTemperatureRow {
  let labelLow: Double
  let labelHigh: Double
  let barLow: Double
  let barHigh: Double
  let focusLow: Double?
  let focusHigh: Double?

  static func dailyOnly(low: Double, high: Double) -> DailyTemperatureRow {
    DailyTemperatureRow(
      labelLow: low,
      labelHigh: high,
      barLow: low,
      barHigh: high,
      focusLow: nil,
      focusHigh: nil
    )
  }
}

extension Weather {
  func temperatureRow(for dayIndex: Int) -> DailyTemperatureRow {
    let dailyLow = forecast.daily?.temperature_2m_min?[safe: dayIndex] ?? 0
    let dailyHigh = forecast.daily?.temperature_2m_max?[safe: dayIndex] ?? 0

    guard SettingService.shared.dailyForecastDaytimeTemperaturesEnabled else {
      return DailyTemperatureRow.dailyOnly(low: dailyLow, high: dailyHigh)
    }

    guard let timeframeTemperatures = timeframeTemperatures(for: dayIndex) else {
      return DailyTemperatureRow.dailyOnly(low: dailyLow, high: dailyHigh)
    }

    switch SettingService.shared.dailyForecastDaytimeTemperatureDisplayMode {
    case .replaceValues:
      return DailyTemperatureRow.dailyOnly(
        low: timeframeTemperatures.low,
        high: timeframeTemperatures.high
      )
    case .overlayOnDailyRange:
      return DailyTemperatureRow(
        labelLow: dailyLow,
        labelHigh: dailyHigh,
        barLow: dailyLow,
        barHigh: dailyHigh,
        focusLow: timeframeTemperatures.low,
        focusHigh: timeframeTemperatures.high
      )
    }
  }

  private func timeframeTemperatures(for dayIndex: Int) -> (low: Double, high: Double)? {
    guard let hourlyTimes = forecast.hourly?.time,
          let hourlyTemperatures = forecast.hourly?.temperature_2m,
          let interval = daytimeTemperatureInterval(for: dayIndex) else {
      return nil
    }

    let intervalTemperatures = zip(hourlyTimes, hourlyTemperatures)
      .compactMap { timestamp, temperature -> Double? in
        guard timestamp >= interval.start && timestamp <= interval.end else { return nil }
        return temperature
      }

    guard let low = intervalTemperatures.min(),
          let high = intervalTemperatures.max() else {
      return nil
    }

    return (low, high)
  }

  private func daytimeTemperatureInterval(for dayIndex: Int) -> (start: Double, end: Double)? {
    switch SettingService.shared.dailyForecastDaytimeTemperatureRangeMode {
    case .sunriseSunset:
      guard let sunrise = forecast.daily?.sunrise?[safe: dayIndex],
            let sunset = forecast.daily?.sunset?[safe: dayIndex],
            sunrise <= sunset else {
        return nil
      }

      return (sunrise, sunset)
    case .customHours:
      guard let dayTimestamp = forecast.daily?.time[safe: dayIndex] else {
        return nil
      }

      let timeZone = forecast.locationTimeZone
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = timeZone

      let dayDate = Date(timeIntervalSince1970: TimeInterval(dayTimestamp))
      let startHour = SettingService.shared.dailyForecastDaytimeCustomStartHour
      let endHour = SettingService.shared.dailyForecastDaytimeCustomEndHour

      guard let startDate = calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: dayDate),
            let endDate = calendar.date(bySettingHour: endHour, minute: 0, second: 0, of: dayDate),
            startDate <= endDate else {
        return nil
      }

      return (startDate.timeIntervalSince1970, endDate.timeIntervalSince1970)
    }
  }
}
