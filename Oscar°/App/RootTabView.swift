// App root: Orte / Wetter / Karten tabs, app-wide refresh triggers and the shared sheets.

import SwiftUI
import WidgetKit

struct RootTabView: View {
    private let settingsService = SettingService.shared
    @Environment(Weather.self) private var weather: Weather
    @Environment(Location.self) private var location: Location
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var presentation = NowPresentationCoordinator()
    @State private var modelFallbackToast: String?

    var body: some View {
        @Bindable var presentation = presentation
        let selection = Binding(
            get: { presentation.selectedTab },
            set: { tab in
                if tab == .places, presentation.selectedTab == .places {
                    presentation.placesSearchRequests += 1
                }
                presentation.selectedTab = tab
            }
        )
        ZStack(alignment: .top) {
            if settingsService.classicTheme {
                ClassicWeatherView()
            } else {
                TabView(selection: selection) {
                    Tab("Orte", systemImage: "location.fill", value: AppTab.places) {
                        LocationsView()
                            .tint(.primary)
                    }
                    Tab("Wetter", systemImage: "cloud.sun", value: AppTab.forecast) {
                        NowView()
                    }
                    Tab("Karten", systemImage: "globe.europe.africa", value: AppTab.maps) {
                        WeatherMapDetailView(settingsService: settingsService)
                            .tint(.primary)
                            .environment(\.colorScheme, .dark)
                    }
                }
                .tabBarMinimizeBehavior(horizontalSizeClass == .regular || presentation.selectedTab == .maps || presentation.isNudgeOut ? .never : .onScrollDown)
                .tint(.primary)
                .layerPickerInspector(isPresented: $presentation.isLayerPickerPresented,
                                      settingsService: settingsService,
                                      asSheet: horizontalSizeClass == .compact) {
                    presentation.selectLayer($0, $1)
                }
            }

            if let message = modelFallbackToast, presentation.sheet == nil {
                ToastBanner(message: message)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task {
                        try? await Task.sleep(for: .seconds(5))
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeInOut(duration: 0.3)) { modelFallbackToast = nil }
                    }
            }
        }
        .sheet(item: $presentation.sheet, content: NowSheetView.init)
        .preferredColorScheme(windowScheme)
        .onOpenURL(perform: openDeepLink)
        .environment(presentation)
        .focusedSceneValue(presentation)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            refreshWeatherData(isForeground: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .weatherRefreshNeeded, object: nil)) { _ in
            refreshWeatherData()
        }
        .onChange(of: weather.lastUpdated) { _, updated in
            if updated != nil, LocationService.shared.knownCoordinates() != nil { recordUsageConditions() }
        }
        .onChange(of: LocationService.shared.gpsAuthorized) { _, authorized in
            if !authorized { CityService.shared.selectSavedPlaceIfNoGPS() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .forecastModelFallback)) { _ in
            withAnimation(.spring(duration: 0.4)) {
                modelFallbackToast = String(localized: "Außerhalb des Modells – Automatik aktiv.")
            }
        }
    }

    private var windowScheme: ColorScheme? {
        let onboarding = OnboardingCoordinator.shared
        let chosen = settingsService.appearance.colorScheme
        if onboarding.isPresented { return onboarding.skyBehindStatusBar ? .dark : chosen }
        if settingsService.classicTheme { return .dark }
        return presentation.selectedTab == .places ? chosen : .dark
    }

    private func openDeepLink(_ url: URL) {
        guard url.scheme == "oscar" else { return }
        switch url.host {
        case "place": presentation.selectedTab = .forecast
        case "radar": presentation.selectedTab = .maps
        default: return
        }
        guard let id = url.oscarCityID,
              let target = WidgetCity(id: id) else { return }
        let cityService = CityService.shared
        if target.isCurrentLocation {
            if LocationService.shared.gpsAuthorized, cityService.getSelectedCity() != nil {
                cityService.disableAllCities()
            }
            return
        }
        let city = cityService.cities.first {
            abs($0.lat - target.latitude) < 0.0001 && abs($0.lon - target.longitude) < 0.0001
        }
        if let city, !city.selected {
            cityService.toggleActiveCity(city: city)
        }
    }

    private func recordUsageConditions() {
        UsageStatsStore.shared.recordConditions(
            temperature: weather.forecast.current?.temperature,
            temperatureUnit: "°C",
            wind: weather.forecast.current?.windspeed,
            windUnit: "km/h",
            precipitation: weather.forecast.current?.precipitation,
            precipitationUnit: "mm",
            uv: environmentValue(from: weather.air.hourly?.uv_index, time: weather.air.hourly?.time ?? []),
            place: location.name
        )
    }

    private func refreshWeatherData(isForeground: Bool = false) {
        withAnimation(.easeInOut(duration: 0.3)) { modelFallbackToast = nil }
        Task {
            await weather.refresh(location: location, onlyIfStale: isForeground)
            Task { await NotificationSettingsManager.shared.syncLocationUpdate() }
            if isForeground {
                WidgetCenter.shared.reloadAllTimelines()
            }
            ControlCenter.shared.reloadControls(ofKind: "WeatherControl")
        }
    }
}

struct OscarCommands: Commands {
    @FocusedValue(NowPresentationCoordinator.self) private var presentation

    var body: some Commands {
        CommandMenu("Wetter") {
            Group {
                Button("Orte") { presentation?.selectedTab = .places }
                    .keyboardShortcut("1")
                Button("Wetter") { presentation?.selectedTab = .forecast }
                    .keyboardShortcut("2")
                Button("Karten") { presentation?.selectedTab = .maps }
                    .keyboardShortcut("3")
                Divider()
                Button("Aktualisieren") {
                    NotificationCenter.default.post(name: .weatherRefreshNeeded, object: nil)
                }
                .keyboardShortcut("r")
            }
            .disabled(presentation == nil)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Einstellungen") { presentation?.present(.settings) }
                .keyboardShortcut(",")
                .disabled(presentation == nil)
        }
    }
}

#Preview {
    RootTabView()
        .environment(Weather())
        .environment(Location())
        .preferredColorScheme(.dark)
}
