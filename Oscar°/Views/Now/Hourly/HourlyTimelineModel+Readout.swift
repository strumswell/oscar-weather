import SwiftUI

extension HourlyTimelineModel {
    private func nearestValue(in values: [Double]) -> Double? {
        guard hasData, let first = times.first, !values.isEmpty else { return nil }
        let index = Int(((scrubTime - first) / 3_600).rounded())
        guard values.indices.contains(index) else { return values.last }
        return values[index]
    }

    var dateLabel: String {
        guard hasData else { return "" }
        return dayLabel + " " + SettingService.formattedDayMonth(Date(timeIntervalSince1970: scrubTime), timeZone: timeZone)
    }

    var titleLabel: String {
        guard hasData else { return "" }
        return String(localized: "\(dayLabel.prefix(1).uppercased() + dayLabel.dropFirst()), \(clockLabel)")
    }

    private var dayLabel: String {
        HourlyFormatting.dayLabel(timestamp: scrubTime, timeZone: timeZone, now: DeviceClock.now)
    }

    var eyebrowLabel: String {
        guard hasData else { return "" }
        let date = Date(timeIntervalSince1970: scrubTime)
        let dayMonth = SettingService.formattedDayMonth(date, timeZone: timeZone)
        let weekday = SettingService.formattedWeekday(date, timeZone: timeZone)
        guard dayLabel != weekday else { return dayMonth }
        return weekday + " · " + dayMonth
    }

    var clockLabel: String {
        guard hasData else { return "" }
        let displayTime = (scrubTime / 600).rounded(.down) * 600
        return HourlyFormatting.timeString(timestamp: displayTime, timeZone: timeZone)
    }

    var timeLabel: String {
        guard hasData else { return "" }
        return dateLabel + ", " + clockLabel
    }

    var temperatureLabel: String {
        units.temperatureString(sample(temperature))
    }

    func dayCode(at index: Int) -> Double? {
        guard let code = weathercode[safe: index] else { return nil }
        let amount = precipitation[safe: index]
        return HourlyFormatting.codeWithoutTrace(
            HourlyFormatting.weatherCode(
                code,
                precipitation: amount,
                snowfall: snowy[safe: index],
                radarKind: radarKinds[safe: index] ?? nil),
            precipitation: amount)
    }

    var conditionLabel: String {
        guard hasData, let first = times.first else { return "" }
        let index = Int(((scrubTime - first) / 3_600).rounded())
        if dayWindow != nil, let code = dayCode(at: index) {
            return WeatherConditionLabel.text(for: Int(code))
        }
        var code = Int(nearestValue(in: weathercode) ?? 0)
        if code < 51 || code > 99, precipitationRate >= 0.1 {
            code = (sample(snowy) ?? 0) > 0 ? 71 : 61
        }
        return WeatherConditionLabel.text(for: WeatherConditionLabel.code(code, radarKind: radarKinds[safe: index] ?? nil))
    }

    var precipitationRate: Double {
        sample(precipitation) ?? 0
    }

    var windLabel: String {
        guard let speed = sample(windspeed) else { return "--" }
        return units.windString(speed)
    }

    func rowValue(for lens: HourlyLens) -> String? {
        guard hasData else { return nil }
        let layout = layout(for: lens)
        switch lens {
        case .overview:
            return units.temperatureString(sample(temperature))
        case .clouds:
            return layout.extremeFormat(sample(cloudcover) ?? 0)
        default:
            guard let primary = layout.primary, let value = sample(primary.values) else { return nil }
            return layout.extremeFormat(value)
        }
    }

    var accessibilityValue: String {
        guard hasData else { return "" }
        return timeLabel + ", " + temperatureLabel + ", " + conditionLabel
            + ", " + String(localized: "Wind") + " " + windLabel
    }
}
