import SwiftUI

struct HourlyReadoutBox: View {
    let model: HourlyTimelineModel
    let layout: HourlyLensLayout

    private struct Row: Identifiable {
        let id: Int
        let color: Color
        let label: String?
        let value: String
    }

    var body: some View {
        let rows = self.rows
        if !rows.isEmpty {
            Group {
                if layout.showsDirectionArrows {
                    windGrid(rows)
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(rows) { row in
                            HStack(spacing: 5) { cells(row) }
                        }
                    }
                }
            }
            .font(.caption2.weight(.semibold).monospacedDigit())
            .padding(.horizontal, 8)
            .padding(.vertical, layout.showsDirectionArrows ? 6 : 8)
            .background(.ultraThinMaterial.opacity(0.9).shadow(.drop(radius: 4)), in: .rect(cornerRadius: 8))
        }
    }

    private func windGrid(_ rows: [Row]) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if let direction = model.scrubbedWindDirection {
                HStack(spacing: 5) {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(.teal)
                        .rotationEffect(.degrees(direction + 180))
                        .frame(width: 6, height: 6)
                    Text(verbatim: WindDirectionFormat.lettersAndDegrees.string(direction))
                        .foregroundStyle(.white)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 5, verticalSpacing: 1) {
                ForEach(rows) { row in
                    GridRow { cells(row) }
                }
            }
        }
    }

    @ViewBuilder
    private func cells(_ row: Row) -> some View {
        Circle()
            .fill(row.color)
            .frame(width: 6, height: 6)
        if let label = row.label {
            Text(verbatim: label)
                .foregroundStyle(.white.opacity(0.75))
        }
        Text(verbatim: row.value)
            .foregroundStyle(.white)
            .gridColumnAlignment(.trailing)
    }

    private var rows: [Row] {
        var rows: [Row] = []
        for line in layout.lines.reversed() {
            guard let value = model.sample(line.values) else { continue }
            rows.append(Row(
                id: rows.count,
                color: line.color,
                label: line.label,
                value: layout.extremeFormat(value)
            ))
        }
        if layout.showsBars, let barsLabel = layout.barsLabel {
            let rate = model.sample(model.precipitation) ?? 0
            let isSnow = (model.sample(model.snowy) ?? 0) > 0
            rows.append(Row(
                id: rows.count,
                color: isSnow ? .cyan : .hourlyRain,
                label: isSnow ? String(localized: "Schnee") : barsLabel,
                value: model.units.precipitationString(rate)
            ))
        }
        for band in layout.bands {
            guard let value = model.sample(band.values) else { continue }
            rows.append(Row(
                id: rows.count,
                color: .hourlyCloud,
                label: band.label,
                value: layout.extremeFormat(value)
            ))
        }
        return rows
    }
}
