// Saved places as live-conditions cards, search, map picker and preview before adding.

import CoreLocation
import SwiftUI

struct LocationsView: View {
    @Environment(NowPresentationCoordinator.self) private var presentation
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var searchText = ""
    @State private var searchResult: Components.Schemas.SearchResponse = .init()
    @State private var searchFailed = false
    @State private var searchRetries = 0
    @State private var isSearchInFlight = false
    @State private var isMapPresented = false
    @State private var isSearchPresented = false
    @FocusState private var isSearchFocused: Bool
    @State private var isSorting = false
    @State private var candidate: LocationCandidate?
    @State private var editTarget: LocationEditTarget?
    @State private var selectedCityURI: URL?
    @State private var selectionCount = 0
    private let client = APIClient.shared
    private var locationService = LocationService.shared
    private var conditionsStore = CityConditionsStore.shared
    private let notifications = NotificationSettingsManager.shared
    private let sync = PlacesSync.shared

    private var gpsAuthorized: Bool {
        locationService.authStatus == .authorizedWhenInUse
            || locationService.authStatus == .authorizedAlways
    }

    private var cities: [City] {
        locationService.city.cities
    }

    private var isSearching: Bool {
        !searchText.isEmpty
    }

    private var cardBackdropsPaused: Bool {
        presentation.selectedTab != .places
            || presentation.sheet != nil
            || candidate != nil
            || editTarget != nil
            || isMapPresented
    }

