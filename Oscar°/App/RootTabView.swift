// App root: Orte / Wetter / Karten tabs, app-wide refresh triggers and the shared sheets.

import SwiftUI
import WidgetKit

struct RootTabView: View {
    private let settingsService = SettingService.shared
    @Environment(Weather.self) private var weather: Weather
    @Environment(Location.self) private var location: Location
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var presentation = NowPresentationCoordinator()
    @State private var pendingLink: URL?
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
                        NavigationStack {
                            WeatherMapDetailView(settingsService: settingsService)
                        }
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
        .accessibilityHidden(OnboardingCoordinator.shared.isPresented)
        .sheet(item: $presentation.sheet, content: NowSheetView.init)
        .preferredColorScheme(windowScheme)
        .onOpenURL { pendingLink = $0 }
        .onChange(of: pendingLink) { openPendingLinks() }
        .onChange(of: NotificationSettingsManager.shared.openedLink, initial: true) { openPendingLinks() }
        .onChange(of: scenePhase) { openPendingLinks() }
        .environment(presentation)
        .focusedSceneValue(presentation)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            refreshWeatherData(isForeground: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .weatherRefreshNeeded, object: nil)) { notification in
            refreshWeatherData(onlyIfStale: notification.userInfo?["force"] == nil)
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

    private func openPendingLinks() {
        guard scenePhase == .active else { return }
        if let link = pendingLink {
            pendingLink = nil
            openDeepLink(link)
        }
        if let link = NotificationSettingsManager.shared.openedLink {
            NotificationSettingsManager.shared.openedLink = nil
            openDeepLink(link)
        }
    }

    private func openDeepLink(_ url: URL) {
        guard url.scheme == "oscar", let host = url.host, ["place", "radar", "alerts"].contains(host) else { return }
        let placeChanged = selectPlace(of: url)
        presentation.sheet = nil
        switch host {
        case "radar":
            settingsService.showRadarLayer()
            presentation.selectedTab = .maps
            NotificationCenter.default.post(name: .mapCenterOnPlace, object: nil)
        case "alerts":
            presentation.selectedTab = .forecast
            let generation = placeChanged ? weather.refreshGeneration : weather.alertsGeneration
            let place = CityService.shared.getSelectedCity()
            if !placeChanged { Task { await weather.refresh(location: location, onlyIfStale: true) } }
            Task {
                guard await weather.awaitAlerts(newerThan: generation, timeout: .seconds(30)),
                      !weather.alerts.displayInfos.isEmpty,
                      presentation.selectedTab == .forecast,
                      presentation.sheet == nil,
                      CityService.shared.getSelectedCity() == place else { return }
                presentation.present(.alerts)
            }
        default:
            presentation.selectedTab = .forecast
        }
    }

    private func selectPlace(of url: URL) -> Bool {
        guard let linkID = url.oscarCityID else { return false }
        let id = linkID == WidgetCity.notificationPlaceID ? NotificationSettingsManager.shared.notificationPlaceID : linkID
        guard let target = WidgetCity(id: id) else { return false }
        let cityService = CityService.shared
        if target.isCurrentLocation {
            guard LocationService.shared.gpsAuthorized, cityService.getSelectedCity() != nil else { return false }
            cityService.disableAllCities()
            return true
        }
        let city = cityService.cities.first {
            abs($0.lat - target.latitude) < 0.0001 && abs($0.lon - target.longitude) < 0.0001
        }
        guard let city, !city.selected else { return false }
        cityService.toggleActiveCity(city: city)
        return true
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

    private func refreshWeatherData(isForeground: Bool = false, onlyIfStale: Bool = true) {
        withAnimation(.easeInOut(duration: 0.3)) { modelFallbackToast = nil }
        Task {
            await weather.refresh(location: location, onlyIfStale: onlyIfStale)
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
                    NotificationCenter.default.post(name: .weatherRefreshNeeded, object: nil, userInfo: ["force": true])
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
