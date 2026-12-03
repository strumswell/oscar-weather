import SwiftUI

enum EnsembleLens: CaseIterable, Identifiable {
    case sky, high, low, precipitation, wind

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .sky: "Himmel"
        case .high: "Höchstwert"
        case .low: "Tiefstwert"
        case .precipitation: "Niederschlag"
        case .wind: "Wind"
        }
    }

    var systemImage: String {
        switch self {
        case .sky: "cloud.sun"
        case .high: "thermometer.high"
        case .low: "thermometer.low"
        case .precipitation: "drop"
        case .wind: "wind"
        }
    }

    var color: Color {
        switch self {
        case .sky: .yellow
        case .high: .red
        case .low: .cyan
        case .precipitation: .hourlyRain
        case .wind: .teal
        }
    }
}

extension EnsembleSky {
    var title: String {
        switch self {
        case .sun: String(localized: "Sonne")
        case .clouds: String(localized: "Wolken")
        case .rain: String(localized: "Regen")
        case .snow: String(localized: "Schnee")
        }
    }

    var color: Color {
        switch self {
        case .sun: .yellow
        case .clouds: Color(white: 0.72)
        case .rain: .hourlyRain
        case .snow: .white
        }
    }
}

enum EnsembleAgreement: Int {
    case disagree, partly, agree

    init?(_ lens: EnsembleLens, of day: EnsembleDay) {
        switch lens {
        case .sky:
            guard let tenths = day.wetTenths else { return nil }
            switch tenths {
            case 0, 1, 9, 10: self = .agree
            case 2, 8: self = .partly
            default: self = .disagree
            }
        case .high, .low:
            guard let spread = lens == .high ? day.high : day.low else { return nil }
            self = Self(spread.high - spread.low, agreeBelow: 3, partlyBelow: 6)
        case .wind:
            guard let spread = day.wind else { return nil }
            self = Self(spread.high - spread.low, agreeBelow: 10, partlyBelow: 20)
        case .precipitation:
            guard let spread = day.precipitation else { return nil }
            self = Self((spread.high + 2) / (spread.low + 2), agreeBelow: 2, partlyBelow: 4)
        }
    }

    init?(day: EnsembleDay) {
        let levels = EnsembleLens.allCases.compactMap { Self($0, of: day)?.rawValue }
        guard !levels.isEmpty else { return nil }
        let sum = levels.reduce(0, +)
        if sum >= 2 * levels.count - 1 {
            self = .agree
        } else if sum < levels.count {
            self = .disagree
        } else {
            self = .partly
        }
    }

    private init(_ value: Double, agreeBelow: Double, partlyBelow: Double) {
        self = value < agreeBelow ? .agree : value < partlyBelow ? .partly : .disagree
    }

    var heading: String {
        switch self {
        case .agree: String(localized: "Einig")
        case .partly: String(localized: "Teils einig")
        case .disagree: String(localized: "Uneinig")
        }
    }

    var footnote: String {
        switch self {
        case .agree: String(localized: "Fast alle Berechnungen sagen dasselbe")
        case .partly: String(localized: "Die Berechnungen stimmen nur teilweise überein")
        case .disagree: String(localized: "Die Berechnungen gehen weit auseinander")
        }
    }

    var rowWord: String {
        switch self {
        case .agree: String(localized: "einig")
        case .partly: String(localized: "teils einig")
        case .disagree: String(localized: "uneinig")
        }
    }
}
