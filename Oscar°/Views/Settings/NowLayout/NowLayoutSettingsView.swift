import SwiftUI

struct NowLayoutSettingsView: View {
    enum Part { case metrics, sections }

    var resetPlacement: ToolbarItemPlacement = .topBarTrailing

    @Environment(Weather.self) private var weather
    private let settingsService = SettingService.shared
    @State private var part: Part = .metrics
    @State private var isNarrow = false

    private var isDefault: Bool {
        settingsService.arrangementsAreDefault
            && settingsService.headMetricOrder == HeadMetric.allCases
            && settingsService.hiddenHeadMetrics == HeadMetric.defaultHidden
            && settingsService.windDirectionFormat == .letters
            && settingsService.chosenStationIDs.isEmpty
    }

    private var metricsFull: Bool {
        settingsService.headMetrics.count >= HeadMetric.maxShown
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Bearbeiten", selection: $part) {
                Text("Kennzahlen").tag(Part.metrics)
                Text("Abschnitte").tag(Part.sections)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 4)

            switch part {
            case .metrics:
                NowLayoutPreview()
                    .padding(16)
                metricsList
            case .sections:
                NowLayoutCanvas(frames: isNarrow ? Array(LayoutFrame.device.prefix(1)) : LayoutFrame.device)
                    .id(isNarrow)
                    .padding(.vertical, 16)
            }
        }
        .onGeometryChange(for: Bool.self, of: { $0.size.width < 480 }) { isNarrow = $0 }
        .background(Color(uiColor: .systemGroupedBackground))
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Ansicht")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: resetPlacement) {
                Button("Standard wiederherstellen", systemImage: "slider.horizontal.2.arrow.trianglehead.counterclockwise", action: restoreDefault)
                    .disabled(isDefault)
            }
        }
    }

    private var metricsList: some View {
        List {
            Section {
                metricRows(.forecast)
            } header: {
                HStack {
                    Text("Vorhersage")
                    Spacer()
                    Text("\(settingsService.headMetrics.count) von \(HeadMetric.maxShown) ausgewählt")
                }
            }
            Section {
                metricRows(.station)
            } header: {
                HStack {
                    Text("Messstationen")
                    Spacer(minLength: 12)
                    stationMenu
                }
            } footer: {
                if weather.headStation == nil {
                    Text("Keine Messstation in der Nähe")
                } else if stationMetrics.contains(where: { $0.value(in: weather) == nil }) {
                    Text("Werte mit „–“ sendet diese Station gerade nicht.")
                }
            }
        }
    }

    private var stationMetrics: [HeadMetric] {
        settingsService.headMetricOrder.filter { $0.source == .station }
    }

    private func metricRows(_ source: HeadMetric.Source) -> some View {
        let hasStation = weather.headStation != nil
        // Without a station we only list what is still selected, so it can be deselected.
        let metrics = settingsService.headMetricOrder.filter {
            $0.source == source && (source == .forecast || hasStation || !settingsService.hiddenHeadMetrics.contains($0))
        }
        return ForEach(metrics, id: \.self, content: metricRow)
            .onMove { settingsService.moveHeadMetrics(in: source, from: $0, to: $1) }
            .moveDisabled(source == .station && !hasStation)
    }

    private func metricRow(_ metric: HeadMetric) -> some View {
        let value = metric.value(in: weather)
        let isHidden = settingsService.hiddenHeadMetrics.contains(metric)
        let isDisabled = isHidden && (metricsFull || (metric.source == .station && value == nil))
        let direction = windDirection(of: metric)
        return HStack(spacing: 0) {
            CheckRow(isOn: !isHidden) {
                settingsService.hiddenHeadMetrics.formSymmetricDifference([metric])
            } label: {
                Label { Text(metric.title) } icon: { Image(systemName: metric.systemImage(in: weather)) }
                    .labelStyle(.settingsIcon(metric.tint))
                Spacer(minLength: direction == nil ? nil : 0)
                if direction == nil {
                    Text(value ?? "–")
                        .foregroundStyle(.secondary)
                        .layoutPriority(1)
                }
            }
            if let direction {
                windDirectionMenu(value: value ?? "–", direction: direction)
                    .opacity(isDisabled ? 0.5 : 1)
            }
        }
        .disabled(isDisabled)
    }

    private func windDirection(of metric: HeadMetric) -> Double? {
        switch metric {
        case .windDirection: weather.forecast.current?.wind_direction_10m ?? 225
        case .stationWindDirection: weather.headStation?.current.wind_direction_deg
        default: nil
        }
    }

    @ViewBuilder
    private var stationMenu: some View {
        if let station = weather.headStation {
            let units = settingsService.units
            Menu {
                Toggle("Automatisch", isOn: Binding(
                    get: { weather.chosenStation == nil },
                    set: { _ in weather.chooseStation(nil) }))
                Section {
                    ForEach(weather.stations) { option in
                        let reported = stationMetrics.filter { $0.value(from: option) != nil }.count
                        Toggle(isOn: Binding(
                            get: { weather.chosenStation?.id == option.id },
                            set: { _ in weather.chooseStation(option.id) })) {
                                Text(verbatim: option.name)
                                Text("\(units.distanceString(option.distance_km)) · \(reported) von \(stationMetrics.count) Werten")
                                if settingsService.favoriteStationIDs.contains(option.id) {
                                    Image(systemName: "star.fill")
                                }
                            }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        Text(verbatim: "\(station.name) · \(units.distanceString(station.distance_km))")
                        Text(verbatim: station.name)
                    }
                    .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .imageScale(.small)
                }
                .font(.footnote)
                .padding(.vertical, 11)
                .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .padding(.vertical, -11) // larger tap area without a taller header
            .accessibilityLabel(Text("Station"))
            .accessibilityValue(Text(verbatim: station.name))
            .accessibilityIdentifier("layout.station")
        }
    }

    private func windDirectionMenu(value: String, direction: Double) -> some View {
        @Bindable var settings = settingsService
        return Menu {
            Picker("Windrichtung", selection: $settings.windDirectionFormat) {
                ForEach(WindDirectionFormat.allCases, id: \.self) { format in
                    Text(verbatim: format.string(direction))
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: value)
                Image(systemName: "chevron.up.chevron.down")
                    .imageScale(.small)
            }
            .foregroundStyle(Color.secondary)
            .padding(.leading, 12)
            .padding(.vertical, 11)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .padding(.vertical, -11) // larger tap area without a taller row
        .accessibilityLabel(Text("Windrichtung"))
        .accessibilityValue(Text(verbatim: value))
    }

    private func restoreDefault() {
        withAnimation(.snappy) {
            settingsService.resetArrangements()
            settingsService.headMetricOrderRaw = nil
            settingsService.shownHeadMetricsRaw = nil
            settingsService.windDirectionFormat = .letters
            settingsService.chosenStationIDs = []
        }
    }
}

private struct CheckRow<Content: View>: View {
    let isOn: Bool
    let toggle: () -> Void
    @ViewBuilder let label: Content

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button {
            withAnimation(.snappy, toggle)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.tertiary), .tint)
                    .contentTransition(.symbolEffect(.replace))
                label
            }
            .opacity(isEnabled ? 1 : 0.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
