import SwiftUI

struct NowLayoutPreview: View {
    private let settingsService = SettingService.shared

    var body: some View {
        SkyBand {
            PreviewHead()
                .frame(maxWidth: .infinity)
                .frame(height: 260)
        }
        .animation(.snappy, value: settingsService.headMetrics)
        .accessibilityHidden(true)
    }
}

struct SkyBand<Content: View>: View {
    @ViewBuilder let content: Content

    @Environment(Weather.self) private var weather
    @Environment(Location.self) private var location
    @State private var snapshotCache = AtmosphereSnapshotCache()

    var body: some View {
        let snapshot = weather.forecast.hourly != nil
            ? snapshotCache.snapshot(from: weather, at: location.coordinates)
            : .twilight
        content
            .background(AtmosphereSampler.skyGradient(snapshot: snapshot, horizon: AtmosphereSampler.appHorizon))
            .clipShape(.rect(cornerRadius: 26))
            .environment(\.colorScheme, .dark)
    }
}

struct PreviewHead: View {
    @Environment(Weather.self) private var weather
    @Environment(Location.self) private var location
    private let settingsService = SettingService.shared

    var body: some View {
        VStack(spacing: 4) {
            Text(location.name)
                .font(.title3.weight(.medium))
                .lineLimit(1)
            Text(SettingService.shared.units.temperatureString(weather.forecast.current?.temperature))
                .font(.system(size: 88, weight: .thin))
            ViewThatFits(in: .horizontal) {
                metricsRow(spacing: 18)
                    .fixedSize()
                metricsRow(spacing: 10)
            }
            .font(.subheadline.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(minHeight: 20)
        }
        .foregroundStyle(.white)
        .shadow(radius: 3)
        .padding(.horizontal, 10)
    }

    private func metricsRow(spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(settingsService.headMetrics) { metric in
                if let value = metric.value(in: weather) {
                    HeadMetricLabel(metric: metric, value: value)
                }
            }
        }
    }
}
