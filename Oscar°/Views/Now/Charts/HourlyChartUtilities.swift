import Charts
import Foundation
import SwiftUI

extension Binding where Value == Date? {
    static func snapped(to interval: TimeInterval, _ source: Binding<Date?>) -> Binding<Date?> {
        Binding(
            get: { source.wrappedValue },
            set: { newValue in
                let snapped = newValue.map { date in
                    Date(timeIntervalSince1970: (date.timeIntervalSince1970 / interval).rounded() * interval)
                }
                if snapped != source.wrappedValue {
                    source.wrappedValue = snapped
                }
            }
        )
    }
}

enum HourlyChartUtilities {
    static func calendar(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        return calendar
    }

    static func dayChangeIndices(time: [Double], calendar: Calendar) -> [Int] {
        guard time.count > 1 else { return [] }

        return time.indices.dropFirst().filter { index in
            let previousDate = Date(timeIntervalSince1970: time[index - 1])
            let currentDate = Date(timeIntervalSince1970: time[index])
            return !calendar.isDate(previousDate, inSameDayAs: currentDate)
        }
    }

    static func dayAbbreviation(from date: Date, timeZone: TimeZone) -> String {
        date.formatted(Date.FormatStyle(timeZone: timeZone).weekday(.abbreviated))
    }

    static func hourString(from date: Date, timeZone: TimeZone) -> String {
        SettingService.formattedTime(date, timeZone: timeZone, showsMinutes: false)
    }

    static func shortWeekday(_ date: Date, timeZone: TimeZone) -> String {
        date.formatted(Date.FormatStyle(timeZone: timeZone).weekday(.short))
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    static func pillLabel(day: String?, value: String) -> Text {
        let ink = Color(light: .white, dark: Color(white: 0.07))
        let main = Text(verbatim: value).foregroundStyle(ink)
        let label = day.map { Text("\(Text(verbatim: $0).foregroundStyle(ink.opacity(0.55))) \(main)") } ?? main
        return label.font(.system(size: 11, weight: .semibold).monospacedDigit())
    }

    static func scrubPill(
        _ label: Text,
        centerX: CGFloat,
        top: CGFloat,
        width: CGFloat,
        context: GraphicsContext
    ) -> (text: GraphicsContext.ResolvedText, rect: CGRect) {
        let text = context.resolve(label)
        let pillWidth = text.measure(in: CGSize(width: 200, height: 20)).width + 14
        let x = min(max(centerX - pillWidth / 2, 2), width - pillWidth - 2)
        return (text, CGRect(x: x, y: top, width: pillWidth, height: 14))
    }

    static func drawScrubPill(_ pill: (text: GraphicsContext.ResolvedText, rect: CGRect), in context: GraphicsContext) {
        context.fill(Path(roundedRect: pill.rect, cornerRadius: pill.rect.height / 2), with: .color(.primary))
        context.draw(pill.text, at: CGPoint(x: pill.rect.midX, y: pill.rect.midY))
    }

    @MainActor
    static func chartPill(
        at date: Date?,
        timeZone: TimeZone,
        showsDay: Bool,
        centeredLabels: Bool,
        proxy: ChartProxy,
        geometry: GeometryProxy
    ) -> (label: Text, rect: CGRect, cover: ClosedRange<Date>)? {
        guard let date, let plotFrame = proxy.plotFrame, let x = proxy.position(forX: date) else { return nil }
        let plot = geometry[plotFrame]
        let day = showsDay ? shortWeekday(date, timeZone: timeZone) : nil
        let value = SettingService.formattedTime(date, timeZone: timeZone)
        let font = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        let text = [day, value].compactMap { $0 }.joined(separator: " ")
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 14
        let minX = min(max(plot.minX + x - width / 2, 2), geometry.size.width - width - 2)
        let rect = CGRect(x: minX, y: plot.maxY + 2, width: width, height: 14)
        let before: CGFloat = centeredLabels ? 24 : 40
        let after: CGFloat = centeredLabels ? 24 : 4
        guard let lower = proxy.value(atX: rect.minX - before - plot.minX, as: Date.self),
              let upper = proxy.value(atX: rect.maxX + after - plot.minX, as: Date.self),
              lower <= upper else { return nil }
        return (pillLabel(day: day, value: value), rect, lower...upper)
    }

    static func niceStep(_ raw: Double) -> Double {
        let magnitude = pow(10, floor(log10(max(raw, 0.0001))))
        let normalized = raw / magnitude
        if normalized < 1.5 { return magnitude }
        if normalized < 3.5 { return 2 * magnitude }
        if normalized < 7.5 { return 5 * magnitude }
        return 10 * magnitude
    }
}

extension HourlyChartUtilities {
    @ChartContentBuilder
    static func daySeparatorMarks(time: [Double], timeZone: TimeZone) -> some ChartContent {
        ForEach(dayChangeIndices(time: time, calendar: calendar(in: timeZone)), id: \.self) { index in
            RuleMark(x: .value("Hour", Date(timeIntervalSince1970: time[index])))
                .foregroundStyle(.gray.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [8, 4]))
                .annotation(
                    position: .topTrailing,
                    spacing: 8,
                    overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
                ) {
                    Text(dayAbbreviation(from: Date(timeIntervalSince1970: time[index]), timeZone: timeZone))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary.opacity(0.7))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.ultraThinMaterial, in: .capsule)
                }
        }
    }

    @ChartContentBuilder
    static func currentPointMark(x: Date, series: String, value: Double) -> some ChartContent {
        PointMark(x: .value("Current Hour", x), y: .value(series, value))
            .symbol(.circle)
            .symbolSize(90)
            .foregroundStyle(.black)

        PointMark(x: .value("Current Hour", x), y: .value(series, value))
            .symbol(.circle)
            .symbolSize(42)
            .foregroundStyle(.white)
    }

    @AxisContentBuilder
    static func sixHourAxisMarks(timeZone: TimeZone, hiding cover: ClosedRange<Date>? = nil) -> some AxisContent {
        AxisMarks(values: .stride(by: .hour, count: 6, calendar: calendar(in: timeZone))) { value in
            AxisValueLabel {
                if let date = value.as(Date.self), cover?.contains(date) != true {
                    Text(hourString(from: date, timeZone: timeZone))
                }
            }
            AxisGridLine()
            AxisTick()
        }
    }
}

extension View {
    func chartScrubPill(
        at date: Date?,
        timeZone: TimeZone,
        showsDay: Bool = true,
        centeredLabels: Bool = false,
        cover: Binding<ClosedRange<Date>?>
    ) -> some View {
        chartOverlay { proxy in
            GeometryReader { geometry in
                let pill = HourlyChartUtilities.chartPill(
                    at: date, timeZone: timeZone, showsDay: showsDay, centeredLabels: centeredLabels, proxy: proxy, geometry: geometry
                )
                Canvas { context, _ in
                    if let pill {
                        HourlyChartUtilities.drawScrubPill((context.resolve(pill.label), pill.rect), in: context)
                    }
                }
                .onChange(of: pill?.cover, initial: true) { _, newCover in cover.wrappedValue = newCover }
            }
            .allowsHitTesting(false)
        }
    }
}

struct ChartLegendView: View {
    let items: [(label: String, color: Color)]
    var minimumItemWidth: CGFloat = 74

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimumItemWidth), spacing: 12)], alignment: .leading, spacing: 8) {
            ForEach(items.enumerated(), id: \.offset) { _, item in
                HStack(spacing: 6) {
                    Circle()
                        .fill(item.color)
                        .frame(width: 8, height: 8)

                    Text(verbatim: item.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
