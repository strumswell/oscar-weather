import CoreData
import SwiftUI
import WidgetKit

@MainActor
@Observable
final class SettingService {
    static let shared = SettingService()
    var temperatureUnit: TemperatureUnit {
        didSet { unitDidChange(key: Self.temperatureUnitKey, value: temperatureUnit.rawValue) }
    }
    var windSpeedUnit: WindSpeedUnit {
        didSet { unitDidChange(key: Self.windSpeedUnitKey, value: windSpeedUnit.rawValue) }
    }
    var precipitationUnit: PrecipitationUnit {
        didSet { unitDidChange(key: Self.precipitationUnitKey, value: precipitationUnit.rawValue) }
    }
    var pressureUnit: PressureUnit {
        didSet { unitDidChange(key: Self.pressureUnitKey, value: pressureUnit.rawValue) }
    }
    var distanceUnit: DistanceUnit {
        didSet { unitDidChange(key: Self.distanceUnitKey, value: distanceUnit.rawValue) }
    }
    var units: Units {
        Units(
            temperature: temperatureUnit,
            wind: windSpeedUnit,
            precipitation: precipitationUnit,
            pressure: pressureUnit,
            distance: distanceUnit
        )
    }
    var oscarRadarLayer: Bool {
        didSet { UserDefaults.standard.set(oscarRadarLayer, forKey: "oscarRadarLayer") }
    }
    var activeTileLayerRaw: String? {
        didSet { UserDefaults.standard.set(activeTileLayerRaw, forKey: "activeTileLayer") }
    }
    var oscarRadarRegionRaw: String {
        didSet { Self.defaults.set(oscarRadarRegionRaw, forKey: "oscarRadarRegion") }
    }
    var radarSmoothMotion: Bool {
        didSet { UserDefaults.standard.set(radarSmoothMotion, forKey: "radarSmoothMotion") }
    }
    var radarSoftRendering: Bool {
        didSet { UserDefaults.standard.set(radarSoftRendering, forKey: "radarSoftRendering") }
    }
    var radarMotionArrows: Bool {
        didSet { UserDefaults.standard.set(radarMotionArrows, forKey: "radarMotionArrows") }
    }
    var radarSnowOverlay: Bool {
        didSet { UserDefaults.standard.set(radarSnowOverlay, forKey: "radarSnowOverlay") }
    }
    var radarModelContinuation: Bool {
        didSet { UserDefaults.standard.set(radarModelContinuation, forKey: "radarModelContinuation") }
    }
    var mapValueBubbles: Bool {
        didSet { UserDefaults.standard.set(mapValueBubbles, forKey: "mapValueBubbles") }
    }
    var mapWebcams: Bool {
        didSet { UserDefaults.standard.set(mapWebcams, forKey: "mapWebcams") }
    }
    var showAlertPolygons: Bool {
        didSet { UserDefaults.standard.set(showAlertPolygons, forKey: "showAlertPolygons") }
    }
    var showStormCells: Bool {
        didSet { UserDefaults.standard.set(showStormCells, forKey: "showStormCells") }
    }
    var showIsobars: Bool {
        didSet { UserDefaults.standard.set(showIsobars, forKey: "showIsobars") }
    }
    var cloudLayerActive: Bool {
        didSet { UserDefaults.standard.set(cloudLayerActive, forKey: "cloudLayerActive") }
    }
    var mapOverlayOpacity: Double {
        didSet { UserDefaults.standard.set(mapOverlayOpacity, forKey: "mapOverlayOpacity") }
    }
    var classicTheme: Bool {
        didSet { UserDefaults.standard.set(classicTheme, forKey: "classicTheme") }
    }
    var appearance: AppearancePreference {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "appearance") }
    }
    var sectionArrangementsRaw: [String: Data] {
        didSet { UserDefaults.standard.set(sectionArrangementsRaw, forKey: "sectionArrangements") }
    }
    var nowSectionOrderRaw: [String]? {
        didSet { UserDefaults.standard.set(nowSectionOrderRaw, forKey: "nowSectionOrder") }
    }
    var hiddenNowSectionsRaw: [String]? {
        didSet { UserDefaults.standard.set(hiddenNowSectionsRaw, forKey: "hiddenNowSections") }
    }
    var stageNowSectionsRaw: [String]? {
        didSet { UserDefaults.standard.set(stageNowSectionsRaw, forKey: "stageNowSections") }
    }
    var headMetricOrderRaw: [String]? {
        didSet { UserDefaults.standard.set(headMetricOrderRaw, forKey: "headMetricOrder") }
    }
    var shownHeadMetricsRaw: [String]? {
        didSet { UserDefaults.standard.set(shownHeadMetricsRaw, forKey: "shownHeadMetrics") }
    }
    var windDirectionFormat: WindDirectionFormat {
        didSet { UserDefaults.standard.set(windDirectionFormat.rawValue, forKey: "windDirectionFormat") }
    }
    var favoriteStationIDs: [String] {
        didSet {
            Self.defaults.set(favoriteStationIDs, forKey: "favoriteStationIDs")
            WidgetCenter.shared.reloadTimelines(ofKind: "StationWidget")
            nc.post(name: .watchSettingsDidChange, object: nil)
        }
    }
    var chosenStationIDs: [String] {
        didSet { UserDefaults.standard.set(chosenStationIDs, forKey: "chosenStationIDs") }
    }
    var mapBasemapStyleRaw: String {
        didSet { Self.defaults.set(mapBasemapStyleRaw, forKey: "mapBasemapStyle") }
    }
    var mapBasemapStyle: MapBasemapStyle {
        get { MapBasemapStyle(rawValue: mapBasemapStyleRaw) ?? .fiord }
        set { mapBasemapStyleRaw = newValue.rawValue }
    }
    var timeFormatPreference: TimeFormatPreference {
        didSet {
            unitDidChange(key: Self.timeFormatPreferenceKey, value: timeFormatPreference.rawValue)
            nc.post(name: .weatherRefreshNeeded, object: nil)
        }
    }
    var dailyForecastDaytimeTemperaturesEnabled: Bool {
        didSet {
            Self.defaults.set(dailyForecastDaytimeTemperaturesEnabled, forKey: Self.dailyForecastDaytimeTemperaturesEnabledKey)
        }
    }
    var dailyForecastDaytimeTemperatureDisplayMode: ForecastDaytimeTemperatureDisplayMode {
        didSet {
            Self.defaults.set(dailyForecastDaytimeTemperatureDisplayMode.rawValue, forKey: Self.dailyForecastDaytimeTemperatureDisplayModeKey)
        }
    }
    var dailyForecastDaytimeTemperatureRangeMode: ForecastDaytimeTemperatureRangeMode {
        didSet {
            Self.defaults.set(dailyForecastDaytimeTemperatureRangeMode.rawValue, forKey: Self.dailyForecastDaytimeTemperatureRangeModeKey)
        }
    }
    var dailyForecastDaytimeCustomStartHour: Int {
        didSet {
            let clamped = Self.clampedHour(dailyForecastDaytimeCustomStartHour)
            if clamped != dailyForecastDaytimeCustomStartHour {
                dailyForecastDaytimeCustomStartHour = clamped
                return
            }
            if dailyForecastDaytimeCustomEndHour < clamped {
                dailyForecastDaytimeCustomEndHour = clamped
            }
            Self.defaults.set(clamped, forKey: Self.dailyForecastDaytimeCustomStartHourKey)
        }
    }
    var dailyForecastDaytimeCustomEndHour: Int {
        didSet {
            let clamped = Self.clampedHour(dailyForecastDaytimeCustomEndHour)
            if clamped != dailyForecastDaytimeCustomEndHour {
                dailyForecastDaytimeCustomEndHour = clamped
                return
            }
            if dailyForecastDaytimeCustomStartHour > clamped {
                dailyForecastDaytimeCustomStartHour = clamped
            }
            Self.defaults.set(clamped, forKey: Self.dailyForecastDaytimeCustomEndHourKey)
        }
    }
    var forecastModelPreference: ForecastModelPreference {
        didSet {
            unitDidChange(key: Self.forecastModelPreferenceKey, value: forecastModelPreference.rawValue)
            nc.post(name: .weatherRefreshNeeded, object: nil)
        }
    }
    private let nc = NotificationCenter.default
    nonisolated private static let timeFormatPreferenceKey = "timeFormatPreference"
    private static let dailyForecastDaytimeTemperaturesEnabledKey = "dailyForecastDaytimeTemperaturesEnabled"
    private static let dailyForecastDaytimeTemperatureDisplayModeKey = "dailyForecastDaytimeTemperatureDisplayMode"
    private static let dailyForecastDaytimeTemperatureRangeModeKey = "dailyForecastDaytimeTemperatureRangeMode"
    private static let dailyForecastDaytimeCustomStartHourKey = "dailyForecastDaytimeCustomStartHour"
    private static let dailyForecastDaytimeCustomEndHourKey = "dailyForecastDaytimeCustomEndHour"
    nonisolated private static let forecastModelPreferenceKey = "forecastModelPreference"
    nonisolated private static let temperatureUnitKey = "temperatureUnit"
    nonisolated private static let windSpeedUnitKey = "windSpeedUnit"
    nonisolated private static let precipitationUnitKey = "precipitationUnit"
    nonisolated private static let pressureUnitKey = "pressureUnit"
    nonisolated private static let distanceUnitKey = "distanceUnit"
    nonisolated private static var defaults: UserDefaults { AppGroup.defaults }

    private init() {
        #if !os(watchOS)
        Self.migrateUnitsFromCoreDataIfNeeded()
        Self.keepMetricForExistingInstallIfNeeded()
        #endif
        let units = Self.resolvedUnits
        temperatureUnit = units.temperature
        windSpeedUnit = units.wind
        precipitationUnit = units.precipitation
        pressureUnit = units.pressure
        distanceUnit = units.distance
        oscarRadarLayer = (UserDefaults.standard.object(forKey: "oscarRadarLayer") as? Bool) ?? true
        activeTileLayerRaw = UserDefaults.standard.string(forKey: "activeTileLayer")
        let resolvedRadarRegion = Self.defaults.string(forKey: "oscarRadarRegion")
            ?? UserDefaults.standard.string(forKey: "oscarRadarRegion")
            ?? "germany"
        oscarRadarRegionRaw = resolvedRadarRegion
        Self.defaults.set(resolvedRadarRegion, forKey: "oscarRadarRegion")
        UserDefaults.standard.removeObject(forKey: "radarPrecipTypeOverlay")
        UserDefaults.standard.removeObject(forKey: "oscarRadarProduct")
        radarSmoothMotion = (UserDefaults.standard.object(forKey: "radarSmoothMotion") as? Bool) ?? true
        radarSoftRendering = (UserDefaults.standard.object(forKey: "radarSoftRendering") as? Bool) ?? true
        radarMotionArrows = (UserDefaults.standard.object(forKey: "radarMotionArrows") as? Bool) ?? true
        radarSnowOverlay = (UserDefaults.standard.object(forKey: "radarSnowOverlay") as? Bool) ?? true
        radarModelContinuation = UserDefaults.standard.bool(forKey: "radarModelContinuation")
        mapValueBubbles = (UserDefaults.standard.object(forKey: "mapValueBubbles") as? Bool) ?? true
        mapWebcams = UserDefaults.standard.bool(forKey: "mapWebcams")
        showAlertPolygons = UserDefaults.standard.bool(forKey: "showAlertPolygons")
        showStormCells = UserDefaults.standard.bool(forKey: "showStormCells")
        showIsobars = UserDefaults.standard.bool(forKey: "showIsobars")
        cloudLayerActive = UserDefaults.standard.bool(forKey: "cloudLayerActive")
        let storedOpacity = UserDefaults.standard.object(forKey: "mapOverlayOpacity") as? Double
        mapOverlayOpacity = min(max(storedOpacity ?? 0.7, 0.3), 1)
        classicTheme = UserDefaults.standard.bool(forKey: "classicTheme")
        appearance = AppearancePreference(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .dark
        sectionArrangementsRaw = UserDefaults.standard.dictionary(forKey: "sectionArrangements") as? [String: Data] ?? [:]
        nowSectionOrderRaw = UserDefaults.standard.stringArray(forKey: "nowSectionOrder")
        hiddenNowSectionsRaw = UserDefaults.standard.stringArray(forKey: "hiddenNowSections")
        stageNowSectionsRaw = UserDefaults.standard.stringArray(forKey: "stageNowSections")
        headMetricOrderRaw = UserDefaults.standard.stringArray(forKey: "headMetricOrder")
        Self.migrateHiddenHeadMetricsIfNeeded()
        shownHeadMetricsRaw = UserDefaults.standard.stringArray(forKey: "shownHeadMetrics")
        windDirectionFormat = WindDirectionFormat(rawValue: UserDefaults.standard.string(forKey: "windDirectionFormat") ?? "") ?? .letters
        let favoriteStations = Self.defaults.stringArray(forKey: "favoriteStationIDs")
            ?? UserDefaults.standard.stringArray(forKey: "favoriteStationIDs") ?? []
        Self.defaults.set(favoriteStations, forKey: "favoriteStationIDs")
        favoriteStationIDs = favoriteStations
        chosenStationIDs = UserDefaults.standard.stringArray(forKey: "chosenStationIDs") ?? []
        mapBasemapStyleRaw = Self.defaults.string(forKey: "mapBasemapStyle") ?? MapBasemapStyle.fiord.rawValue
        timeFormatPreference = TimeFormatPreference(
            rawValue: Self.defaults.string(forKey: Self.timeFormatPreferenceKey) ?? ""
        ) ?? .system
        dailyForecastDaytimeTemperaturesEnabled = Self.defaults.bool(
            forKey: Self.dailyForecastDaytimeTemperaturesEnabledKey
        )
        dailyForecastDaytimeTemperatureDisplayMode = ForecastDaytimeTemperatureDisplayMode(
            rawValue: Self.defaults.string(
                forKey: Self.dailyForecastDaytimeTemperatureDisplayModeKey
            ) ?? ""
        ) ?? .replaceValues
        dailyForecastDaytimeTemperatureRangeMode = ForecastDaytimeTemperatureRangeMode(
            rawValue: Self.defaults.string(
                forKey: Self.dailyForecastDaytimeTemperatureRangeModeKey
            ) ?? ""
        ) ?? .sunriseSunset
        dailyForecastDaytimeCustomStartHour = Self.defaults.object(
            forKey: Self.dailyForecastDaytimeCustomStartHourKey
        ) == nil
            ? 9
            : Self.clampedHour(
                Self.defaults.integer(forKey: Self.dailyForecastDaytimeCustomStartHourKey)
            )
        dailyForecastDaytimeCustomEndHour = Self.defaults.object(
            forKey: Self.dailyForecastDaytimeCustomEndHourKey
        ) == nil
            ? 18
            : Self.clampedHour(
                Self.defaults.integer(forKey: Self.dailyForecastDaytimeCustomEndHourKey)
            )
        forecastModelPreference = ForecastModelPreference(
            rawValue: Self.defaults.string(forKey: Self.forecastModelPreferenceKey) ?? ""
        ) ?? .bestMatch
    }

    private func unitDidChange(key: String, value: String) {
        Self.defaults.set(value, forKey: key)
        nc.post(name: .watchSettingsDidChange, object: nil)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static func migrateHiddenHeadMetricsIfNeeded() {
        guard let hidden = UserDefaults.standard.stringArray(forKey: "hiddenHeadMetrics") else { return }
        let metricsIn1_0 = [
            "cloudCover", "wind", "windDirection", "feelsLike", "humidity",
            "uvIndex", "pressure", "precipitationChance", "gusts", "measured",
        ]
        UserDefaults.standard.set(metricsIn1_0.filter { !hidden.contains($0) }, forKey: "shownHeadMetrics")
        UserDefaults.standard.removeObject(forKey: "hiddenHeadMetrics")
    }

    private static func migrateUnitsFromCoreDataIfNeeded() {
        guard defaults.string(forKey: temperatureUnitKey) == nil else { return }
        let context = PersistenceController.shared.container.viewContext
        guard let stored = try? context.fetch(Settings.fetchRequest()).first else { return }
        defaults.set(stored.temperatureUnit ?? "celsius", forKey: temperatureUnitKey)
        defaults.set(stored.windSpeedUnit ?? "kmh", forKey: windSpeedUnitKey)
        defaults.set(stored.precipitationUnit ?? "mm", forKey: precipitationUnitKey)
    }

    private static func keepMetricForExistingInstallIfNeeded() {
        let doneKey = "unitsLocaleDefaultsMigrated"
        guard Bundle.main.bundleURL.pathExtension == "app", !defaults.bool(forKey: doneKey) else { return }
        defaults.set(true, forKey: doneKey)
        guard UserDefaults.standard.bool(forKey: "hasCompletedOnboarding"),
              defaults.string(forKey: temperatureUnitKey) == nil else { return }
        defaults.set(TemperatureUnit.celsius.rawValue, forKey: temperatureUnitKey)
        defaults.set(WindSpeedUnit.kmh.rawValue, forKey: windSpeedUnitKey)
        defaults.set(PrecipitationUnit.mm.rawValue, forKey: precipitationUnitKey)
        WidgetCenter.shared.reloadAllTimelines()
    }

    nonisolated static var resolvedTimeFormatAPIValue: String {
        resolvedTimeFormatPreference.resolvedAPIValue
    }

    nonisolated static var resolvedTimeFormatPreference: TimeFormatPreference {
        let rawValue = defaults.string(forKey: timeFormatPreferenceKey)
        return TimeFormatPreference(rawValue: rawValue ?? "") ?? .system
    }

    nonisolated static var resolvedForecastModelPreference: ForecastModelPreference {
        let rawValue = defaults.string(forKey: forecastModelPreferenceKey)
        return ForecastModelPreference(rawValue: rawValue ?? "") ?? .bestMatch
    }

    nonisolated static var resolvedUnits: Units {
        Units(
            temperature: stored(temperatureUnitKey) ?? .localeDefault,
            wind: stored(windSpeedUnitKey) ?? .localeDefault,
            precipitation: stored(precipitationUnitKey) ?? .localeDefault,
            pressure: stored(pressureUnitKey) ?? .localeDefault,
            distance: stored(distanceUnitKey) ?? .localeDefault
        )
    }

    nonisolated private static func stored<Unit: RawRepresentable<String>>(_ key: String) -> Unit? {
        defaults.string(forKey: key).flatMap(Unit.init(rawValue:))
    }

    nonisolated static var unitStorageValues: [String: String] {
        let units = resolvedUnits
        return [
            temperatureUnitKey: units.temperature.rawValue,
            windSpeedUnitKey: units.wind.rawValue,
            precipitationUnitKey: units.precipitation.rawValue,
            pressureUnitKey: units.pressure.rawValue,
            distanceUnitKey: units.distance.rawValue,
            timeFormatPreferenceKey: resolvedTimeFormatPreference.rawValue,
            forecastModelPreferenceKey: resolvedForecastModelPreference.rawValue,
        ]
    }

    func apply(unitValues values: [String: String]) {
        if let unit = values[Self.temperatureUnitKey].flatMap(TemperatureUnit.init), unit != temperatureUnit { temperatureUnit = unit }
        if let unit = values[Self.windSpeedUnitKey].flatMap(WindSpeedUnit.init), unit != windSpeedUnit { windSpeedUnit = unit }
        if let unit = values[Self.precipitationUnitKey].flatMap(PrecipitationUnit.init), unit != precipitationUnit { precipitationUnit = unit }
        if let unit = values[Self.pressureUnitKey].flatMap(PressureUnit.init), unit != pressureUnit { pressureUnit = unit }
        if let unit = values[Self.distanceUnitKey].flatMap(DistanceUnit.init), unit != distanceUnit { distanceUnit = unit }
        if let format = values[Self.timeFormatPreferenceKey].flatMap(TimeFormatPreference.init), format != timeFormatPreference { timeFormatPreference = format }
        if let model = values[Self.forecastModelPreferenceKey].flatMap(ForecastModelPreference.init), model != forecastModelPreference { forecastModelPreference = model }
    }

    private static func clampedHour(_ hour: Int) -> Int {
        min(max(hour, 0), 23)
    }

}

enum AppearancePreference: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: LocalizedStringKey {
        switch self {
        case .system: return "System"
        case .light: return "Hell"
        case .dark: return "Dunkel"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
