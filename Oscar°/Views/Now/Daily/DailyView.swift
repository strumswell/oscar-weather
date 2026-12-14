import SwiftUI

struct DailyView: View {
  var expandsDays = false
  var fadesInScroll = true

  @Environment(Weather.self) private var weather: Weather
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(NowPresentationCoordinator.self) private var presentation
  private let settingsService = SettingService.shared
  @State private var expandedDay: Int? = 0

  @ScaledMetric private var weekdayColumnWidth: CGFloat = 45
  @ScaledMetric private var temperatureColumnWidth: CGFloat = 37
  @ScaledMetric private var dayIconSize: CGFloat = 30

  var body: some View {
    let showsPlaceholders = shouldShowPlaceholders
    let dayNumber = showsPlaceholders ? placeholderDayCount : dailyDisplayCount
    let temperatureScale = displayedTemperatureScale
    let heading = String(localized: "\(dayNumber)-Tage", comment: "Headline for Daily View")
    let units = settingsService.units

    VStack(alignment: .leading) {
      NowSectionHeader(showMore: hasDays ? { expandsDays ? presentation.present(.ensemble) : presentDetails(day: 0) } : nil) {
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
          ForEach(0..<dayNumber, id: \.self) { dayPos in
            let isExpanded = expandsDays && expandedDay == dayPos
            let canOpen = opensDetails(dayPos)
            if dayPos > 0 { Divider() }
            Button {
              guard canOpen else { return }
              if expandsDays {
                withAnimation(.snappy) { expandedDay = isExpanded ? nil : dayPos }
              } else {
                presentDetails(day: dayPos)
              }
            } label: {
              dayRow(
                dayPos,
                scale: temperatureScale,
                units: units,
                isExpanded: expandsDays ? isExpanded : nil
              )
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(dayAccessibilityLabel(dayPos, units: units))
            .accessibilityHint(canOpen ? rowHint(isExpanded: isExpanded) : Text(verbatim: ""))

            if isExpanded, let day = dayRange(dayPos) {
              DayDetailView(day: day, startTime: dayPos == 0 ? Date.now.timeIntervalSince1970 : day.lowerBound + 12 * 3_600)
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
  private func dayRow(
    _ dayPos: Int,
    scale: (min: Double, max: Double),
    units: Units,
    isExpanded: Bool? = nil
  ) -> some View {
    let rowTemperatures = temperatureRow(for: dayPos)
    let weekday = Text(getWeekDay(timestamp: weather.forecast.daily?.time[dayPos] ?? 0.0))
      .foregroundStyle(Color(uiColor: .label))
      .bold()
    let icon = Image(decorative: getWeatherIcon(pos: dayPos))
      .resizable()
      .scaledToFit()
      .frame(width: dayIconSize, height: dayIconSize)
    let precipitation = ZStack(alignment: .trailing) {
      Text(units.precipitationString(88.8)).hidden()
      Text(units.precipitationString(
        weather.forecast.daily?.precipitation_sum?[dayPos] ?? 0,
        weatherCode: weather.forecast.daily?.weathercode?[dayPos]
      ))
    }
    .font(.caption.monospacedDigit())
    .lineLimit(1)
    .fixedSize()
    .foregroundStyle(Color(uiColor: .label))
    let low = Text(units.temperatureString(rowTemperatures.labelLow))
    let range = TemperatureRangeView(
      low: rowTemperatures.barLow, high: rowTemperatures.barHigh,
      focusLow: rowTemperatures.focusLow,
      focusHigh: rowTemperatures.focusHigh,
      minTemp: scale.min, maxTemp: scale.max,
      unit: units.temperature
    )
    .frame(height: rowTemperatures.focusLow == nil ? 5 : 28)
    let high = Text(units.temperatureString(rowTemperatures.labelHigh))
    let chevron = isExpanded.map { isExpanded in
      Image(systemName: "chevron.down")
        .font(.caption2.weight(.bold))
        .foregroundStyle(.secondary)
        .rotationEffect(.degrees(isExpanded ? 180 : 0))
        .opacity(opensDetails(dayPos) ? 1 : 0)
        .accessibilityHidden(true)
    }
    return Group {
      if dynamicTypeSize.isAccessibilitySize {
        VStack(spacing: 6) {
          HStack {
            weekday
              .fixedSize()
            icon
            Spacer(minLength: 8)
            precipitation
            chevron
          }
          HStack {
            low
            range
            high
          }
        }
      } else {
        HStack {
          weekday
            .frame(width: weekdayColumnWidth, alignment: .leading)
          icon
          precipitation
          low
            .frame(width: temperatureColumnWidth, alignment: .trailing)
          range
          high
            .frame(width: temperatureColumnWidth, alignment: .leading)
          chevron
        }
      }
    }
    .padding(.vertical, 8)
    .contentShape(.rect)
  }

  private func dayAccessibilityLabel(_ dayPos: Int, units: Units) -> String {
    let daily = weather.forecast.daily
    let row = temperatureRow(for: dayPos)
    let date = Date(timeIntervalSince1970: daily?.time[dayPos] ?? 0)
    let precipitation = units.precipitationString(daily?.precipitation_sum?[dayPos] ?? 0, weatherCode: daily?.weathercode?[dayPos])
    return [
      SettingService.formattedWeekday(date, timeZone: weather.forecast.locationTimeZone),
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
    weather.isLoading && dailyDisplayCount == 0
  }

  private var dailyDisplayCount: Int {
    guard let daily = weather.forecast.daily else {
      return 0
    }

    let availableCount = [
      daily.time.count,
      daily.weathercode?.count ?? 0,
      daily.precipitation_sum?.count ?? 0,
      daily.temperature_2m_min?.count ?? 0,
      daily.temperature_2m_max?.count ?? 0
    ].min() ?? 0

    return min(availableCount, 12)
  }

  private var hasDays: Bool {
    dailyDisplayCount > 0
  }

  private var displayedTemperatureScale: (min: Double, max: Double) {
    let rowTemperatures = (0..<dailyDisplayCount).map { temperatureRow(for: $0) }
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

  func getWeekDay(timestamp: Double) -> String {
    SettingService.formattedShortWeekday(
      Date(timeIntervalSince1970: timestamp), timeZone: weather.forecast.locationTimeZone)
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
    let noon = day == 0 ? nil : dailyTemperature(weather.forecast.daily?.time, at: day).map {
      Date(timeIntervalSince1970: $0 + 12 * 3_600)
    }
    presentation.present(.hourly(noon))
  }
}

private struct DailyPlaceholderRow: View {
  var body: some View {
    HStack {
      RoundedRectangle(cornerRadius: 3)
        .frame(width: 35, height: 15)
        .frame(width: 45, alignment: .leading)
      Circle()
        .frame(width: 30, height: 30)
      RoundedRectangle(cornerRadius: 3)
        .frame(width: 42, height: 12)
        .frame(width: 50)
      RoundedRectangle(cornerRadius: 3)
        .frame(width: 25, height: 15)
        .frame(width: 37, alignment: .trailing)
      Capsule()
        .frame(height: 5)
      RoundedRectangle(cornerRadius: 3)
        .frame(width: 25, height: 15)
        .frame(width: 37, alignment: .leading)
    }
    .foregroundStyle(.secondary.opacity(0.28))
    .padding(.vertical, 8)
    .accessibilityHidden(true)
  }
}
