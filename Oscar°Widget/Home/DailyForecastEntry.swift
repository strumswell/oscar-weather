import Foundation
import SwiftUI
import WidgetKit

struct DayForecast: Identifiable {
    let id: Int
    let weekday: String
    let icon: String
    let precipProbability: Double?
    let precipSum: Double?
    let low: Double
    let high: Double
}

struct DailyForecastEntry: TimelineEntry {
    let date: Date
    let location: String
    let days: [DayForecast]
    let minTemp: Double
    let maxTemp: Double
    let backgroundGradient: LinearGradient
    var cityID: String? = nil
    var staleNote: String? = nil
    var nextDay: Date? = nil

    static var placeholder: DailyForecastEntry {
        let samples: [(String, Double, Double, Double?)] = [
            ("sun.max.fill", 12, 22, nil),
            ("cloud.sun.fill", 11, 18, 10),
            ("cloud.rain.fill", 13, 24, 60),
            ("sun.max.fill", 14, 26, nil),
            ("sun.max.fill", 14, 25, nil),
            ("cloud.sun.fill", 12, 21, 20),
            ("cloud.fill", 11, 19, 30),
        ]
        let now = Date.now
        let days = samples.enumerated().map { index, sample in
            let date = Calendar.current.date(byAdding: .day, value: index, to: now) ?? now
            return DayForecast(
                id: index,
                weekday: index == 0 ? String(localized: "Heute") : date.formatted(.dateTime.weekday(.abbreviated)),
                icon: sample.0,
                precipProbability: sample.3,
                precipSum: nil,
                low: sample.1,
                high: sample.2
            )
        }
        return DailyForecastEntry(
            date: .now,
            location: "Berlin",
            days: days,
            minTemp: 11,
            maxTemp: 26,
            backgroundGradient: LinearGradient(
                colors: [.sunriseStart, .sunnyDayEnd], startPoint: .top, endPoint: .bottom)
        )
    }

    static func unavailable(location: String, cityID: String?) -> DailyForecastEntry {
        DailyForecastEntry(
            date: .now,
            location: location,
            days: [],
            minTemp: 0,
            maxTemp: 40,
            backgroundGradient: LinearGradient(
                colors: [.sunriseStart, .sunnyDayEnd], startPoint: .top, endPoint: .bottom),
            cityID: cityID
        )
    }
}
