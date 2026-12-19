import SwiftUI
import UIKit

struct EnvironmentMetric: Identifiable {
    let id: String
    let label: String
    let subscriptLabel: String?
    let rawValue: Double
    let severityFraction: Double
    let color: Color
    let gradient: Gradient
    let gaugeMinLabel: String
    let gaugeMaxLabel: String
    let statusKey: String

    var gaugeValue: Double { severityFraction }

    private static let aqiColorStops = EUAirQualityBand.gradientStops

    private static let pollenColorStops: [(location: Double, color: Color)] = [
        (0.0,  Color(light: Color(hex: 0x2A9D4B), dark: .green)),
        (0.25, .scaleYellow),
        (0.5,  .scaleOrange),
        (0.75, .red),
        (1.0,  .purple),
    ]

    private static let uvColors: [Color] = [
        Color(light: Color(hex: 0x3E9400), dark: Color(red: 78/255,  green: 180/255, blue:   0)),
        Color(light: Color(hex: 0x3E9400), dark: Color(red: 78/255,  green: 180/255, blue:   0)),
        Color(light: Color(hex: 0x739900), dark: Color(red: 159/255, green: 206/255, blue:   1/255)),
        Color(light: Color(hex: 0xAD9200), dark: Color(red: 247/255, green: 228/255, blue:   0)),
        Color(light: Color(hex: 0xC98600), dark: Color(red: 248/255, green: 182/255, blue:   0)),
        Color(light: Color(hex: 0xE07400), dark: Color(red: 248/255, green: 135/255, blue:   0)),
        Color(red: 248/255, green:  89/255, blue:   0),
        Color(red: 232/255, green:  44/255, blue:  13/255),
        Color(red: 216/255, green:   1/255, blue:  29/255),
        Color(red: 255/255, green:   0,     blue: 154/255),
        Color(red: 181/255, green:  76/255, blue: 255/255),
        Color(light: Color(hex: 0x7B6CF0), dark: Color(red: 153/255, green: 140/255, blue: 255/255)),
        Color(light: Color(hex: 0xB8609A), dark: Color(red: 212/255, green: 140/255, blue: 189/255)),
        Color(light: Color(hex: 0xC272A8), dark: Color(red: 234/255, green: 168/255, blue: 211/255)),
        Color(light: Color(hex: 0xC47AAE), dark: Color(red: 244/255, green: 200/255, blue: 229/255)),
    ]

    static let aqiGradient = Gradient(stops: aqiColorStops.map { .init(color: $0.color, location: $0.location) })
    static let pollenGradient = Gradient(stops: pollenColorStops.map { .init(color: $0.color, location: $0.location) })
    static let uvGradient: Gradient = {
        let last = Double(uvColors.count - 1)
        return Gradient(stops: uvColors.enumerated().map { .init(color: $1, location: Double($0) / last) })
    }()

    static func forAQI(id: String, label: String, subscript_: String? = nil, value: Double?) -> EnvironmentMetric? {
        guard let v = value else { return nil }
        let fraction = min(v / 100.0, 1.0)
        return EnvironmentMetric(
            id: id, label: label, subscriptLabel: subscript_,
            rawValue: v, severityFraction: fraction,
            color: colorFromStops(aqiColorStops, at: fraction),
            gradient: aqiGradient,
            gaugeMinLabel: "0", gaugeMaxLabel: "100",
            statusKey: EUAirQualityBand(value: v).statusKey
        )
    }

    static func forUV(value: Double?) -> EnvironmentMetric? {
        guard let v = value else { return nil }
        let idx = min(max(Int(v.rounded()), 0), uvColors.count - 1)
        let fraction = min(v / Double(uvColors.count - 1), 1.0)
        return EnvironmentMetric(
            id: "uv", label: "UV", subscriptLabel: nil,
            rawValue: v, severityFraction: fraction,
            color: uvColors[idx],
            gradient: uvGradient,
            gaugeMinLabel: "0", gaugeMaxLabel: "13",
            statusKey: UVIndexCategory(uvIndex: v).titleKey
        )
    }

    static func forPollen(type: PollenType, label: String, value: Double?) -> EnvironmentMetric? {
        guard let v = value else { return nil }
        let tier = type.tier(for: v)
        let fraction = tier.severityFraction
        return EnvironmentMetric(
            id: label.lowercased(), label: label, subscriptLabel: nil,
            rawValue: v, severityFraction: fraction,
            color: colorFromStops(pollenColorStops, at: fraction),
            gradient: pollenGradient,
            gaugeMinLabel: "0", gaugeMaxLabel: "\(type.displayMax)",
            statusKey: tier.titleKey
        )
    }
}

func currentEnvironmentHourIndex(
    time: [Double],
    now: Date = .now,
    calendar: Calendar = .current
) -> Int? {
    guard !time.isEmpty else { return nil }

    let currentHour = calendar.dateInterval(of: .hour, for: now)?.start ?? now
    let currentHourTimestamp = currentHour.timeIntervalSince1970

    if let exactIndex = time.firstIndex(where: { abs($0 - currentHourTimestamp) < 1 }) {
        return exactIndex
    }

    if let latestAvailableIndex = time.lastIndex(where: { $0 <= currentHourTimestamp }) {
        return latestAvailableIndex
    }

    return time.enumerated().min {
        abs($0.element - currentHourTimestamp) < abs($1.element - currentHourTimestamp)
    }?.offset
}

func environmentValue<T>(
    from values: [T]?,
    time: [Double],
    now: Date = .now,
    calendar: Calendar = .current
) -> T? {
    guard let values,
          let index = currentEnvironmentHourIndex(time: time, now: now, calendar: calendar),
          index < values.count else {
        return nil
    }

    return values[index]
}

private func colorFromStops(_ stops: [(location: Double, color: Color)], at fraction: Double) -> Color {
    for i in 0..<stops.count - 1 {
        let (t0, c0) = (stops[i].location, stops[i].color)
        let (t1, c1) = (stops[i + 1].location, stops[i + 1].color)
        if fraction <= t1 {
            let t = (fraction - t0) / (t1 - t0)
            return interpolate(c0, c1, t: t)
        }
    }
    return stops.last!.color
}

private func interpolate(_ a: Color, _ b: Color, t: Double) -> Color {
    let clamped = max(0, min(1, t))
    return Color(uiColor: UIColor { traits in
        let from = a.components(traits)
        let to = b.components(traits)
        return UIColor(
            red: lerp(from.red, to.red, t: clamped),
            green: lerp(from.green, to.green, t: clamped),
            blue: lerp(from.blue, to.blue, t: clamped),
            alpha: 1
        )
    })
}

private func lerp(_ a: Double, _ b: Double, t: Double) -> Double {
    a + (b - a) * t
}

private extension Color {
    func components(_ traits: UITraitCollection) -> (red: Double, green: Double, blue: Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        UIColor(self).resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: nil)
        return (Double(r), Double(g), Double(b))
    }
}

extension Color {
    static let scaleYellow = Color(light: Color(hex: 0xAD9200), dark: .yellow)
    static let scaleOrange = Color(light: Color(hex: 0xD97A00), dark: .orange)

    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { traits in
            UIColor(traits.userInterfaceStyle == .dark ? dark : light).resolvedColor(with: traits)
        })
    }
}
