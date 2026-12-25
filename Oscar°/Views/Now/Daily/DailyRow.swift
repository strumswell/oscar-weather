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
  @ScaledMetric private var dayColumnWidth: CGFloat = 28
  @ScaledMetric private var temperatureColumnWidth: CGFloat = 37
  @ScaledMetric private var iconSize: CGFloat = 30

  var body: some View {
    let day = VStack(spacing: -2) {
      Text(SettingService.formattedShortWeekday(date, timeZone: timeZone))
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.primary.opacity(0.7))
      ZStack {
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
    let precipitation = ZStack(alignment: .trailing) {
      Text(units.precipitationString(highestPrecipitation)).hidden()
      Text(units.precipitationString(0.01)).hidden()
      Text(units.precipitationString(precipitation, weatherCode: precipitationCode))
    }
    .font(.caption.monospacedDigit())
    .lineLimit(1)
    .fixedSize()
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

    Group {
      if dynamicTypeSize.isAccessibilitySize {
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
      } else {
        HStack {
          HStack(spacing: 4) {
            day
              .frame(width: dayColumnWidth)
              .padding(.trailing, 4)
            icon
            precipitation
            low
              .frame(width: temperatureColumnWidth, alignment: .trailing)
          }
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
}
