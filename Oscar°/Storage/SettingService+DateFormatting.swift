import Foundation

extension SettingService {
    nonisolated private static let formatterLock = NSLock()
    nonisolated(unsafe) private static var formatterCache: [String: DateFormatter] = [:]

    nonisolated static func formattedTime(
        _ date: Date,
        timeZone: TimeZone? = nil,
        showsMinutes: Bool = true
    ) -> String {
        let mode = resolvedTimeFormatPreference
        let showsMinutes = showsMinutes || isPartialHour(date, timeZone: timeZone)
        let key = "time|\(mode.rawValue)|\(showsMinutes)|\(timeZone?.identifier ?? "local")"
        return format(date, key: key) {
            $0.locale = .autoupdatingCurrent
            $0.timeZone = timeZone
            switch mode {
            case .system:
                $0.dateStyle = .none
                $0.timeStyle = showsMinutes ? .short : .none
                if !showsMinutes {
                    $0.dateFormat = DateFormatter.dateFormat(
                        fromTemplate: "j",
                        options: 0,
                        locale: .autoupdatingCurrent
                    )
                }
            case .h24:
                $0.dateFormat = showsMinutes ? "HH:mm" : "HH"
            case .h12:
                $0.dateFormat = TimeFormatPreference.twelveHourFormat(showsMinutes ? "h:mm" : "h")
            }
        }
    }

    nonisolated static func formattedHour(_ date: Date, timeZone: TimeZone? = nil) -> String {
        let mode = resolvedTimeFormatPreference
        let uses12h = switch mode {
        case .h24: false
        case .h12: true
        case .system: TimeFormatPreference.systemUses12Hour()
        }
        let showsMinutes = isPartialHour(date, timeZone: timeZone)
        let key = "hour|\(uses12h)|\(showsMinutes)|\(timeZone?.identifier ?? "local")"
        return format(date, key: key) {
            $0.locale = .autoupdatingCurrent
            $0.timeZone = timeZone
            $0.dateFormat = uses12h
                ? TimeFormatPreference.twelveHourFormat(showsMinutes ? "h:mm" : "h", separator: "")
                : showsMinutes ? "HH:mm" : "HH"
        }
    }

    nonisolated static func isPartialHour(_ date: Date, timeZone: TimeZone? = nil) -> Bool {
        let offset = (timeZone ?? .current).secondsFromGMT(for: date)
        return offset % 3600 != 0 && (Int(date.timeIntervalSince1970) + offset) % 3600 >= 60
    }

    nonisolated static func formattedDateTime(_ date: Date, timeZone: TimeZone? = nil) -> String {
        let key = "date|\(timeZone?.identifier ?? "local")"
        let dateString = format(date, key: key) {
            $0.locale = .autoupdatingCurrent
            $0.timeZone = timeZone
            $0.dateStyle = .short
            $0.timeStyle = .none
        }
        return String(localized: "\(dateString), \(formattedTime(date, timeZone: timeZone))")
    }

    nonisolated static func formattedWeekday(_ date: Date, timeZone: TimeZone) -> String {
        format(date, key: "weekday|\(timeZone.identifier)") {
            $0.locale = .autoupdatingCurrent
            $0.timeZone = timeZone
            $0.dateFormat = "EEEE"
        }
    }

    nonisolated static func formattedDayMonth(_ date: Date, timeZone: TimeZone) -> String {
        format(date, key: "dayMonth|\(timeZone.identifier)") {
            $0.locale = .autoupdatingCurrent
            $0.timeZone = timeZone
            $0.setLocalizedDateFormatFromTemplate("d MMM")
        }
    }

    nonisolated static func formattedDayOfMonth(_ date: Date, timeZone: TimeZone) -> String {
        format(date, key: "dayOfMonth|\(timeZone.identifier)") {
            $0.locale = .autoupdatingCurrent
            $0.timeZone = timeZone
            $0.dateFormat = "d"
        }
    }

    nonisolated static func formattedShortWeekday(_ date: Date, timeZone: TimeZone) -> String {
        format(date, key: "shortWeekday|\(timeZone.identifier)") {
            $0.locale = .autoupdatingCurrent
            $0.timeZone = timeZone
            $0.dateFormat = "EEE"
        }
    }

    nonisolated private static func format(
        _ date: Date,
        key: String,
        configure: (DateFormatter) -> Void
    ) -> String {
        formatterLock.withLock {
            let formatter: DateFormatter
            if let cached = formatterCache[key] {
                formatter = cached
            } else {
                formatter = DateFormatter()
                configure(formatter)
                formatterCache[key] = formatter
            }
            return formatter.string(from: date)
        }
    }
}
