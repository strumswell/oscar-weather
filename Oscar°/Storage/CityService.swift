import CoreData
import CoreLocation
import SwiftUI
import WidgetKit
import OSLog

@MainActor
@Observable
public final class CityService {
    static let shared = CityService()
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Oscar",
        category: "Storage"
    )
    var cities: [City]
    @ObservationIgnored var onEdit: ((PlaceEdit) -> Void)?

    private let context: NSManagedObjectContext
    private let pc = PersistenceController.shared
    private let nc = NotificationCenter.default
    @ObservationIgnored private var readBeforeStore = false

    private init() {
        self.cities = []
        self.context = pc.container.viewContext
        self.currentLocationEmoji = UserDefaults.standard.string(forKey: Self.currentLocationEmojiKey)
        self.currentLocationCustomLabel = UserDefaults.standard.string(forKey: Self.currentLocationLabelKey)
        self.currentLocationIconHidden = UserDefaults.standard.bool(forKey: Self.currentLocationIconHiddenKey)
        let hasExplicitDefaultChoice = UserDefaults.standard.object(forKey: Self.defaultIsCurrentLocationKey) != nil
        UserDefaults.standard.register(defaults: [Self.defaultIsCurrentLocationKey: true])
        self.defaultIsCurrentLocation = UserDefaults.standard.bool(forKey: Self.defaultIsCurrentLocationKey)
        self.readBeforeStore = !pc.isLoaded
        self.update()
        if pc.isLoaded, !UserDefaults.standard.bool(forKey: Self.defaultSelectionMigratedKey) {
            UserDefaults.standard.set(true, forKey: Self.defaultSelectionMigratedKey)
            if !hasExplicitDefaultChoice, getSelectedCity() != nil {
                defaultIsCurrentLocation = false
                UserDefaults.standard.set(false, forKey: Self.defaultIsCurrentLocationKey)
            }
        }
    }
    
    private func save(refreshWeather: Bool = true) {
        guard pc.isLoaded else {
            context.rollback()
            return
        }
        do {
            try self.context.save()
            update()
            withMutation(keyPath: \.cities) {}
            nc.post(name: .cityToggle, object: nil)
            if refreshWeather {
                nc.post(name: .weatherRefreshNeeded, object: nil)
            }
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            Self.logger.error("City save failed: \(error.localizedDescription, privacy: .public)")
            context.rollback()
            update()
        }
    }
    
    @discardableResult
    func update() -> Bool {
        guard pc.load() else { return false }
        if readBeforeStore {
            readBeforeStore = false
            currentLocationEmoji = UserDefaults.standard.string(forKey: Self.currentLocationEmojiKey)
            currentLocationCustomLabel = UserDefaults.standard.string(forKey: Self.currentLocationLabelKey)
            currentLocationIconHidden = UserDefaults.standard.bool(forKey: Self.currentLocationIconHiddenKey)
            defaultIsCurrentLocation = UserDefaults.standard.bool(forKey: Self.defaultIsCurrentLocationKey)
        }
        do {
            self.context.refreshAllObjects()
            let fetchRequest: NSFetchRequest<City> = City.fetchRequest()
            fetchRequest.sortDescriptors = [NSSortDescriptor(key: "orderIndex", ascending: true)]
            self.cities = try self.context.fetch(fetchRequest)
            return true
        } catch {
            Self.logger.error("City fetch failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func addCity(searchResult: Components.Schemas.Location) {
        guard let lat = searchResult.latitude, let lon = searchResult.longitude else {
            return
        }
        addCity(name: searchResult.name ?? "", latitude: Double(lat), longitude: Double(lon))
    }

    func addCity(name: String, latitude: Double, longitude: Double) {
        if let existingCity = self.getExistingCity(latitude: latitude, longitude: longitude) {
            onEdit?(.relabelled(existingCity.saved))
            self.toggleActiveCity(city: existingCity)
        } else {
            let newCity = City(context: self.context)
            newCity.label = name
            newCity.lat = latitude
            newCity.lon = longitude
            newCity.orderIndex = self.getMaxOrderIndex() + 1
            onEdit?(.added(newCity.saved))
            self.toggleActiveCity(city: newCity)
        }
    }

    func updateCity(_ city: City, emoji: String?, customLabel: String?) {
        let trimmedLabel = customLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let newEmoji = (emoji?.isEmpty == false) ? emoji : nil
        let newLabel = (trimmedLabel?.isEmpty == false) ? trimmedLabel : nil
        guard newEmoji != city.emoji || newLabel != city.customLabel else { return }
        city.emoji = newEmoji
        city.customLabel = newLabel
        onEdit?(.relabelled(city.saved))
        save()
    }
    
    func deleteCity(offsets: IndexSet) {
        let deletesSelected = offsets.contains { cities[$0].selected }
        let deletedCities = offsets.map { cities[$0] }
        let remainingCities = cities.enumerated()
            .filter { !offsets.contains($0.offset) }
            .map(\.element)
        let remainingKeys = Set(remainingCities.map(\.saved.key))
        for place in deletedCities.map(\.saved) where !remainingKeys.contains(place.key) {
            onEdit?(.deleted(place))
        }
        deletedCities.forEach(context.delete)
        for (index, city) in remainingCities.enumerated() {
            city.orderIndex = Int64(index)
        }
        if deletesSelected, !LocationService.shared.gpsAuthorized {
            (remainingCities.first(where: \.isDefault) ?? remainingCities.first)?.selected = true
        }
        save(refreshWeather: deletesSelected)
    }
    
    func apply(_ places: [SavedPlace], keepsOwnOrder: Bool, removing shouldRemove: (City) -> Bool) {
        guard pc.isLoaded, update() else { return }
        let removed = cities.filter(shouldRemove)
        let removesSelected = removed.contains(where: \.selected)
        removed.forEach(context.delete)

        let rows = Dictionary(cities.map { ($0.saved.key, $0) }, uniquingKeysWith: { first, _ in first })
        var seenKeys = Set<String>()
        var nextIndex = getMaxOrderIndex() + 1
        for (index, place) in places.enumerated() where seenKeys.insert(place.key).inserted {
            let row: City
            if let existing = rows[place.key] {
                row = existing
            } else {
                row = City(context: context)
                row.label = place.name
                row.lat = place.latitude
                row.lon = place.longitude
                row.orderIndex = nextIndex
                nextIndex += 1
            }
            if row.emoji != place.emoji { row.emoji = place.emoji }
            if row.customLabel != place.customLabel { row.customLabel = place.customLabel }
            if !keepsOwnOrder, row.orderIndex != Int64(index) { row.orderIndex = Int64(index) }
        }

        guard context.hasChanges else { return }
        save(refreshWeather: removesSelected)
        let status = LocationService.shared.authStatus
        if removesSelected || status == .denied || status == .restricted { selectSavedPlaceIfNoGPS() }
    }

    func disableAllCities() {
        for city in cities {
            city.selected = false
        }
        save()
    }
    
    func toggleActiveCity(city: City) {
        for city in cities {
            city.selected = false
        }
        city.selected = true
        self.save()
    }

    func moveCity(from source: IndexSet, to destination: Int) {
        guard destination <= cities.count else { return }
        cities.move(fromOffsets: source, toOffset: destination)

        for (index, city) in cities.enumerated() where city.orderIndex != Int64(index) {
            city.orderIndex = Int64(index)
        }

        save(refreshWeather: false)
    }


    static let currentLocationEmojiKey = "currentLocationEmoji"
    static let currentLocationLabelKey = "currentLocationCustomLabel"
    static let currentLocationIconHiddenKey = "currentLocationIconHidden"

    private(set) var currentLocationEmoji: String?
    private(set) var currentLocationCustomLabel: String?
    private(set) var currentLocationIconHidden: Bool

    var currentLocationDisplayName: String {
        currentLocationPersonalization.title
    }

    var currentLocationPersonalization: PlacePersonalization {
        let mark: PlacePersonalization.Mark
        if let currentLocationEmoji, !currentLocationEmoji.isEmpty {
            mark = .emoji(currentLocationEmoji)
        } else if currentLocationIconHidden {
            mark = .plain
        } else {
            mark = .locationGlyph
        }
        return PlacePersonalization(
            mark: mark,
            customLabel: (currentLocationCustomLabel?.isEmpty == false) ? currentLocationCustomLabel : nil,
            baseName: String(localized: "Mein Standort")
        )
    }

    func updateCurrentLocation(mark: PlacePersonalization.Mark, customLabel: String?) {
        let trimmedLabel = customLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        currentLocationEmoji = mark.emoji
        currentLocationCustomLabel = (trimmedLabel?.isEmpty == false) ? trimmedLabel : nil
        currentLocationIconHidden = (mark == .plain)
        UserDefaults.standard.set(currentLocationEmoji, forKey: Self.currentLocationEmojiKey)
        UserDefaults.standard.set(currentLocationCustomLabel, forKey: Self.currentLocationLabelKey)
        UserDefaults.standard.set(currentLocationIconHidden, forKey: Self.currentLocationIconHiddenKey)
    }

    static let defaultIsCurrentLocationKey = "defaultLocationIsCurrentLocation"
    static let defaultSelectionMigratedKey = "defaultLocationSelectionMigrated"

    var defaultCity: City? {
        cities.first { $0.isDefault }
    }

    private(set) var defaultIsCurrentLocation: Bool

    func setDefault(city: City?, asCurrentLocation: Bool = false) {
        defaultIsCurrentLocation = (city == nil && asCurrentLocation)
        UserDefaults.standard.set(defaultIsCurrentLocation, forKey: Self.defaultIsCurrentLocationKey)
        var changed = false
        for existing in cities where existing.isDefault != (existing === city) {
            existing.isDefault = (existing === city)
            changed = true
        }
        if changed {
            save()
        } else {
            nc.post(name: .cityToggle, object: nil)
        }
    }

    func applyDefaultSelectionOnLaunch() {
        if readBeforeStore { update() }
        if defaultIsCurrentLocation {
            let status = LocationService.shared.authStatus
            let gpsAvailable = status == .authorizedWhenInUse || status == .authorizedAlways
            if gpsAvailable, getSelectedCity() != nil {
                disableAllCities()
            }
        } else if let defaultCity, defaultCity.selected == false {
            toggleActiveCity(city: defaultCity)
        }
        selectSavedPlaceIfNoGPS()
    }

    func selectSavedPlaceIfNoGPS() {
        guard !LocationService.shared.gpsAuthorized, getSelectedCity() == nil,
              let city = defaultCity ?? cities.first else { return }
        toggleActiveCity(city: city)
    }

    func getSelectedCity() -> Optional<City> {
        let selectedCities = self.cities.filter{$0.selected}
        if (selectedCities.isEmpty) {
            return nil
        }
        return selectedCities.first!
    }
    
    func getSelectedCityCoordinates() ->Optional<CLLocationCoordinate2D> {
        let selectedCity = getSelectedCity()
        if let city = selectedCity {
            return CLLocationCoordinate2D(latitude: city.lat, longitude: city.lon)
        }
        return nil
    }
    private func getMaxOrderIndex() -> Int64 {
        let fetchRequest: NSFetchRequest<City> = City.fetchRequest()
        let sortDescriptor = NSSortDescriptor(key: "orderIndex", ascending: false)
        fetchRequest.sortDescriptors = [sortDescriptor]
        fetchRequest.fetchLimit = 1

        do {
            let results = try context.fetch(fetchRequest)
            return results.first?.orderIndex ?? 0
        } catch {
            Self.logger.error("Error fetching max order index: \(error.localizedDescription, privacy: .public)")
            return 0
        }
    }
    
    private func getExistingCity(latitude: Double, longitude: Double) -> City? {
        let key = SavedPlace.key(latitude: latitude, longitude: longitude)
        return self.cities.first { $0.saved.key == key }
    }
}

struct SavedPlace: Codable, Equatable, Sendable {
    let name: String
    let latitude: Double
    let longitude: Double
    let emoji: String?
    let customLabel: String?

    init(name: String, latitude: Double, longitude: Double, emoji: String?, customLabel: String?) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.emoji = emoji?.isEmpty == false ? emoji : nil
        self.customLabel = customLabel?.isEmpty == false ? customLabel : nil
    }

    var key: String { Self.key(latitude: latitude, longitude: longitude) }

    var hasValidCoordinate: Bool {
        CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
    }

    static func key(latitude: Double, longitude: Double) -> String {
        String(format: "%.4f,%.4f", latitude, longitude).replacingOccurrences(of: "-0.0000", with: "0.0000")
    }
}