    var body: some View {
        NavigationStack {
            locationList
                .navigationTitle("Orte")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    if isSorting {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(role: .confirm) { setSorting(false) }
                        }
                    } else {
                        ToolbarItem(placement: .topBarLeading) {
                            Button(action: presentMapPicker) {
                                Image(systemName: "map")
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: "plus.circle.fill")
                                            .font(.system(size: 10, weight: .bold))
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(Color(uiColor: .systemBackground), .primary)
                                            .background {
                                                Circle()
                                                    .fill(Color(uiColor: .systemBackground))
                                                    .scaleEffect(1.3)
                                            }
                                            .offset(x: 4, y: 4)
                                    }
                            }
                            .accessibilityLabel(Text("Karte"))
                            .accessibilityHint(Text("Öffnet die Karte"))
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                isSearchPresented = true
                            } label: {
                                Image(systemName: "plus")
                            }
                            .accessibilityLabel(Text("Ort hinzufügen"))
                            .accessibilityHint(Text("Öffnet die Suche"))
                        }
                    }
                }
        }
        .searchable(text: $searchText, isPresented: $isSearchPresented, placement: .navigationBarDrawer)
        .searchFocused($isSearchFocused)
        .searchPresentationToolbarBehavior(horizontalSizeClass == .regular ? .avoidHidingContent : .automatic)
        .onChange(of: isSearchPresented) { _, presented in
            if presented {
                setSorting(false)
            } else {
                searchText = ""
            }
        }
        .onChange(of: presentation.selectedTab) {
            isSearchPresented = false
            setSorting(false)
        }
        .onChange(of: presentation.placesSearchRequests) {
            isSearchPresented = true
        }
        .sheet(item: $candidate) { candidate in
            LocationPreviewSheet(candidate: candidate) {
                add(candidate)
            }
        }
        .sheet(item: $editTarget) { target in
            LocationEditSheet(target: target)
        }
        .fullScreenCover(isPresented: $isMapPresented) {
            LocationMapSheet(
                cities: cities,
                initialCenter: locationService.getCoordinates()
            ) { picked in
                add(picked)
            }
        }
        .sensoryFeedback(.selection, trigger: selectionCount)
        .onReceive(NotificationCenter.default.publisher(for: .cityToggle)) { _ in
            selectedCityURI = locationService.city.getSelectedCity()?.objectID.uriRepresentation()
        }
        .task {
            selectedCityURI = locationService.city.getSelectedCity()?.objectID.uriRepresentation()
        }
        .task(id: showsLiveConditions ? conditionsKey : nil) {
            guard showsLiveConditions else { return }
            while !Task.isCancelled {
                await conditionsStore.refresh(coordinates: conditionCoordinates)
                try? await Task.sleep(for: .seconds(5 * 60))
            }
        }
        .task(id: "\(searchRetries)|\(searchText)") {
            searchFailed = false
            guard !searchText.isEmpty else {
                searchResult = .init()
                isSearchInFlight = false
                return
            }
            isSearchInFlight = true
            do {
                try await Task.sleep(for: .milliseconds(300))
                searchResult = try await client.getGeocodeSearchResult(name: searchText)
            } catch {
                guard !Task.isCancelled else { return }
                searchResult = .init()
                searchFailed = true
            }
            isSearchInFlight = false
        }
    }

    private var locationList: some View {
        // City rows must not read CityService.cities, not even via notifications: List then shows a wrong order after a drop.
        let cities = cities
        let notificationCity = notifications.enabled ? notifications.notificationCity : nil
        return List {
            if isSearching {
                searchResultRows
            } else {
                if gpsAuthorized {
                    Section {
                        currentLocationRow
                    }
                }

                Section {
                    ForEach(cities, id: \.objectID) { city in
                        cityRow(city, in: cities, isNotificationPlace: city == notificationCity)
                    }
                    .onMove(perform: locationService.city.moveCity)
                }

                if cities.isEmpty {
                    Section {
                        LocationsEmptyHint()
                            .listRowStyling()
                    }
                } else if sync.showsNotice {
                    Section {
                        PlacesSyncNotice(onTurnOff: turnOffSync, onDismiss: dismissSyncNotice)
                            .listRowStyling()
                    }
                }
            }
        }
        .environment(\.editMode, .constant(isSorting ? .active : .inactive))
        .listStyle(.plain)
        .listRowSpacing(0)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .contentMargins(.bottom, 24, for: .scrollContent)
        .overlay {
            searchStatusOverlay
        }
    }

    private var currentLocationRow: some View {
        let isNotificationPlace = notifications.isNotificationPlace(nil)
        return CurrentLocationRow(
            conditions: currentLocationConditions,
            isSelected: selectedCityURI == nil,
            isDefault: locationService.city.defaultIsCurrentLocation,
            isNotificationPlace: isNotificationPlace,
            backdropPaused: cardBackdropsPaused,
            isSorting: isSorting,
            onSelect: selectCurrentLocation,
            onEdit: { editTarget = .currentLocation },
            onToggleDefault: {
                locationService.city.setDefault(
                    city: nil,
                    asCurrentLocation: !locationService.city.defaultIsCurrentLocation
                )
            },
            onNotifyHere: notifications.enabled && !isNotificationPlace ? { notifications.setNotificationPlace(nil) } : nil
        )
    }

    private func cityRow(_ city: City, in cities: [City], isNotificationPlace: Bool) -> some View {
        LocationCityRow(
            personalization: city.personalization,
            isDefault: city.isDefault,
            isNotificationPlace: isNotificationPlace,
            conditions: conditionsStore.conditions(
                for: CLLocationCoordinate2D(latitude: city.lat, longitude: city.lon)
            ),
            isSelected: city.objectID.uriRepresentation() == selectedCityURI,
            backdropPaused: cardBackdropsPaused,
            isSorting: isSorting,
            onSelect: { select(city) },
            onEdit: { editTarget = .city(city) },
            onDelete: { delete(city) },
            onToggleDefault: { locationService.city.setDefault(city: city.isDefault ? nil : city) },
            onNotifyHere: notifications.enabled && !isNotificationPlace ? { notifications.setNotificationPlace(city) } : nil,
            onSort: cities.count > 1 ? { setSorting(true) } : nil
        )
        .accessibilityActions {
            if let index = cities.firstIndex(of: city) {
                if index > 0 {
                    Button("Nach oben") {
                        locationService.city.moveCity(from: IndexSet(integer: index), to: index - 1)
                    }
                }
                if index < cities.count - 1 {
                    Button("Nach unten") {
                        locationService.city.moveCity(from: IndexSet(integer: index), to: index + 2)
                    }
                }
            }
        }
    }

    private var searchResultRows: some View {
        ForEach(searchResult.results ?? [], id: \.id) { result in
            LocationSearchResultRow(result: result) {
                preview(result)
            }
        }
    }

    @ViewBuilder
    private var searchStatusOverlay: some View {
        if isSearching {
            if searchFailed {
                ContentUnavailableView {
                    Label("Suche fehlgeschlagen", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("Prüfe deine Verbindung und versuche es erneut.")
                } actions: {
                    Button("Erneut versuchen") { searchRetries += 1 }
                }
            } else if searchResult.results?.isEmpty ?? true {
                if isSearchInFlight {
                    ProgressView()
                } else {
                    ContentUnavailableView.search
                }
            }
        }
    }

    private var conditionCoordinates: [CLLocationCoordinate2D] {
        var coordinates: [CLLocationCoordinate2D] = []
        if gpsAuthorized {
            coordinates.append(locationService.gpsLocation)
        }
        coordinates.append(contentsOf: cities.map {
            CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)
        })
        return coordinates
    }

    private var showsLiveConditions: Bool {
        scenePhase == .active && presentation.selectedTab == .places
    }

    private var conditionsKey: String {
        conditionCoordinates
            .map(LocationService.outboundCoordinate)
            .map { "\($0.latitude),\($0.longitude)" }
            .sorted()
            .joined(separator: ";")
    }

    private var currentLocationConditions: CityConditions? {
        guard gpsAuthorized else { return nil }
        return conditionsStore.conditions(for: locationService.gpsLocation)
    }

    private func select(_ city: City) {
        selectionCount += 1
        locationService.city.toggleActiveCity(city: city)
        showForecast()
    }

    private func selectCurrentLocation() {
        selectionCount += 1
        if locationService.city.getSelectedCity() != nil {
            locationService.city.disableAllCities()
        }
        showForecast()
    }

    private func showForecast() {
        presentation.selectedTab = .forecast
    }

    private func dismissSyncNotice() {
        withAnimation { sync.dismissNotice() }
    }

    private func turnOffSync() {
        withAnimation {
            sync.setEnabled(false)
            sync.dismissNotice()
        }
    }

    private func setSorting(_ sorting: Bool) {
        if sorting { isSearchPresented = false }
        withAnimation { isSorting = sorting }
    }

    private func presentMapPicker() {
        isMapPresented = true
    }

    private func delete(_ city: City) {
        guard let index = cities.firstIndex(of: city) else { return }
        locationService.city.deleteCity(offsets: IndexSet(integer: index))
    }

    private func preview(_ result: Components.Schemas.Location) {
        guard let lat = result.latitude, let lon = result.longitude else { return }
        isSearchFocused = false
        candidate = LocationCandidate(
            name: result.displayName,
            detail: result.detailLine,
            latitude: Double(lat),
            longitude: Double(lon)
        )
    }

    private func add(_ candidate: LocationCandidate) {
        locationService.city.addCity(
            name: candidate.name,
            latitude: candidate.latitude,
            longitude: candidate.longitude
        )
        Haptics.impact()
        self.candidate = nil
        isMapPresented = false
        searchText = ""
        showForecast()
    }
}

#Preview {
    LocationsView()
        .environment(Weather.mock)
        .environment(NowPresentationCoordinator())
}
