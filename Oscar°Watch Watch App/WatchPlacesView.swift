import CoreLocation
import SwiftUI

struct WatchPlacesView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var gpsPlaceName = ""
    private let locationService = LocationService.shared
    private let cityService = CityService.shared
    private let conditionsStore = CityConditionsStore.shared

    var body: some View {
        let selected = cityService.getSelectedCity()

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                Text("Orte")
                    .font(.title3.weight(.semibold))
                    .padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)

                if locationService.gpsAuthorized {
                    WatchPlaceRow(
                        personalization: cityService.currentLocationPersonalization,
                        detail: gpsPlaceName,
                        temperature: conditionsStore.conditions(for: locationService.gpsLocation)?.temperature,
                        isSelected: selected == nil,
                        onSelect: { select(nil) }
                    )
                }

                ForEach(cityService.cities, id: \.objectID) { city in
                    let conditions = conditionsStore.conditions(for: coordinate(of: city))
                    WatchPlaceRow(
                        personalization: city.personalization,
                        detail: city.personalization.subtitle ?? conditions?.conditionText ?? "",
                        temperature: conditions?.temperature,
                        isSelected: city == selected,
                        onSelect: { select(city) }
                    )
                }

                if cityService.cities.isEmpty {
                    Text("Füge Orte auf dem iPhone hinzu.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 2)
        }
        .task {
            guard locationService.gpsAuthorized else { return }
            gpsPlaceName = await locationService.getGPSPlacemarkInfo().name
        }
        .task(id: cityService.cities.map(\.objectID)) {
            while !Task.isCancelled {
                let current = locationService.gpsAuthorized ? [locationService.gpsLocation] : []
                await conditionsStore.refresh(coordinates: current + cityService.cities.map(coordinate))
                try? await Task.sleep(for: .seconds(5 * 60))
            }
        }
    }

    private func coordinate(of city: City) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: city.lat, longitude: city.lon)
    }

    private func select(_ city: City?) {
        if let city {
            cityService.toggleActiveCity(city: city)
        } else if cityService.getSelectedCity() != nil {
            cityService.disableAllCities()
        }
        dismiss()
    }
}

private struct WatchPlaceRow: View {
    let personalization: PlacePersonalization
    let detail: String
    let temperature: Double?
    let isSelected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                switch personalization.mark {
                case .emoji(let emoji): Text(emoji)
                case .locationGlyph: Image(systemName: "location.fill").font(.footnote)
                case .plain: EmptyView()
                }

                VStack(alignment: .leading, spacing: 0) {
                    Text(personalization.title)
                        .font(.system(.body, design: .rounded, weight: isSelected ? .bold : .semibold))
                        .minimumScaleFactor(0.7)
                    HStack(spacing: 4) {
                        if isSelected {
                            Image(systemName: "checkmark").fontWeight(.bold)
                        }
                        Text(detail)
                            .foregroundStyle(.secondary)
                    }
                    .font(.system(.caption, design: .rounded))
                }
                .lineLimit(1)

                Spacer(minLength: 2)

                Text(SettingService.shared.units.temperatureString(temperature, placeholder: "--°"))
                    .font(.system(.body, design: .rounded, weight: .semibold))
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .background(.white.opacity(isSelected ? 0.2 : 0.08), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    WatchPlacesView()
}
