import SwiftUI

struct DailyView: View {
  var expandsDays = false
  var fadesInScroll = true

  @Environment(Weather.self) private var weather: Weather
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(NowPresentationCoordinator.self) private var presentation
  private let settingsService = SettingService.shared
  @State private var expandedOffset: Int? = 0

  var body: some View {
    let showsPlaceholders = shouldShowPlaceholders
    let days = displayedDays
    let dayNumber = showsPlaceholders ? placeholderDayCount : days.count
    let temperatureScale = displayedTemperatureScale
    let heading = String(localized: "\(dayNumber)-Tage", comment: "Headline for Daily View")
    let units = settingsService.units
    let highestPrecipitation = max(88.8, weather.forecast.daily?.precipitation_sum?.prefix(days.upperBound).max() ?? 0)

    VStack(alignment: .leading) {
      NowSectionHeader(showMore: hasDays ? { expandsDays ? presentation.present(.ensemble) : presentDetails(day: days.lowerBound) } : nil) {
        Text(heading)
      }
      .padding(.bottom)

      VStack(spacing: 0) {
        if showsPlaceholders {
          ForEach(0..<placeholderDayCount, id: \.self) { dayPos in
            if dayPos > 0 { Divider() }
            DailyPlaceholderRow()
              .redacted(reason: .placeholder)
          }
        } else {
          ForEach(days, id: \.self) { dayPos in
            let offset = dayPos - days.lowerBound
            let isExpanded = expandsDays && expandedOffset == offset
            let canOpen = opensDetails(dayPos)
            if offset > 0 { Divider() }
            Button {
              guard canOpen else { return }
              if expandsDays {
                withAnimation(.snappy) { expandedOffset = isExpanded ? nil : offset }
              } else {
                presentDetails(day: dayPos)
              }
            } label: {
              DailyRow(
                date: Date(timeIntervalSince1970: weather.forecast.daily?.time[dayPos] ?? 0),
                timeZone: weather.forecast.locationTimeZone,
                icon: getWeatherIcon(pos: dayPos),
                precipitation: weather.forecast.daily?.precipitation_sum?[dayPos] ?? 0,
                precipitationCode: weather.forecast.daily?.weathercode?[dayPos],
                highestPrecipitation: highestPrecipitation,
                temperatures: temperatureRow(for: dayPos),
                minTemp: temperatureScale.min,
                maxTemp: temperatureScale.max,
                units: units,
                canOpen: canOpen,
                isExpanded: expandsDays ? isExpanded : nil
              )
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(dayAccessibilityLabel(dayPos, units: units))
            .accessibilityHint(canOpen ? rowHint(isExpanded: isExpanded) : Text(verbatim: ""))

            if isExpanded, let day = dayRange(dayPos) {
              DayDetailView(day: day, startTime: offset == 0 ? DeviceClock.now.timeIntervalSince1970 : day.lowerBound + 12 * 3_600)
                .padding(.bottom, 12)
                .transition(.opacity)
            }
          }
        }
      }
      .padding(.horizontal, 20)
      .padding(.vertical, 6)
      .cardBackground()
      .clipShape(.rect(cornerRadius: 10))
      .cardBorder()
      .font(.body)
      .padding([.leading, .trailing])
      .padding(.bottom, 20)

    }
    .accessibilityIdentifier("now.daily")
    .scrollTransition { [reduceMotion, fadesInScroll] content, phase in
      content
        .opacity(phase.isIdentity || !fadesInScroll ? 1 : 0.8)
        .scaleEffect(reduceMotion || phase.isIdentity || !fadesInScroll ? 1 : 0.99)
    }
  }
}

extension DailyView {
  private func dayAccessibilityLabel(_ dayPos: Int, units: Units) -> String {
    let daily = weather.forecast.daily
    let row = temperatureRow(for: dayPos)
    let timestamp = daily?.time[dayPos] ?? 0
    let date = Date(timeIntervalSince1970: timestamp)
    let precipitation = units.precipitationString(daily?.precipitation_sum?[dayPos] ?? 0, weatherCode: daily?.weathercode?[dayPos])
    return [
      HourlyFormatting.dayLabel(timestamp: timestamp, timeZone: weather.forecast.locationTimeZone, now: DeviceClock.now),
      SettingService.formattedDayMonth(date, timeZone: weather.forecast.locationTimeZone),
      WeatherConditionLabel.text(for: Int(dayWeatherCode(dayPos))),
      "\(String(localized: "Tiefstwert")) \(units.temperatureString(row.labelLow))",
      "\(String(localized: "Höchstwert")) \(units.temperatureString(row.labelHigh))",
      "\(String(localized: "Niederschlag")) \(precipitation)"
    ].joined(separator: ", ")
  }

  private var placeholderDayCount: Int {
    12
  }

  private var shouldShowPlaceholders: Bool {
    weather.isLoading && !hasDays
  }

  private var displayedDays: Range<Int> {
    guard let daily = weather.forecast.daily, let today = weather.forecast.dayIndex(at: DeviceClock.now) else {
      return 0..<0
    }

    let availableCount = [
      daily.time.count,
      daily.weathercode?.count ?? 0,
      daily.precipitation_sum?.count ?? 0,
      daily.temperature_2m_min?.count ?? 0,
      daily.temperature_2m_max?.count ?? 0
    ].min() ?? 0

    return today..<max(today, min(availableCount, today + 12))
  }

