import Foundation

enum TemperatureUnit: String, CaseIterable, Identifiable {
    case celsius
    case fahrenheit

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .celsius: "°C"
        case .fahrenheit: "°F"
        }
    }

    func value(fromCelsius celsius: Double) -> Double {
        switch self {
        case .celsius: celsius
        case .fahrenheit: celsius * 9 / 5 + 32
        }
    }

    func rounded(_ celsius: Double) -> Int {
        Int(value(fromCelsius: celsius).rounded())
    }

    func string(_ celsius: Double) -> String {
        "\(rounded(celsius))°"
    }

    func delta(fromCelsius celsius: Double) -> Double {
        switch self {
        case .celsius: celsius
        case .fahrenheit: celsius * 9 / 5
        }
    }

    static var localeDefault: TemperatureUnit {
        UnitTemperature(forLocale: .current) == .fahrenheit ? .fahrenheit : .celsius
    }
}

enum WindSpeedUnit: String, CaseIterable, Identifiable {
    case kmh
    case ms
    case mph
    case kn
    case bft

    var id: String { rawValue }

    var symbol: String { Self.symbols[self] ?? rawValue }

    private static let symbols: [WindSpeedUnit: String] = [
        .kmh: localizedSymbol(UnitSpeed.kilometersPerHour),
        .ms: localizedSymbol(UnitSpeed.metersPerSecond),
        .mph: "mph",
        .kn: localizedSymbol(UnitSpeed.knots),
        .bft: "Bft",
    ]

    func value(fromKilometersPerHour speed: Double) -> Double {
        switch self {
        case .kmh: speed
        case .ms: speed / 3.6
        case .mph: speed / 1.609344
        case .kn: speed / 1.852
        case .bft: Double(BeaufortScale.force(forKilometersPerHour: speed))
        }
    }

    static var localeDefault: WindSpeedUnit {
        switch UnitSpeed(forLocale: .current, usage: .wind) {
        case .milesPerHour: .mph
        case .metersPerSecond: .ms
        case .knots: .kn
        default: .kmh
        }
    }
}

enum PrecipitationUnit: String, CaseIterable, Identifiable {
    case mm
    case inch

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .mm: Self.millimeters
        case .inch: Self.inches
        }
    }

    var rateSymbol: String { "\(symbol)/h" }

    var snowSymbol: String {
        switch self {
        case .mm: Self.centimeters
        case .inch: Self.inches
        }
    }

    var fractionDigits: Int {
        switch self {
        case .mm: 1
        case .inch: 2
        }
    }

    func value(fromMillimeters millimeters: Double) -> Double {
        switch self {
        case .mm: millimeters
        case .inch: millimeters / 25.4
        }
    }

    func snow(fromCentimeters centimeters: Double) -> Double {
        switch self {
        case .mm: centimeters
        case .inch: centimeters / 2.54
        }
    }

    static var localeDefault: PrecipitationUnit {
        UnitLength(forLocale: .current, usage: .rainfall) == .inches ? .inch : .mm
    }

    private static let millimeters = localizedSymbol(UnitLength.millimeters)
    private static let centimeters = localizedSymbol(UnitLength.centimeters)
    private static let inches = "in"
}

enum PressureUnit: String, CaseIterable, Identifiable {
    case hpa
    case inhg
    case mmhg

    var id: String { rawValue }

    var symbol: String { Self.symbols[self] ?? rawValue }

    private static let symbols: [PressureUnit: String] = [
        .hpa: localizedSymbol(UnitPressure.hectopascals),
        .inhg: localizedSymbol(UnitPressure.inchesOfMercury),
        .mmhg: localizedSymbol(UnitPressure.millimetersOfMercury),
    ]

    var fractionDigits: Int {
        switch self {
        case .hpa, .mmhg: 0
        case .inhg: 2
        }
    }

    func value(fromHectopascals hectopascals: Double) -> Double {
        switch self {
        case .hpa: hectopascals
        case .inhg: hectopascals / 33.8639
        case .mmhg: hectopascals / 1.333224
        }
    }

    static var localeDefault: PressureUnit {
        switch UnitPressure(forLocale: .current, usage: .barometric) {
        case .inchesOfMercury: .inhg
        case .millimetersOfMercury: .mmhg
        default: .hpa
        }
    }
}

enum DistanceUnit: String, CaseIterable, Identifiable {
    case km
    case mi

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .km: Self.kilometers
        case .mi: Self.miles
        }
    }

    var areaSymbol: String {
        switch self {
        case .km: Self.squareKilometers
        case .mi: Self.squareMiles
        }
    }

    func value(fromKilometers kilometers: Double) -> Double {
        switch self {
        case .km: kilometers
        case .mi: kilometers / 1.609344
        }
    }

    func area(fromSquareKilometers squareKilometers: Double) -> Double {
        switch self {
        case .km: squareKilometers
        case .mi: squareKilometers / 2.589988
        }
    }

    static var localeDefault: DistanceUnit {
        UnitLength(forLocale: .current, usage: .road) == .miles ? .mi : .km
    }

    private static let kilometers = localizedSymbol(UnitLength.kilometers)
    private static let miles = localizedSymbol(UnitLength.miles)
    private static let squareKilometers = localizedSymbol(UnitArea.squareKilometers)
    private static let squareMiles = localizedSymbol(UnitArea.squareMiles)
}

