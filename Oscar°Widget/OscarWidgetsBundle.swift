import WidgetKit
import SwiftUI

@main
struct OscarWidgetsBundle: WidgetBundle {
    @WidgetBundleBuilder
    var body: some Widget {
        #if os(iOS)
        NowTodayWidget()
        HourlyForecastWidget()
        RadarWidget()
        DailyForecastWidget()
        PlacesWidget()
        StationsListWidget()
        AirWidget()
        SunWidget()
        ClimateWidget()
        RainRadarLiveActivityWidget()
        RadarControl()
        WeatherControl()
        #endif
        RainTimelineLockScreenWidget()
        StationWidget()
        TemperatureLockScreenWidget()
        HourlyLockScreenWidget()
        PrecipitationLockScreenWidget()
        UVIndexLockScreenWidget()
        WindLockScreenWidget()
    }
}
