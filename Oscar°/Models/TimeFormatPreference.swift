import SwiftUI

enum TimeFormatPreference: String, CaseIterable, Identifiable {
    case system
    case h24
    case h12

    var id: String { rawValue }

    var resolvedAPIValue: String {
        switch self {
        case .system:
            return Self.systemResolvedAPIValue
        case .h24:
            return "h24"
        case .h12:
            return "h12"
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .system:
            return "System"
        case .h24:
            return "24 Stunden"
        case .h12:
            return "12 Stunden"
        }
    }

    static var systemResolvedAPIValue: String {
        systemUses12Hour() ? "h12" : "h24"
    }

    static func systemUses12Hour(locale: Locale = .autoupdatingCurrent) -> Bool {
        let format = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? ""
        return format.contains("a") || format.contains("B")
    }

    static func twelveHourFormat(_ hour: String, separator: String = " ", locale: Locale = .autoupdatingCurrent) -> String {
        let format = DateFormatter.dateFormat(fromTemplate: "h", options: 0, locale: locale) ?? ""
        let period = format.prefix { $0 != "h" && $0 != "K" }
        return period.contains("a") || period.contains("B") ? period + hour : hour + separator + "a"
    }
}
