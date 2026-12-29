// The Wetter tab's warning sheet, same card UI as the map's AlertInfoSheet.

import SwiftUI

struct AlertListView: View {
    @Environment(Weather.self) private var weather: Weather

    var body: some View {
        AlertInfoSheet(alerts: weather.alerts.displayInfos)
    }
}

extension AlertResponse {
    var displayInfos: [WeatherAlertInfo] {
        let infos: [WeatherAlertInfo] =
            switch self {
            case .canadian(let canadianAlerts):
                canadianAlerts
                    .flatMap { $0.alert?.alerts ?? [] }
                    .map(WeatherAlertInfo.init(canadianAlert:))
            case .oscar(let oscarAlerts):
                oscarAlerts.alerts.map(WeatherAlertInfo.init(pointAlert:))
            }
        let now = DeviceClock.now
        return infos.filter { ($0.expires ?? .distantFuture) > now }.sortedForDisplay(now: now)
    }
}

extension WeatherAlertInfo {
    init(
        canadianAlert alert: Operations.getCanadianWeatherAlerts.Output.Ok.Body.jsonPayloadPayload
            .alertPayload.alertsPayloadPayload
    ) {
        let banner = alert.alertBannerText ?? String(localized: "Wetterwarnung")
        id = alert.alertId ?? "\(banner)-\(alert.eventOnsetTime ?? "")"
        source = "ec"
        senderName = nil
        event = banner
        severityRank = switch (alert._type ?? "").lowercased() {
        case "warning": 3
        case "watch": 2
        default: 1
        }
        headline = nil
        details = alert.text
        instruction = nil
        onset = Self.parseISO8601(alert.eventOnsetTime)
        expires = Self.parseISO8601(alert.eventEndTime)
    }

    private static func parseISO8601(_ string: String?) -> Date? {
        string.flatMap(PrecipSeriesDate.parse)
    }
}
