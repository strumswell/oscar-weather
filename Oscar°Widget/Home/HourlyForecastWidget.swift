import SwiftUI
import WidgetKit

struct ForecastHourCurve: View {
    let entry: HomeEntry
    let count: Int
    @Environment(\.widgetRenderingMode) private var renderingMode
    private var units: Units { SettingService.resolvedUnits }

    var body: some View {
        let hours = [now] + entry.hours.prefix(count)
        VStack(spacing: 5) {
            GeometryReader { geometry in
                plot(hours, in: geometry.size)
            }
            HStack(spacing: 0) {
                ForEach(hours) { hour in
                    VStack(spacing: 3) {
                        Image(systemName: hour.icon)
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 13.5))
                            .frame(height: 18)
                        Text(hour.label)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .shadow(color: .black.opacity(renderingMode == .fullColor ? 0.5 : 0), radius: 1.5, y: 0.5)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: hours.map(summary).joined(separator: ", ")))
    }

    private var now: ForecastHour {
        ForecastHour(
            id: -1,
            label: String(localized: "Jetzt"),
            icon: entry.icon,
            temperature: entry.temperatureNow,
            precipitation: 0
        )
    }

    private func summary(_ hour: ForecastHour) -> String {
        let rain = hour.precipitation > 0 ? " " + units.precipitationString(hour.precipitation) : ""
        return "\(hour.label): \(units.temperatureString(hour.temperature))\(rain)"
    }

    private func plot(_ hours: [ForecastHour], in size: CGSize) -> some View {
        let step = size.width / CGFloat(hours.count)
        let rainHeight = size.height * 0.23
        let showsAmount = size.height >= 70
        let amountHeight: CGFloat = showsAmount ? 13 : 0
        let wettest = hours.filter { $0.precipitation > 0 }.max { $0.precipitation < $1.precipitation }
        let bottomSpace = wettest == nil ? 6 : rainHeight + amountHeight + 6
        let curve = HourCurve(
            temperatures: hours.map(\.temperature),
            top: 22,
            bottom: size.height - bottomSpace
        )
        let columns = Array(zip(hours.indices, hours))

        return ZStack {
            if let wettest {
                Rectangle()
                    .fill(.white.opacity(0.5))
                    .frame(height: 0.5)
                    .position(x: size.width / 2, y: size.height)
                ForEach(columns, id: \.1.id) { index, hour in
                    if hour.precipitation > 0 {
                        let height = max(3, rainHeight * RainIntensity.fraction(hour.precipitation))
                        let x = step * (CGFloat(index) + 0.5)
                        UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2)
                            .fill(Color(hex: 0xB5ECFF))
                            .frame(width: step * 0.64, height: height)
                            .position(x: x, y: size.height - height / 2)
                        if showsAmount, hour.id == wettest.id {
                            Text(units.precipitationString(hour.precipitation))
                                .font(.caption2.weight(.semibold))
                                .monospacedDigit()
                                .fixedSize()
                                .position(x: min(max(x, 24), size.width - 24), y: size.height - height - 8)
                        }
                    }
                }
            }
            Group {
                Path { path in
                    path.addLines(stride(from: 0, through: CGFloat(hours.count - 1), by: 0.05).map {
                        CGPoint(x: step * ($0 + 0.5), y: curve.y(at: $0))
                    })
                }
                .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                Circle()
                    .fill(.white)
                    .frame(width: 9, height: 9)
                    .position(x: step / 2, y: curve.y(at: 0))
            }
            .widgetAccentable()
            ForEach(columns, id: \.1.id) { index, hour in
                Text(units.temperatureString(hour.temperature))
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: step)
                    .position(
                        x: step * (CGFloat(index) + 0.5),
                        y: curve.top(around: CGFloat(index), reach: 14 / step) - 8
                    )
            }
        }
    }
}

struct HourCurve {
    static let minimumSpan = 8.0

    private let points: [CGFloat]
    private let slopes: [CGFloat]

    init(temperatures: [Double], top: CGFloat, bottom: CGFloat) {
        let low = temperatures.min() ?? 0
        let high = temperatures.max() ?? 0
        let scale = max(bottom - top, 0) / max(high - low, Self.minimumSpan)
        let points: [CGFloat] = temperatures.map { (top + bottom) / 2 + ((low + high) / 2 - $0) * scale }
        let steps = zip(points.dropFirst(), points).map { $0 - $1 }
        self.points = points
        slopes = points.indices.map { index in
            guard let before = index > 0 ? steps[index - 1] : steps.first,
                  let after = index < steps.count ? steps[index] : steps.last,
                  before * after > 0 else { return 0 }
            return 2 * before * after / (before + after)
        }
    }

    func y(at position: CGFloat) -> CGFloat {
        guard points.count > 1 else { return points.first ?? 0 }
        let position = min(max(position, 0), CGFloat(points.count - 1))
        let index = min(Int(position), points.count - 2)
        let t = position - CGFloat(index)
        let start = points[index]
        let end = points[index + 1]
        let ease = t * t * (3 - 2 * t)
        let bend = t * (1 - t) * ((1 - t) * slopes[index] - t * slopes[index + 1])
        return start + (end - start) * ease + bend
    }

    func top(around position: CGFloat, reach: CGFloat) -> CGFloat {
        min(y(at: position) - 6, y(at: position - reach), y(at: position + reach))
    }
}

struct HourlyForecastWidget: Widget {
    let kind: String = "HourlyForecastWidget"

    var body: some WidgetConfiguration {
        placeConfiguration(kind: kind, source: HomeProvider()) { entry in
            NowTodayEntryView(entry: entry, isHourly: true)
        }
        .contentMarginsDisabled()
        .configurationDisplayName(String(localized: "Stundenvorhersage"))
        .description(String(localized: "Aktuelles Wetter und die nächsten Stunden. Kündigt sich Regen an, erscheint hier der Regenverlauf."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

#Preview("Klein", as: .systemSmall) {
    HourlyForecastWidget()
} timeline: {
    HomeEntry.drySample
    HomeEntry.rainLaterSample
    HomeEntry.rainSample
    HomeEntry.rainNowSample
}

#Preview("Mittel", as: .systemMedium) {
    HourlyForecastWidget()
} timeline: {
    HomeEntry.drySample
    HomeEntry.rainLaterSample
    HomeEntry.rainSample
    HomeEntry.rainNowSample
}

#Preview("Groß", as: .systemLarge) {
    HourlyForecastWidget()
} timeline: {
    HomeEntry.drySample
    HomeEntry.rainLaterSample
    HomeEntry.rainSample
    HomeEntry.rainNowSample
}
