import SwiftUI
import WidgetKit

struct DailyForecastEntryView: View {
    var entry: DailyForecastEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var isCompact: Bool { family == .systemSmall }
    private var dayCount: Int { family == .systemLarge ? 9 : 4 }
    private var rowSpacing: CGFloat { family == .systemLarge ? 12 : (isCompact ? 4 : 7) }

    var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(entry.location)
                    .font(isCompact ? .subheadline : .headline)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if let staleNote = entry.staleNote {
                    Text(staleNote)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                }
            }
            .padding(.bottom, family == .systemLarge ? 4 : 2)

            ViewThatFits(in: .horizontal) {
                rows
                rows.dynamicTypeSize(...DynamicTypeSize.xLarge)
                rows.dynamicTypeSize(...DynamicTypeSize.large)
            }
        }
        .padding(family == .systemLarge ? 16 : 12)
        .foregroundStyle(.white)
        .widgetAccentable()
        .containerBackground(for: .widget) {
            entry.backgroundGradient
                .opacity(renderingMode == .accented ? 0 : 1)
        }
        .widgetURL(.oscarPlace(entry.cityID))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var rows: some View {
        Grid(horizontalSpacing: isCompact ? 6 : 10, verticalSpacing: rowSpacing) {
            ForEach(entry.days.prefix(dayCount)) { day in
                if isCompact {
                    DailyForecastCompactRow(day: day)
                        .frame(maxHeight: .infinity)
                } else {
                    DailyForecastRow(
                        day: day,
                        minTemp: entry.minTemp,
                        maxTemp: entry.maxTemp
                    )
                    .frame(maxHeight: family == .systemLarge ? .infinity : nil)
                }
            }
        }
    }
}

struct DailyForecastRow: View {
    let day: DayForecast
    let minTemp: Double
    let maxTemp: Double
    var compact = false
    @Environment(\.widgetRenderingMode) private var renderingMode
    private var units: Units { SettingService.resolvedUnits }

    var body: some View {
        GridRow {
            Text(day.weekday)
                .font(.subheadline)
                .fontWeight(.semibold)
                .frame(minWidth: compact ? 30 : 48, alignment: .leading)
                .fixedSize()
                .gridColumnAlignment(.leading)
                .accessibilityLabel(
                    Text("\(day.weekday): \(units.temperatureString(day.low)) bis \(units.temperatureString(day.high))")
                )

            Group {
                Image(systemName: day.icon)
                    .symbolRenderingMode(.multicolor)
                    .font(compact ? .subheadline : .body)
                    .frame(minWidth: compact ? 24 : 30)
                    .frame(height: compact ? 18 : 22)

                Text(units.temperatureString(day.low))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(minWidth: compact ? 28 : 34, alignment: .trailing)
                    .fixedSize()
                    .gridColumnAlignment(.trailing)

                TemperatureRangeView(
                    low: day.low,
                    high: day.high,
                    focusLow: nil,
                    focusHigh: nil,
                    minTemp: minTemp,
                    maxTemp: maxTemp,
                    unit: units.temperature,
                    hasBarShadow: renderingMode == .fullColor
                )
                .frame(idealWidth: 30)
                .frame(height: 6)

                Text(units.temperatureString(day.high))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .frame(minWidth: compact ? 28 : 34, alignment: .leading)
                    .fixedSize()
                    .gridColumnAlignment(.leading)
            }
            .accessibilityHidden(true)
        }
    }
}

struct DailyForecastCompactRow: View {
    let day: DayForecast
    private var units: Units { SettingService.resolvedUnits }

    var body: some View {
        GridRow {
            Text(day.weekday)
                .font(.footnote)
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .gridColumnAlignment(.leading)
                .accessibilityLabel(
                    Text("\(day.weekday): \(units.temperatureString(day.low)) bis \(units.temperatureString(day.high))")
                )

            Group {
                Image(systemName: day.icon)
                    .symbolRenderingMode(.multicolor)
                    .font(.footnote)
                    .frame(height: 16)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Text(units.temperatureString(day.high))
                    .font(.footnote)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .fixedSize()
                    .gridColumnAlignment(.trailing)

                Text(units.temperatureString(day.low))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.7))
                    .fixedSize()
                    .gridColumnAlignment(.trailing)
            }
            .accessibilityHidden(true)
        }
    }
}
