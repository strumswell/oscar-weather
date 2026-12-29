import SwiftUI

struct DailyRow: View {
  let date: Date
  let timeZone: TimeZone
  let icon: String
  let precipitation: Double
  let precipitationCode: Double?
  let highestPrecipitation: Double
  let temperatures: DailyTemperatureRow
  let minTemp: Double
  let maxTemp: Double
  let units: Units
  let canOpen: Bool
  let isExpanded: Bool?

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @ScaledMetric(relativeTo: .caption2) private var dayColumnWidth: CGFloat = 28
  @ScaledMetric private var iconSize: CGFloat = 30

  var body: some View {
    let today = String(localized: "today.short", defaultValue: "Heute")
    let day = VStack(alignment: .leading, spacing: -2) {
      ZStack(alignment: .leading) {
        Text(today).hidden()
        Text(isToday ? today : SettingService.formattedShortWeekday(date, timeZone: timeZone))
      }
      .font(.caption2.weight(.semibold))
      .foregroundStyle(.primary.opacity(0.7))
      ZStack(alignment: .leading) {
        Text(verbatim: "88").hidden()
        Text(SettingService.formattedDayOfMonth(date, timeZone: timeZone))
      }
      .font(.body.weight(.semibold).monospacedDigit())
    }
    .fixedSize()
    let icon = Image(decorative: icon)
      .resizable()
      .scaledToFit()
      .frame(width: iconSize, height: iconSize)
    let precipitation = precipitationLabel(alignment: .trailing)
      .font(.caption.monospacedDigit())
    let low = Text(units.temperatureString(temperatures.labelLow)).fixedSize()
    let range = TemperatureRangeView(
      low: temperatures.barLow, high: temperatures.barHigh,
      focusLow: temperatures.focusLow,
      focusHigh: temperatures.focusHigh,
      minTemp: minTemp, maxTemp: maxTemp,
      unit: units.temperature
    )
    .frame(height: temperatures.focusLow == nil ? 5 : 28)
    let high = Text(units.temperatureString(temperatures.labelHigh)).fixedSize()
    let chevron = isExpanded.map { isExpanded in
      Image(systemName: "chevron.down")
        .font(.caption2.weight(.bold))
        .foregroundStyle(.secondary)
        .rotationEffect(.degrees(isExpanded ? 180 : 0))
        .opacity(canOpen ? 1 : 0)
        .accessibilityHidden(true)
    }

    let temperatureColumns = HStack {
      temperatureColumn(temperatures.labelLow, alignment: .trailing)
      range
        .frame(minWidth: 48, idealWidth: 48)
      temperatureColumn(temperatures.labelHigh, alignment: .leading)
      chevron
    }

    ViewThatFits(in: .horizontal) {
      if !dynamicTypeSize.isAccessibilitySize {
        HStack {
          day
            .frame(width: dayColumnWidth, alignment: .leading)
            .padding(.trailing, 4)
          icon
          precipitation
            .padding(.trailing, 8)
          temperatureColumns
        }
        HStack {
          day
            .frame(width: dayColumnWidth, alignment: .leading)
          VStack(spacing: 0) {
            icon
            precipitationLabel(alignment: .center)
              .font(.caption2.monospacedDigit())
          }
          .padding(.horizontal, 6)
          temperatureColumns
        }
      }
      VStack(spacing: 6) {
        HStack {
          day
          icon
          Spacer(minLength: 8)
          precipitation
          chevron
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        HStack {
          low
          range
          high
        }
      }
    }
    .padding(.vertical, 8)
    .contentShape(.rect)
  }

  private var isToday: Bool {
    var calendar = Calendar.current
    calendar.timeZone = timeZone
    return calendar.isDate(date, inSameDayAs: DeviceClock.now)
  }

  // Hidden widest values keep the columns equally wide in every row.
  private func precipitationLabel(alignment: Alignment) -> some View {
    ZStack(alignment: alignment) {
      Text(units.precipitationString(highestPrecipitation)).hidden()
      Text(units.precipitationString(0.01)).hidden()
      Text(units.precipitationString(precipitation, weatherCode: precipitationCode))
    }
    .lineLimit(1)
    .fixedSize()
  }

  private func temperatureColumn(_ temperature: Double, alignment: Alignment) -> some View {
    ZStack(alignment: alignment) {
      Text(units.temperatureString(minTemp)).hidden()
      Text(units.temperatureString(maxTemp)).hidden()
      Text(units.temperatureString(temperature))
    }
    .monospacedDigit()
    .fixedSize()
  }
}
