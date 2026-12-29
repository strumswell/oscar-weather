import CoreLocation
import SwiftUI
import WidgetKit

@main
struct Oscar_Watch_Watch_AppApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var weather: Weather
    @State private var location: Location
    @State private var lastRefreshStart: Date?

    init() {
        let location = Location()
        let weather = MainActor.assumeIsolated {
            UnitSync.shared.start()
            let weather = Weather()
            #if DEBUG
            if ScreenshotMode.bootstrap() {
                location.coordinates = CLLocationCoordinate2D(
                    latitude: ScreenshotFixtures.latitude,
                    longitude: ScreenshotFixtures.longitude
                )
                location.name = "Leipzig"
                return weather
            }
            #endif
            if let snapshot = WeatherSnapshotStore.load() {
                weather.apply(snapshot: snapshot, location: location)
            }
            return weather
        }
        _location = State(initialValue: location)
        _weather = State(initialValue: weather)
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(weather)
                .environment(location)
                .onReceive(NotificationCenter.default.publisher(for: .weatherRefreshNeeded)) { _ in
                    lastRefreshStart = nil
                    refresh()
                }
                .onChange(of: LocationService.shared.authStatus, initial: true) { _, status in
                    guard status == .denied || status == .restricted else { return }
                    CityService.shared.selectSavedPlaceIfNoGPS()
                }
                .task(id: scenePhase) {
                    if scenePhase == .active { await weather.keepUpdating(at: location) }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            refresh()
        }
    }

    private func refresh() {
        if !ScreenshotMode.active, !weather.hasContent, weather.loadState != .failed,
           let snapshot = WeatherSnapshotStore.load() {
            weather.apply(snapshot: snapshot, location: location)
        }

        if let lastRefreshStart, (0..<60).contains(Date.now.timeIntervalSince(lastRefreshStart)) {
            return
        }
        lastRefreshStart = .now

        Task {
            await weather.refresh(location: location, onlyIfStale: true)
            weather.updateTime()
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
