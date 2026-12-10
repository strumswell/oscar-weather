import Foundation
import Observation

enum AppTab: Hashable {
    case forecast
    case maps
    case places
}

@MainActor
@Observable
final class NowPresentationCoordinator {
    var sheet: NowSheet? = NowPresentationCoordinator.launchSheet {
        didSet {
            guard let sheet else { return }
            UsageStatsStore.shared.record { $0.sheets[sheet.id, default: 0] += 1 }
        }
    }
    var selectedTab: AppTab = UserDefaults.standard.bool(forKey: "autoPresentMap") ? .maps : .forecast {
        didSet {
            guard selectedTab != oldValue else { return }
            if selectedTab != .maps { isLayerPickerPresented = false }
            UsageStatsStore.shared.record { $0.tabs["\(selectedTab)", default: 0] += 1 }
        }
    }

    var placesSearchRequests = 0

    var isNudgeOut = false
    var requestedNudge: SupportNudge.Pose?

    var isLayerPickerPresented = false
    var forecastSize: CGSize?
    var forecastIsWide: Bool { (forecastSize?.width ?? 0) >= WideForecast.minWidth }
    var selectLayer: (RadarRegion?, WeatherTileLayer?) -> Void = { _, _ in }

    private static var launchSheet: NowSheet? {
        let defaults = UserDefaults.standard
        let name = defaults.bool(forKey: "autoPresentSettings") ? "settings" : defaults.string(forKey: "autoPresentSheet")
        return [NowSheet.settings, .layout, .support, .alerts, .ensemble].first { $0.id == name }
    }

    func present(_ sheet: NowSheet) {
        self.sheet = sheet
    }
}
