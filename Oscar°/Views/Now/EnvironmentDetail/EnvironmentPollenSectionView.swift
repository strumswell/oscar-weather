import SwiftUI

struct EnvironmentPollenSectionView: View {
    let currentPollen: [PollenSnapshot]
    let dominantPollen: PollenSnapshot?
    let dominantPollenSeverityColor: Color
    let time: [Double]
    let alder: [Double?]
    let birch: [Double?]
    let grass: [Double?]
    let mugwort: [Double?]
    let ragweed: [Double?]
    let maxTimeRange: ClosedRange<Date>
    let referenceDate: Date
    let timeZone: TimeZone
    let initialChartScrollPosition: Date
    let chartScrollSynchronizer: ChartScrollSynchronizer
    let chartTimelineVersion: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if currentPollen.isEmpty {
                DetailCard {
                    EnvironmentDetailEmptyStateView(
                        title: "Keine Pollendaten verfügbar",
                        message: "Für den aktuellen Zeitraum liegen keine Pollendaten vor."
                    )
                }
            } else {
                DetailCard {
                    EnvironmentDetailHeaderView(
                        title: "Pollen",
                        value: dominantPollen?.label ?? "--",
                        badge: dominantPollen.map { LocalizedStringKey($0.tierLabel) } ?? "Keine Daten",
                        color: dominantPollenSeverityColor
                    )

                    PollenChart(
                        series: PollenSeries.build(time: time, alder: alder, birch: birch, grass: grass, mugwort: mugwort, ragweed: ragweed),
                        time: time,
                        maxTimeRange: maxTimeRange,
                        referenceDate: referenceDate,
                        timeZone: timeZone
                    )
                    .synchronizedChartScroll(
                        initialX: initialChartScrollPosition,
                        using: chartScrollSynchronizer
                    )
                    .id(chartTimelineVersion)
                }

                DetailCard {
                    Text("Aktuelle Werte")
                        .font(.headline)
                        .foregroundStyle(.primary)

                    ForEach(currentPollen.enumerated(), id: \.element.id) { index, pollen in
                        if index > 0 {
                            Divider().overlay(Color.primary.opacity(0.08))
                        }

                        LabeledContent {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(Int(pollen.value.rounded()))")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(pollen.color)

                                Text("Pollen/m³")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: pollen.label)
                                Text(LocalizedStringKey(pollen.tierLabel))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
    }
}