enum PlaceEdit {
    case added(SavedPlace)
    case relabelled(SavedPlace)
    case deleted(SavedPlace)

    var place: SavedPlace {
        switch self {
        case .added(let place), .relabelled(let place), .deleted(let place): place
        }
    }
}

struct PlacePersonalization: Equatable {
    enum Mark: Equatable {
        case plain
        case emoji(String)
        case locationGlyph

        var emoji: String? {
            if case .emoji(let value) = self { return value }
            return nil
        }
    }

    let mark: Mark
    let customLabel: String?
    let baseName: String

    var title: String { customLabel ?? baseName }

    var subtitle: String? { customLabel == nil ? nil : baseName }

    func detailLine(condition: String?) -> String? {
        let joined = [subtitle, condition].compactMap { $0 }.joined(separator: " · ")
        return joined.isEmpty ? nil : joined
    }
}

extension City {
    var saved: SavedPlace {
        SavedPlace(name: label ?? "", latitude: lat, longitude: lon, emoji: emoji, customLabel: customLabel)
    }

    var displayName: String { personalization.title }

    var personalization: PlacePersonalization {
        PlacePersonalization(
            mark: emoji.flatMap { $0.isEmpty ? nil : PlacePersonalization.Mark.emoji($0) } ?? .plain,
            customLabel: (customLabel?.isEmpty == false) ? customLabel : nil,
            baseName: label ?? ""
        )
    }
}
