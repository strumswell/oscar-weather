import Charts
import SwiftUI

struct UVDataPoint: Identifiable {
    let id: Int
    let time: Date
    let value: Double

    static func points(time: [Double], uvIndex: [Double]) -> [UVDataPoint] {
        let count = min(time.count, uvIndex.count)
        return (0..<count).map { index in
            UVDataPoint(
                id: index,
                time: Date(timeIntervalSince1970: time[index]),
                value: uvIndex[index]
            )
        }
    }
}

struct UVChart: View {
    let points: [UVDataPoint]
    let time: [Double]
    let maxTimeRange: ClosedRange<Date>
    let referenceDate: Date
    let timeZone: TimeZone

    @State private var selectedDate: Date?
    @State private var pillCover: ClosedRange<Date>?

    private var maxYValue: Double {
        let highestValue = points.map(\.value).max() ?? 0
        return max(13, ceil(highestValue))
    }

    private var severityBands: [(lower: Double, upper: Double, color: Color)] {
        UVIndexCategory.allCases.map {
            (lower: $0.range.lowerBound, upper: min($0.range.upperBound, maxYValue), color: $0.color)
        }
    }

    private var accessibilitySummary: String {
        guard let peak = points.map(\.value).max() else { return "" }
        return String(localized: "UV-Index bis \(Int(peak.rounded())) (\(UVIndexCategory(uvIndex: peak).localizedTitle))")
    }

    var body: some View {
        let past = points.filter { $0.time <= referenceDate }
        let future = points.filter { $0.time >= referenceDate }

        Chart {
            ForEach(severityBands.enumerated(), id: \.offset) { _, band in
                RectangleMark(
                    xStart: .value("Start", maxTimeRange.lowerBound),
                    xEnd: .value("End", maxTimeRange.upperBound),
                    yStart: .value("Min", band.lower),
                    yEnd: .value("Max", band.upper)
                )
                .foregroundStyle(band.color.opacity(0.1))
            }

            HourlyChartUtilities.nowMark(at: referenceDate)

            ForEach(past) { dataPoint in
                LineMark(
                    x: .value("Hour", dataPoint.time),
                    y: .value(String(localized: "UV-Index"), dataPoint.value),
                    series: .value("Segment", "uv-past")
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(Color.primary.opacity(0.45))
                .lineStyle(.init(lineWidth: 3))
            }

            ForEach(future) { dataPoint in
                LineMark(
                    x: .value("Hour", dataPoint.time),
                    y: .value(String(localized: "UV-Index"), dataPoint.value),
                    series: .value("Segment", "uv-future")
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(Color.primary)
                .lineStyle(.init(lineWidth: 3))
            }

            HourlyChartUtilities.daySeparatorMarks(time: time, timeZone: timeZone)
            if let selectedDate, selectedDataPoint(for: selectedDate) != nil {
                RuleMark(x: .value("Selected", selectedDate))
                    .foregroundStyle(.gray.opacity(0.35))
                    .lineStyle(.init(lineWidth: 2))
            }
        }
        .chartLegend(.hidden)
        .chartXAxis { HourlyChartUtilities.sixHourAxisMarks(timeZone: timeZone, hiding: pillCover) }
        .chartYAxis {
            AxisMarks(values: [0.0, 3.0, 6.0, 8.0, 11.0]) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let numericValue = value.as(Double.self) {
                        Text("\(Int(numericValue))")
                    }
                }
            }
        }
        .chartYScale(domain: 0...maxYValue)
        .chartXScale(domain: maxTimeRange)
        .chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: 108_000)
        .chartXSelection(value: .snapped(to: 3600, $selectedDate))
        .chartReadout(at: selectedDate) { date in
            if let selectedData = selectedDataPoint(for: date) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.primary)
                        .frame(width: 6, height: 6)

                    Text("UV: \(selectedData.value, specifier: "%.1f")")
                        .font(.caption2)
                        .foregroundStyle(.primary)
                }
                .padding(8)
                .background(.background.opacity(0.9).shadow(.drop(radius: 4)), in: .rect(cornerRadius: 8))
            }
        }
        .chartScrubPill(at: selectedDate, timeZone: timeZone, cover: $pillCover)
        .frame(height: 220)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("UV-Index-Verlauf"))
        .accessibilityValue(accessibilitySummary)
    }

    private func selectedDataPoint(for selectedDate: Date) -> UVDataPoint? {
        points.min {
            abs($0.time.timeIntervalSince(selectedDate)) < abs($1.time.timeIntervalSince(selectedDate))
        }
    }

}