struct Units: Equatable {
    var temperature: TemperatureUnit
    var wind: WindSpeedUnit
    var precipitation: PrecipitationUnit
    var pressure: PressureUnit
    var distance: DistanceUnit

    static let metric = Units(temperature: .celsius, wind: .kmh, precipitation: .mm, pressure: .hpa, distance: .km)

    func temperatureString(_ celsius: Double?, placeholder: String = "") -> String {
        celsius.map(temperature.string) ?? placeholder
    }

    func preciseTemperatureString(_ celsius: Double?) -> String {
        guard let celsius else { return "–" }
        return "\(number(temperature.value(fromCelsius: celsius), digits: 1))°"
    }

    func windValue(_ kilometersPerHour: Double) -> Double {
        wind.value(fromKilometersPerHour: kilometersPerHour)
    }

    func windNumber(_ kilometersPerHour: Double) -> String {
        number(windValue(kilometersPerHour), digits: wind == .ms ? 1 : 0)
    }

    func windString(_ kilometersPerHour: Double?) -> String {
        guard let kilometersPerHour else { return "–" }
        return "\(windNumber(kilometersPerHour)) \(wind.symbol)"
    }

    func precipitationNumber(_ millimeters: Double) -> String {
        let value = precipitation.value(fromMillimeters: millimeters)
        let smallest = pow(10, -Double(precipitation.fractionDigits))
        guard value <= 0 || value >= smallest / 2 else {
            return "<\(number(smallest, digits: precipitation.fractionDigits))"
        }
        return number(value, digits: precipitation.fractionDigits)
    }

    func precipitationString(_ millimeters: Double?) -> String {
        guard let millimeters else { return "–" }
        return "\(precipitationNumber(millimeters)) \(precipitation.symbol)"
    }

    func precipitationString(_ millimeters: Double?, weatherCode: Double?) -> String {
        let trace = millimeters == 0 && (weatherCode ?? 0) >= 51
        return precipitationString(trace ? 0.01 : millimeters)
    }

    func rateString(_ millimetersPerHour: Double?) -> String {
        guard let millimetersPerHour else { return "–" }
        return "\(precipitationNumber(millimetersPerHour)) \(precipitation.rateSymbol)"
    }

    func pressureNumber(_ hectopascals: Double) -> String {
        number(pressure.value(fromHectopascals: hectopascals), digits: pressure.fractionDigits)
    }

    func pressureString(_ hectopascals: Double?) -> String {
        guard let hectopascals else { return "–" }
        return "\(pressureNumber(hectopascals)) \(pressure.symbol)"
    }

    func distanceString(_ kilometers: Double?) -> String {
        guard let kilometers else { return "–" }
        return "\(number(distance.value(fromKilometers: kilometers), digits: 1)) \(distance.symbol)"
    }

    func areaString(_ squareKilometers: Double?) -> String {
        guard let squareKilometers else { return "–" }
        return "\(number(distance.area(fromSquareKilometers: squareKilometers), digits: 0)) \(distance.areaSymbol)"
    }

    func number(_ value: Double, digits: Int) -> String {
        let style = FloatingPointFormatStyle<Double>.number.grouping(.never).precision(.fractionLength(digits))
        let text = value.formatted(style)
        guard value.sign == .minus, text == (-0.0).formatted(style) else { return text }
        return 0.0.formatted(style)
    }
}

extension String {
    static func signed(_ value: Int) -> String {
        value < 0 ? "−\(-value)" : "\(value)"
    }

    static func rangeText(_ low: String, _ high: String) -> String {
        if low == high { return low }
        guard low.hasPrefix("−") || high.hasPrefix("−") else { return low + "–" + high }
        return String(localized: "\(low) bis \(high)")
    }
}

private let appLocale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")

private func localizedSymbol<UnitType: Dimension>(_ unit: UnitType) -> String {
    if appLocale.language.languageCode == .chinese { return unit.symbol }
    let text = Measurement(value: 1, unit: unit)
        .formatted(.measurement(width: .abbreviated, usage: .asProvided).locale(appLocale).attributed)
    let symbol = text.runs
        .filter { $0.measurement == .unit }
        .map { String(text[$0.range].characters) }
        .joined()
    return symbol.isEmpty ? unit.symbol : symbol
}

enum BeaufortScale {
    static func force(forKilometersPerHour speed: Double) -> Int {
        switch max(0, speed) {
        case ..<1: 0
        case ..<6: 1
        case ..<12: 2
        case ..<20: 3
        case ..<29: 4
        case ..<39: 5
        case ..<50: 6
        case ..<62: 7
        case ..<75: 8
        case ..<89: 9
        case ..<103: 10
        case ..<118: 11
        default: 12
        }
    }
}
