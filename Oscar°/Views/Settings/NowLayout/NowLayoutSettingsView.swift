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
                ForEach(settingsService.headMetricOrder, id: \.self) { metric in
                    let isHidden = settingsService.hiddenHeadMetrics.contains(metric)
                    let isDisabled = metricsFull && isHidden
                    HStack(spacing: 0) {
                        CheckRow(isOn: !isHidden) {
                            settingsService.hiddenHeadMetrics.formSymmetricDifference([metric])
                        } label: {
                            Label { Text(metric.title) } icon: { Image(systemName: metric.systemImage(in: weather)) }
                                .labelStyle(.settingsIcon(metric.tint))
                            Spacer(minLength: metric == .windDirection ? 0 : nil)
                            if metric != .windDirection {
                                Text(metric.value(in: weather) ?? "–")
                                    .foregroundStyle(.secondary)
                                    .layoutPriority(1)
                            }
                        }
                        if metric == .windDirection {
                            windDirectionMenu
                                .opacity(isDisabled ? 0.5 : 1)
                        }
                    }
                    .disabled(isDisabled)
                }
                .onMove { settingsService.headMetricOrder.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                HStack {
                    Text("Unter der Temperatur")
                    Spacer()
                    Text("\(settingsService.headMetrics.count) von \(HeadMetric.maxShown)")
                }
            }
        }
    }

    private var windDirectionMenu: some View {
        @Bindable var settings = settingsService
        let value = HeadMetric.windDirection.value(in: weather) ?? "–"
        let direction = weather.forecast.current?.wind_direction_10m ?? 225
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
