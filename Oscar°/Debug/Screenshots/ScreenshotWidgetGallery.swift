#if DEBUG

import CoreLocation
import SwiftUI

struct ScreenshotWidgetGallery: View {
    private static let center = CLLocationCoordinate2D(
        latitude: ScreenshotFixtures.latitude,
        longitude: ScreenshotFixtures.longitude
    )

    private static let small = CGSize(width: 170, height: 170)
    private static let medium = CGSize(width: 364, height: 170)
    private static let margin: CGFloat = 16
    private static let loading = Color(red: 0.2, green: 0.22, blue: 0.28)

    @State private var home: HomeEntry?
    @State private var radar: RadarSnapshotRenderer.Rendered?
    @State private var rain: RainTimelineEntry?
    @State private var station: StationsEntry?
    @State private var wind: WindLockScreenEntry?
    @State private var daily: DailyForecastEntry?

    private var homeReady: Bool { home?.hasRain == true }
    private var rainReady: Bool { rain?.points.isEmpty == false }
    private var stationReady: Bool { station?.head != nil }
    private var windReady: Bool { wind?.speed != nil }
    private var dailyReady: Bool { daily?.days.isEmpty == false }

    private var isLoaded: Bool {
        homeReady && radar != nil && rainReady && stationReady && windReady && dailyReady
    }

    private static var hasBasemap: Bool {
        guard let record = WidgetBasemapStore.load(
            size: WidgetBasemapStore.smallCompositeSize, style: MapBasemapStyle.fiord.rawValue
        )?.record else { return false }
        return (record.south...record.north).contains(center.latitude)
            && (record.west...record.east).contains(center.longitude)
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hue: 0.65, saturation: 0.55, brightness: 0.35),
                         Color(hue: 0.62, saturation: 0.6, brightness: 0.16)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 26) {
                HStack(spacing: 24) {
                    tile(Self.small) {
                        if let home {
                            ForecastSmallView(entry: home)
                                .foregroundStyle(.white)
                        }
                    } background: {
                        home?.backgroundGradient
                    }
                    tile(Self.small) {
                        if let radar {
                            RadarMapTile(image: radar.image, frameDate: radar.frameDate ?? WidgetClock.now(), isOffline: false)
                                .environment(\.colorScheme, .dark)
                        }
                    } background: {
                        RadarWidgetStyle.fiord.mapTone
                    }
                }

                tile(Self.medium) {
                    if let rain {
                        RainTimelineWidgetView(entry: rain)
                            .padding(Self.margin)
                    }
                } background: {
                    rain.map { $0.sky ?? .rainyDay }
                }

                HStack(spacing: 24) {
                    tile(Self.small) {
                        if let station {
                            StationHomeView(station: station.head, isDay: station.isDay, isMedium: false, timeZone: station.timeZone)
                        }
                    } background: {
                        station.map { StationSky(isDay: $0.isDay) }
                    }
                    tile(Self.small) {
                        if let wind {
                            WindDialView(entry: wind)
                                .padding(Self.margin)
                        }
                    } background: {
                        wind.map { $0.sky ?? LinearGradient(colors: [.sunriseStart, .sunnyDayEnd], startPoint: .top, endPoint: .bottom) }
                    }
                }

                tile(Self.medium) {
                    if let daily {
                        DailyForecastEntryView(entry: daily)
                    }
                } background: {
                    daily?.backgroundGradient
                }
            }
            .accessibilityIdentifier(
                isLoaded ? "screenshot.widgetGallery.ready" : "screenshot.widgetGallery.loading"
            )
        }
        .task { await load() }
    }

    private func tile<Content: View, Background: View>(
        _ size: CGSize,
        @ViewBuilder content: () -> Content,
        @ViewBuilder background: () -> Background
    ) -> some View {
        content()
            .frame(width: size.width, height: size.height)
            .background {
                ZStack {
                    Self.loading
                    background()
                }
            }
            .clipShape(.rect(cornerRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.35), radius: 22, y: 12)
    }

    private func load() async {
        let storyNow = ScreenshotFixtures.storyNow
        WidgetClock.now = { storyNow }
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier) {
            try? FileManager.default.removeItem(at: group.appending(path: "WidgetCache"))
        }
        WidgetBasemapStore.registerRequestedStyle(MapBasemapStyle.fiord.rawValue)
        let name = ScreenshotFixtures.leipzig.name
        let place = WidgetPlace(coordinates: Self.center, name: name)
        for _ in 0..<6 {
            if radar == nil {
                await WidgetBasemapRenderer.refreshIfNeeded()
                if Self.hasBasemap {
                    radar = await RadarSnapshotRenderer.render(center: Self.center, size: WidgetBasemapStore.smallCompositeSize)
                }
            }
            if !homeReady {
                home = try? await HomeProvider().entries(for: place, family: .systemSmall).first
            }
            if !rainReady {
                rain = try? await RainTimelineProvider().entries(for: place, family: .systemMedium).first
            }
            if !stationReady {
                station = try? await StationsProvider().entries(for: place, family: .systemSmall).first
            }
            if !windReady {
                wind = try? await WindProvider().entries(for: place, family: .systemSmall).first
            }
            if !dailyReady {
                daily = try? await DailyForecastProvider().forecastEntry(
                    coordinates: Self.center, locationName: name, cityID: nil, family: .systemMedium
                )
            }
            if isLoaded { return }
            try? await Task.sleep(for: .seconds(3))
        }
    }
}
#endif