  private var hasDays: Bool {
    !displayedDays.isEmpty
  }

  private var displayedTemperatureScale: (min: Double, max: Double) {
    let rowTemperatures = displayedDays.map { temperatureRow(for: $0) }
    let allTemperatures = rowTemperatures.flatMap { row in
      [
        row.barLow,
        row.barHigh,
        row.focusLow,
        row.focusHigh
      ].compactMap { $0 }
    }
    let minTemp = allTemperatures.min() ?? 0
    let maxTemp = allTemperatures.max() ?? 40

    return (minTemp, maxTemp)
  }

  private func temperatureRow(for dayIndex: Int) -> DailyTemperatureRow {
    let dailyLow = dailyTemperature(weather.forecast.daily?.temperature_2m_min, at: dayIndex) ?? 0
    let dailyHigh = dailyTemperature(weather.forecast.daily?.temperature_2m_max, at: dayIndex) ?? 0

    guard settingsService.dailyForecastDaytimeTemperaturesEnabled else {
      return DailyTemperatureRow.dailyOnly(low: dailyLow, high: dailyHigh)
    }

    guard let timeframeTemperatures = timeframeTemperatures(for: dayIndex) else {
      return DailyTemperatureRow.dailyOnly(low: dailyLow, high: dailyHigh)
    }

    switch settingsService.dailyForecastDaytimeTemperatureDisplayMode {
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
    guard let hourlyTimes = weather.forecast.hourly?.time,
          let hourlyTemperatures = weather.forecast.hourly?.temperature_2m,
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
    switch settingsService.dailyForecastDaytimeTemperatureRangeMode {
    case .sunriseSunset:
      guard let sunrise = dailyTemperature(weather.forecast.daily?.sunrise, at: dayIndex),
            let sunset = dailyTemperature(weather.forecast.daily?.sunset, at: dayIndex),
            sunrise <= sunset else {
        return nil
      }

      return (sunrise, sunset)
    case .customHours:
      guard let dayTimestamp = dailyTemperature(weather.forecast.daily?.time, at: dayIndex) else {
        return nil
      }

      let timeZone = weather.forecast.locationTimeZone
      var calendar = Calendar(identifier: .gregorian)
      calendar.timeZone = timeZone

      let dayDate = Date(timeIntervalSince1970: TimeInterval(dayTimestamp))
      let startHour = settingsService.dailyForecastDaytimeCustomStartHour
      let endHour = settingsService.dailyForecastDaytimeCustomEndHour

      guard let startDate = calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: dayDate),
            let endDate = calendar.date(bySettingHour: endHour, minute: 0, second: 0, of: dayDate),
            startDate <= endDate else {
        return nil
      }

      return (startDate.timeIntervalSince1970, endDate.timeIntervalSince1970)
    }
  }

  private func dailyTemperature(_ values: [Double]?, at index: Int) -> Double? {
    guard let values, values.indices.contains(index) else {
      return nil
    }

    return values[index]
  }

  func getWeatherIcon(pos: Int) -> String {
    HourlyFormatting.weatherIconName(weatherCode: dayWeatherCode(pos), isDay: 1)
  }

  private func dayWeatherCode(_ pos: Int) -> Double {
    let daily = weather.forecast.daily
    let sums = daily?.precipitation_sum ?? []
    return HourlyFormatting.weatherCode(
      daily?.weathercode?[pos] ?? 0,
      precipitation: sums.indices.contains(pos) ? sums[pos] : nil)
  }

  private func rowHint(isExpanded: Bool) -> Text {
    guard expandsDays else { return Text("Öffnet die stündliche Vorhersage für diesen Tag") }
    return isExpanded ? Text("Klappt das Diagramm ein") : Text("Zeigt das Diagramm")
  }

  private func dayRange(_ day: Int) -> ClosedRange<Double>? {
    guard let times = weather.forecast.daily?.time, times.indices.contains(day) else { return nil }
    let end = times.indices.contains(day + 1) ? times[day + 1] : times[day] + 86_400
    return times[day]...end
  }

  private func opensDetails(_ day: Int) -> Bool {
    guard let lastHour = weather.forecast.hourly?.time.last,
          let dayStart = dailyTemperature(weather.forecast.daily?.time, at: day) else { return false }
    return dayStart + 12 * 3_600 <= lastHour
  }

  private func presentDetails(day: Int) {
    guard hasDays else { return }
    let noon = day == displayedDays.lowerBound ? nil : dailyTemperature(weather.forecast.daily?.time, at: day).map {
      Date(timeIntervalSince1970: $0 + 12 * 3_600)
    }
    presentation.present(.hourly(noon))
  }
}

private struct DailyPlaceholderRow: View {
  var body: some View {
    HStack {
      HStack {
        RoundedRectangle(cornerRadius: 3)
          .frame(width: 24, height: 30)
          .frame(width: 32, alignment: .leading)
        Circle()
          .frame(width: 30, height: 30)
        RoundedRectangle(cornerRadius: 3)
          .frame(width: 42, height: 12)
          .frame(width: 50)
          .padding(.trailing, 8)
        RoundedRectangle(cornerRadius: 3)
          .frame(width: 25, height: 15)
      }
      Capsule()
        .frame(height: 5)
      RoundedRectangle(cornerRadius: 3)
        .frame(width: 25, height: 15)
    }
    .foregroundStyle(.secondary.opacity(0.28))
    .padding(.vertical, 8)
    .accessibilityHidden(true)
  }
}
