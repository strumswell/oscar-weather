#if DEBUG

import CoreLocation
import Foundation
import ImageIO
import UIKit
import UserNotifications

enum ScreenshotFixtures {
    static let latitude = 51.3397
    static let longitude = 12.3731

    static var storyNow: Date {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: .now) ?? .now
        let hour = override("screenshotHour").flatMap(Int.init) ?? 14
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    private static func override(_ key: String) -> String? {
        UserDefaults.standard.string(forKey: key)
    }

    private static var isDayNow: Double {
        (5...20).contains(Calendar.current.component(.hour, from: storyNow)) ? 1 : 0
    }

    static var storyDayStart: Date { Calendar.current.startOfDay(for: storyNow) }

    private static var sunnyStory: Bool {
        if let story = override("screenshotStory") { return story == "sunny" }
        return ScreenshotMode.scene == .nowForecast || ScreenshotMode.scene == .nowClear
    }

    private static var showersStory: Bool {
        if let story = override("screenshotStory") { return story == "showers" }
        return ScreenshotMode.scene == .hourlyDetail
    }

    static var approachingStory: Bool {
        if let story = override("screenshotStory") { return story == "approaching" }
        return ScreenshotMode.scene == .nowRain
    }

    private static func byStory<T>(rain: T, sunny: T, showers: T) -> T {
        if sunnyStory { return sunny }
        if showersStory { return showers }
        return rain
    }

    private static func localized(de: String, en: String, tr: String) -> String {
        switch Locale.current.language.languageCode?.identifier {
        case "de": de
        case "tr": tr
        default: en
        }
    }

    static func forecastJSON() -> [String: Any] {
        let calendar = Calendar.current
        let now = storyNow
        let dayStart = storyDayStart
        let hourIndex = calendar.component(.hour, from: now)

        let hourCount = 12 * 24
        let times = (0..<hourCount).map { dayStart.timeIntervalSince1970 + Double($0) * 3600 }

        func precipitation(_ dt: Int) -> Double {
            if sunnyStory { return 0 }
            if showersStory {
                return switch dt {
                case 3: 0.4
                case 4: 1.3
                case 5: 2.1
                case 6: 1.1
                case 7: 0.3
                default: 0
                }
            }
            if approachingStory && dt <= 0 { return 0 }
            return switch dt {
            case ..<0: 4.2
            case 0: 8.6
            case 1: 7.4
            case 2: 5.2
            case 3: 3.1
            case 4: 1.8
            case 5: 0.9
            case 6: 0.4
            case 7: 0.2
            default: 0
            }
        }
        func weathercode(_ dt: Int) -> Double {
            if sunnyStory {
                let hour = (dt + hourIndex + 48) % 24
                guard (8...19).contains(hour) else { return 1 }
                return hour % 4 == 1 ? 2 : (hour % 2 == 0 ? 1 : 0)
            }
            if showersStory {
                return switch dt {
                case ..<3: 2
                case 3: 3
                case 4...6: 80
                case 7: 3
                case 8...13: 2
                default: 1
                }
            }
            if approachingStory && dt <= 0 { return 2 }
            return switch dt {
            case ..<2: 65
            case 2...3: 63
            case 4...5: 61
            case 6...7: 80
            case 8...10: 3
            case 11...14: 2
            default: 1
            }
        }
        func temperature(_ dt: Int) -> Double {
            if sunnyStory {
                let hour = Double((dt + hourIndex + 48) % 24)
                return 18 + 9 * exp(-pow((hour - 15) / 4.5, 2))
            }
            if showersStory {
                let hour = Double((dt + hourIndex + 48) % 24)
                return 15 + 6.5 * exp(-pow((hour - 15) / 5, 2))
            }
            let clearing = min(max(Double(dt) - 6, 0), 16)
            let hour = Double((dt + hourIndex + 48) % 24)
            let swing = min(max(Double(dt) - 12, 0), 24) / 24
            return 14.0 + clearing * 0.5 + swing * 5 * exp(-pow((hour - 15) / 5, 2))
        }

        let temperatureNow = byStory(
            rain: 14.3, sunny: (temperature(0) * 10).rounded() / 10, showers: 21.4
        )
        let temperatureShift =
            (override("screenshotTemperature").flatMap(Double.init) ?? temperatureNow) - temperatureNow
        let weathercodeNow = override("screenshotWeathercode").flatMap(Double.init)
        let currentWeathercode = weathercodeNow ?? byStory(rain: weathercode(0), sunny: weathercode(0), showers: 2)
        let currentTime = dayStart.timeIntervalSince1970 + Double(hourIndex) * 3600
        let slots = -2..<4

        let dts = (0..<hourCount).map { $0 - hourIndex }
        let hourly: [String: Any] = [
            "time": times,
            "temperature_2m": dts.map { temperature($0) + temperatureShift },
            "relativehumidity_2m": dts.map { dt -> Double in
                byStory(rain: 94 - min(max(Double(dt) - 4, 0), 20) * 1.8, sunny: 52, showers: 66)
            },
            "apparent_temperature": dts.map { temperature($0) + temperatureShift - (sunnyStory ? 0.6 : 1.4) },
            "pressure_msl": dts.map { dt -> Double in
                byStory(rain: 1004 + min(max(Double(dt), -6), 30) * 0.4, sunny: 1022, showers: 1013)
            },
            "cloudcover": dts.map { dt -> Double in
                byStory(
                    rain: approachingStory && dt <= 0 ? 55 : min(100, max(15, 100 - max(Double(dt) - 5, 0) * 7)),
                    sunny: 22,
                    showers: (3...7).contains(dt) ? 85 : 45
                )
            },
            "windspeed_10m": dts.map { dt -> Double in
                byStory(rain: max(12, 32 - max(Double(dt), 0) * 1.1), sunny: 11, showers: 15)
            },
            "winddirection_10m": dts.map { 245 + Double(($0 % 8) * 3) },
            "precipitation": dts.map(precipitation),
            "precipitation_probability": dts.map { dt -> Double in
                if sunnyStory { return 3 }
                if showersStory { return (2...7).contains(dt) ? 60 : 15 }
                return switch dt {
                case ..<4: 100
                case 4...7: 70
                case 8...12: 25
                default: 8
                }
            },
            "weathercode": dts.map { dt in
                (-1...1).contains(dt) ? weathercodeNow ?? weathercode(dt) : weathercode(dt)
            },
            "snowfall": Array(repeating: 0.0, count: hourCount),
            "soil_temperature_0cm": dts.map { 15 + min(max(Double($0) - 6, 0), 20) * 0.2 },
            "soil_temperature_6cm": Array(repeating: 15.5, count: hourCount),
            "soil_temperature_18cm": Array(repeating: 15.0, count: hourCount),
            "soil_temperature_54cm": Array(repeating: 14.2, count: hourCount),
            "soil_moisture_0_1cm": dts.map { min(0.42, 0.34 + max(0, 4 - abs(Double($0))) * 0.02) },
            "soil_moisture_1_3cm": Array(repeating: 0.33, count: hourCount),
            "soil_moisture_3_9cm": Array(repeating: 0.31, count: hourCount),
            "soil_moisture_9_27cm": Array(repeating: 0.29, count: hourCount),
            "soil_moisture_27_81cm": Array(repeating: 0.27, count: hourCount),
            "et0_fao_evapotranspiration": (0..<hourCount).map { i -> Double in
                let hour = Double(i % 24)
                return max(0, 0.32 * exp(-pow((hour - 14) / 4, 2)))
            },
            "is_day": (0..<hourCount).map { (5...20).contains($0 % 24) ? 1.0 : 0.0 },
        ]

        let dayCount = 12
        let dailyTimes = (0..<dayCount).map { dayStart.timeIntervalSince1970 + Double($0) * 86_400 }
        let daily: [String: Any] = [
            "time": dailyTimes,
            "temperature_2m_max": byStory(
                rain: [24, 19, 22, 24, 26, 25, 21, 24, 27, 25, 23, 26],
                sunny: [27, 28, 26, 27, 29, 28, 26, 25, 27, 28, 26, 27],
                showers: [21, 22, 20, 23, 24, 22, 21, 23, 25, 24, 22, 23]
            ).map { Double($0) + temperatureShift },
            "temperature_2m_min": byStory(
                rain: [13, 12, 13, 14, 15, 16, 14, 13, 15, 16, 14, 15],
                sunny: [16, 17, 16, 15, 17, 18, 16, 15, 16, 17, 16, 16],
                showers: [14, 13, 12, 14, 15, 14, 13, 14, 15, 15, 13, 14]
            ).map { Double($0) + temperatureShift },
            "precipitation_sum": byStory(
                rain: [38.4, 11.2, 0.4, 0, 0, 0.2, 6.8, 0, 0, 0.6, 0, 0.2],
                sunny: Array(repeating: 0.0, count: dayCount),
                showers: [5.2, 1.4, 0, 0.3, 0, 0, 2.6, 0, 0, 0.4, 0, 0]
            ),
            "precipitation_probability_max": byStory(
                rain: [100, 85, 30, 5, 0, 15, 65, 5, 0, 25, 10, 20],
                sunny: [0, 0, 5, 0, 0, 5, 10, 0, 0, 5, 0, 0],
                showers: [60, 40, 10, 20, 5, 5, 45, 5, 0, 20, 5, 5]
            ),
            "weathercode": byStory(
                rain: [65, 80, 3, 1, 0, 2, 61, 1, 0, 3, 1, 2],
                sunny: [0, 0, 1, 0, 0, 1, 2, 1, 0, 0, 1, 0],
                showers: [80, 61, 2, 3, 1, 1, 80, 2, 0, 3, 1, 2]
            ),
            "sunrise": dailyTimes.map { $0 + 5 * 3600 },
            "sunset": dailyTimes.map { $0 + 21.5 * 3600 },
            "sunshine_duration": byStory(
                rain: [1.5, 3.2, 7.4, 11.8, 13.6, 9.1, 2.6, 11.3, 13.9, 6.7, 10.2, 8.4],
                sunny: [14.2, 14.5, 12.8, 14.1, 14.6, 12.9, 9.7, 12.4, 14.3, 14.4, 12.7, 14.2],
                showers: [4.8, 5.6, 9.3, 7.1, 12.2, 12.5, 5.1, 9.6, 13.8, 6.9, 12.1, 9.4]
            ).map { $0 * 3600 },
        ]

        return [
            "latitude": latitude,
            "longitude": longitude,
            "elevation": 38,
            "generationtime_ms": 0.5,
            "utc_offset_seconds": TimeZone.current.secondsFromGMT(),
            "timezone_abbreviation": TimeZone.current.abbreviation() ?? "CEST",
            "hourly": hourly,
            "hourly_units": [
                "time": "unixtime",
                "temperature_2m": "°C",
                "apparent_temperature": "°C",
                "precipitation": "mm",
                "weathercode": "wmo code",
                "cloudcover": "%",
                "windspeed_10m": "km/h",
                "winddirection_10m": "°",
                "soil_temperature_0cm": "°C",
                "soil_moisture_0_1cm": "m³/m³",
                "et0_fao_evapotranspiration": "mm",
            ],
            "daily": daily,
            "daily_units": [
                "time": "unixtime",
                "temperature_2m_max": "°C",
                "temperature_2m_min": "°C",
                "precipitation_sum": "mm",
                "precipitation_probability_max": "%",
                "weathercode": "wmo code",
            ],
            "minutely_15": [
                "time": slots.map { currentTime + Double($0) * 900 },
                "temperature_2m": slots.map { _ in temperatureNow + temperatureShift },
                "weathercode": slots.map { _ in currentWeathercode },
                "precipitation": slots.map { _ in precipitation(0) / 4 },
            ],
            "current": [
                "cloudcover": approachingStory ? 55 : byStory(rain: 100, sunny: 20, showers: 45),
                "time": currentTime,
                "temperature": temperatureNow + temperatureShift,
                "windspeed": byStory(rain: 32, sunny: 11, showers: 15),
                "wind_direction_10m": 245,
                "weathercode": currentWeathercode,
                "precipitation": precipitation(0) / 4,
                "is_day": isDayNow,
            ],
        ]
    }

    static func airQualityJSON() -> [String: Any] {
        let dayStart = storyDayStart
        let hourCount = 72
        let times = (0..<hourCount).map { dayStart.timeIntervalSince1970 + Double($0) * 3600 }

        func bell(_ hourOfDay: Double, peak: Double, width: Double) -> Double {
            let x = (hourOfDay - 14) / width
            return peak * exp(-x * x)
        }
        let uvPeaks: [Double] = [2.5, 5.5, 6.5]
        var aqi: [Double] = []
        var pm25: [Double] = []
        var pm10: [Double] = []
        var no2: [Double] = []
        var o3: [Double] = []
        var so2: [Double] = []
        var uv: [Double] = []
        var grass: [Double] = []
        var mugwort: [Double] = []
        var ragweed: [Double] = []
        for i in 0..<hourCount {
            let day = i / 24
            let hour = Double(i % 24)
            let commute = exp(-pow((hour - 8) / 2.5, 2)) + exp(-pow((hour - 18) / 2.5, 2))
            aqi.append((21 + 5 * sin(hour / 24 * 2 * .pi) + Double(day) * 2).rounded())
            pm25.append((11 + 4 * commute + Double(day)).rounded())
            pm10.append((17 + 5 * commute + Double(day)).rounded())
            no2.append((13 + 7 * commute).rounded())
            o3.append((26 + bell(hour, peak: 16, width: 4) + Double(day) * 3).rounded())
            so2.append((5 + commute).rounded())
            uv.append((bell(hour, peak: uvPeaks[day], width: 3) * 10).rounded() / 10)
            let pollenDamp = day == 0 ? 0.4 : 1.0
            grass.append((bell(hour, peak: 26, width: 5) * pollenDamp).rounded())
            mugwort.append((bell(hour, peak: 8, width: 5) * pollenDamp).rounded())
            ragweed.append((bell(hour, peak: 3, width: 5) * pollenDamp).rounded())
        }

        return [
            "latitude": latitude,
            "longitude": longitude,
            "hourly": [
                "time": times,
                "european_aqi": aqi,
                "european_aqi_pm2_5": pm25,
                "european_aqi_pm10": pm10,
                "european_aqi_no2": no2,
                "european_aqi_o3": o3,
                "european_aqi_so2": so2,
                "uv_index": uv,
                "alder_pollen": Array(repeating: 0.0, count: hourCount),
                "birch_pollen": Array(repeating: 0.0, count: hourCount),
                "grass_pollen": grass,
                "mugwort_pollen": mugwort,
                "olive_pollen": Array(repeating: 0.0, count: hourCount),
                "ragweed_pollen": ragweed,
            ] as [String: Any],
        ]
    }

    static func alertsJSON() -> [String: Any] {
        if sunnyStory || showersStory { return ["alertCount": 0, "alerts": [] as [Any]] }
        let formatter = ISO8601DateFormatter()
        let now = storyNow
        let event = localized(
            de: "Ergiebiger Dauerregen",
            en: "Persistent heavy rain",
            tr: "ŞİDDETLİ SÜREKLİ YAĞIŞ"
        )
        let headline = localized(
            de: "Amtliche Warnung vor ergiebigem Dauerregen",
            en: "Warning of persistent heavy rain",
            tr: "ŞİDDETLİ YAĞIŞ UYARISI"
        )
        let description = localized(
            de: "Es tritt ergiebiger Dauerregen auf. Niederschlagsmengen bis 60 l/m² in 12 Stunden. Örtlich sind Überflutungen von Straßen und Unterführungen möglich.",
            en: "Persistent heavy rain is occurring. Precipitation amounts of up to 60 l/m² within 12 hours. Local flooding of roads and underpasses is possible.",
            tr: "Şiddetli ve sürekli yağış bekleniyor. 12 saat içinde metrekareye 60 litreye kadar yağış düşebilir. Yollarda ve alt geçitlerde su baskınları görülebilir."
        )
        let alert: [String: Any] = [
            "alertId": "screenshot.heavy.rain",
            "source": "dwd",
            "event": event,
            "severity": "severe",
            "urgency": "Immediate",
            "certainty": "Likely",
            "responseType": "Prepare",
            "onsetAt": formatter.string(from: now.addingTimeInterval(-2 * 3600)),
            "expiresAt": formatter.string(from: now.addingTimeInterval(10 * 3600)),
            "headline": headline,
            "description": description,
        ]
        return ["alertCount": 1, "alerts": [alert]]
    }

    static func precipSeriesJSON(for url: URL? = nil) -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        let now = storyNow
        let peak: Double = ScreenshotMode.scene == .places
            ? (url.map { isNear($0, place: essen) } == true ? 3.4 : 0)
            : byStory(rain: 7.4, sunny: 0, showers: 0)
        let kind = UserDefaults.standard.string(forKey: "fixtureSeriesKind")
        let series = stride(from: -30, through: 105, by: 5).map { minutes -> [String: Any] in
            let t = Double(minutes)
            let value = approachingStory
                ? (minutes < 15 ? 0 : peak * exp(-pow((t - 60) / 30, 2)))
                : peak * exp(-pow((t - 10) / 48, 2))
                    + (peak > 0 ? 1.9 : 0) * exp(-pow((t - 90) / 22, 2))
            var sample: [String: Any] = [
                "timestamp": formatter.string(from: now.addingTimeInterval(t * 60)),
                "precipitation": (value * 10).rounded() / 10,
                "is_forecast": minutes > 0,
            ]
            if let kind { sample["kind"] = kind }
            return sample
        }
        return [
            "source": "dwd",
            "unit": "mm/h",
            "latitude": latitude,
            "longitude": longitude,
            "series": series,
        ]
    }

    static func stationsJSON() -> [String: Any] {
        let formatter = ISO8601DateFormatter()
        let now = storyNow.addingTimeInterval(-10 * 60)
        let temperatureNow = byStory(rain: 14.3, sunny: 27.0, showers: 21.4)
        let amplitude = byStory(rain: 3.0, sunny: 9.0, showers: 6.0)
        let code = byStory(rain: approachingStory ? 3 : 61, sunny: 0, showers: 2)
        func curve(_ date: Date) -> Double {
            let hour = Double(Calendar.current.component(.hour, from: date))
            return amplitude * exp(-pow((hour - 15) / 4.5, 2))
        }
        let stations: [(id: String, name: String, lat: Double, lon: Double, km: Double, bearing: Double, offset: Double)] = [
            ("10471", "Leipzig/Holzhausen", 51.3151, 12.4462, 5.8, 120, -0.4),
            ("10469", "Leipzig/Halle", 51.4347, 12.2396, 14.0, 315, 0.3),
            ("10466", "Bad Lauchstädt", 51.3907, 11.8760, 34.8, 280, -0.8),
        ]
        return [
            "generated_at": formatter.string(from: storyNow),
            "stations": stations.map { station -> [String: Any] in
                func reading(_ date: Date) -> [String: Any] {
                    let temperature = temperatureNow + station.offset + curve(date) - curve(now)
                    return [
                        "time": formatter.string(from: date),
                        "temperature_c": (temperature * 10).rounded() / 10,
                        "humidity_pct": byStory(rain: 88, sunny: 45, showers: 62),
                        "wind_speed_ms": byStory(rain: 8.4, sunny: 3.1, showers: 4.2),
                        "wind_direction_deg": 245,
                        "pressure_hpa": byStory(rain: 1002, sunny: 1022, showers: 1013),
                    ]
                }
                var current = reading(now)
                current["weather_code"] = code
                return [
                    "id": station.id,
                    "name": station.name,
                    "source": "dwd",
                    "latitude": station.lat,
                    "longitude": station.lon,
                    "distance_km": station.km,
                    "bearing_deg": station.bearing,
                    "last_report_at": formatter.string(from: now),
                    "current": current,
                    "history": stride(from: -24, through: 0, by: 1).map {
                        reading(now.addingTimeInterval(Double($0) * 3600))
                    },
                ]
            },
        ]
    }

    static func archiveJSON(for url: URL) -> [String: Any] {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func date(_ name: String, fallback: Date) -> Date {
            guard let raw = query.first(where: { $0.name == name })?.value,
                  let parsed = dayFormatter.date(from: raw) else { return fallback }
            return parsed
        }
        let series = archiveSeries(
            from: date("start_date", fallback: dayFormatter.date(from: "1940-01-01")!),
            to: date("end_date", fallback: .now))
        return [
            "latitude": latitude,
            "longitude": longitude,
            "elevation": 113.0,
            "timezone": "Europe/Berlin",
            "daily": ["time": series.times, "temperature_2m_max": series.values] as [String: Any],
            "daily_units": ["time": "iso8601", "temperature_2m_max": "°C"],
        ]
    }

    static func climateTmaxJSON(for url: URL) -> [String: Any] {
        let since = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "since" }?.value ?? "1940-01-01"
        return [
            "latitude": latitude,
            "longitude": longitude,
            "elevation": 113.0,
            "utc_offset_seconds": 3600,
            "start": since,
            "temperature_2m_max": archiveSeries(from: dayFormatter.date(from: since) ?? .now, to: .now).values,
        ]
    }

    private static func archiveSeries(from start: Date, to end: Date) -> (times: [String], values: [Double]) {
        let calendar = Calendar(identifier: .gregorian)
        let firstYear = 1940
        let lastYear = calendar.component(.year, from: .now)

        var times: [String] = []
        var values: [Double] = []
        var day = start
        while day <= end {
            let year = calendar.component(.year, from: day)
            let dayOfYear = calendar.ordinality(of: .day, in: .year, for: day) ?? 1
            let seasonal = 9.5 + 13 * sin(2 * .pi * Double(dayOfYear - 109) / 365)
            let progress = Double(year - firstYear) / Double(max(lastYear - firstYear, 1))
            let trend = pow(progress, 2.0) * 2.6
            let jitter = (Double((year * 373 + dayOfYear * 7919) % 97) / 97.0 - 0.5) * 5.2
            times.append(dayFormatter.string(from: day))
            values.append(((seasonal + trend + jitter) * 10).rounded() / 10)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return (times, values)
    }

    static func ensembleJSON() -> [String: Any] {
        let dayStart = storyDayStart
        let dayCount = 16
        let memberCount = 30
        let tmax: [Double] = [16, 19, 22, 24, 26, 25, 21, 24, 27, 25, 23, 22, 24, 26, 27, 25]
        let tmin: [Double] = [13, 12, 13, 14, 15, 16, 14, 13, 15, 16, 14, 13, 14, 15, 16, 15]
        let precip: [Double] = [32, 9, 0.5, 0, 0, 0.3, 5, 0, 0, 1, 3, 6, 2, 0, 0, 4]
        let windMax: [Double] = [30, 22, 14, 10, 9, 12, 18, 11, 9, 13, 15, 17, 12, 10, 11, 14]

        var daily: [String: Any] = [
            "time": (0..<dayCount).map {
                dayFormatter.string(from: dayStart.addingTimeInterval(Double($0) * 86_400))
            }
        ]
        for member in 1...memberCount {
            let phase = Double(member) * 1.7
            let suffix = String(format: "member%02d", member)
            func offsets(_ scale: (Int) -> Double) -> [Double] {
                (0..<dayCount).map { day in sin(phase + Double(day) * 0.9) * scale(day) }
            }
            let spread = { (day: Int) in 0.7 + Double(day) * 0.38 }
            daily["temperature_2m_max_\(suffix)"] =
                zip(tmax, offsets(spread)).map { $0 + $1 }
            daily["temperature_2m_min_\(suffix)"] =
                zip(tmin, offsets { spread($0) * 0.8 }).map { $0 + $1 }
            let memberPrecip = zip(precip, offsets { 0.4 + Double($0) * 0.9 })
                .map { max(0, $0 * (1 + sin(phase) * 0.25) + $1) }
            daily["precipitation_sum_\(suffix)"] = memberPrecip
            daily["snowfall_sum_\(suffix)"] = Array(repeating: 0.0, count: dayCount)
            daily["weather_code_\(suffix)"] = memberPrecip.enumerated().map { day, mm -> Int in
                mm >= 5 ? 63 : mm >= 1 ? 61 : mm >= 0.2 ? 51 : [0, 2, 3][(member + day) % 3]
            }
            daily["cloud_cover_mean_\(suffix)"] = memberPrecip.enumerated().map { day, mm in
                min(100, 20 + Double((member + day) % 3) * 25 + mm * 12)
            }
            daily["wind_speed_10m_max_\(suffix)"] =
                zip(windMax, offsets { 1.2 + Double($0) * 0.35 }).map { max(4, $0 + $1) }
        }

        return [
            "latitude": latitude,
            "longitude": longitude,
            "utc_offset_seconds": TimeZone.current.secondsFromGMT(),
            "timezone": TimeZone.current.identifier,
            "timezone_abbreviation": TimeZone.current.abbreviation() ?? "CEST",
            "daily_units": [
                "time": "iso8601",
                "temperature_2m_min": "°C",
                "temperature_2m_max": "°C",
                "precipitation_sum": "mm",
                "snowfall_sum": "cm",
                "wind_speed_10m_max": "km/h",
                "weather_code": "wmo code",
                "cloud_cover_mean": "%",
            ],
            "daily": daily,
        ]
    }

    struct Place {
        let name: String
        let latitude: Double
        let longitude: Double
    }

    static var leipzig: Place {
        Place(name: override("screenshotPlace") ?? "Leipzig", latitude: latitude, longitude: longitude)
    }
    static let essen = Place(name: "Essen", latitude: 51.4556, longitude: 7.0116)

    static let gpsCoordinate = CLLocationCoordinate2D(latitude: 52.52, longitude: 13.405)

    static func savedPlaces(for scene: ScreenshotScene) -> [Place] {
        switch scene {
        case .places: [leipzig, essen]
        case .onboarding: []
        default: [leipzig]
        }
    }

    static func conditionsBatchJSON(for url: URL) -> [[String: Any]] {
        let slots = -2..<192
        func constant(_ value: Double) -> [Double] { Array(repeating: value, count: slots.count) }
        return queryCoordinates(url).map { coordinate in
            let pinned = pinnedConditions(at: coordinate)
            return [
                "latitude": coordinate.latitude,
                "longitude": coordinate.longitude,
                "utc_offset_seconds": TimeZone.current.secondsFromGMT(),
                "minutely_15": [
                    "time": slots.map { storyNow.timeIntervalSince1970 + Double($0) * 900 },
                    "temperature": constant(pinned.temperature),
                    "weathercode": constant(pinned.weathercode),
                    "cloudcover": constant(pinned.cloudcover),
                    "windspeed": constant(pinned.windspeed),
                    "wind_direction_10m": constant(245),
                    "precipitation": constant(pinned.precipitation / 4),
                    "is_day": constant(isDayNow),
                    "relativehumidity_2m": constant(pinned.humidity),
                    "pressure_msl": constant(pinned.pressure),
                ] as [String: Any],
            ] as [String: Any]
        }
    }

    private static func pinnedConditions(at coordinate: CLLocationCoordinate2D)
        -> (temperature: Double, weathercode: Double, cloudcover: Double, windspeed: Double,
            precipitation: Double, humidity: Double, pressure: Double)
    {
        if isNear(coordinate, place: essen) {
            return (16.8, 61, 95, 18, 1.2, 88, 1008)
        }
        if isNear(coordinate, place: leipzig) {
            return (21.4, 2, 40, 11, 0, 58, 1018)
        }
        return (19.8, 1, 25, 12, 0, 54, 1020)
    }

    static func geocodeSearchJSON() -> [String: Any] {
        let germany = localized(de: "Deutschland", en: "Germany", tr: "Almanya")
        let hits: [(String, Double, Double, String)] = [
            ("Leipzig", 51.33962, 12.37129, localized(de: "Sachsen", en: "Saxony", tr: "Saksonya")),
            ("Leverkusen", 51.0303, 6.98432, "Nordrhein-Westfalen"),
            ("Lemgo", 52.02786, 8.89915, "Nordrhein-Westfalen"),
            ("Lehrte", 52.37228, 9.97907, localized(de: "Niedersachsen", en: "Lower Saxony", tr: "Aşağı Saksonya")),
            ("Leinfelden-Echterdingen", 48.69406, 9.16809, "Baden-Württemberg"),
        ]
        return [
            "generationtime_ms": 0.4,
            "results": hits.indices.map { index in
                let hit = hits[index]
                return [
                    "id": 2_870_000 + index,
                    "name": hit.0,
                    "latitude": hit.1,
                    "longitude": hit.2,
                    "admin1": hit.3,
                    "country": germany,
                    "country_code": "DE",
                    "timezone": "Europe/Berlin",
                    "feature_code": "PPL",
                ] as [String: Any]
            },
        ]
    }

    private static func isNear(_ coordinate: CLLocationCoordinate2D, place: Place) -> Bool {
        abs(coordinate.latitude - place.latitude) < 0.05
            && abs(coordinate.longitude - place.longitude) < 0.05
    }

    private static func isNear(_ url: URL, place: Place) -> Bool {
        queryCoordinates(url).contains { isNear($0, place: place) }
    }

    private static func queryCoordinates(_ url: URL) -> [CLLocationCoordinate2D] {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func values(_ names: [String]) -> [Double] {
            for name in names {
                if let raw = query.first(where: { $0.name == name })?.value {
                    return raw.split(separator: ",").compactMap { Double($0) }
                }
            }
            return []
        }
        let latitudes = values(["latitude", "lat"])
        let longitudes = values(["longitude", "lon"])
        return zip(latitudes, longitudes).map {
            CLLocationCoordinate2D(latitude: $0, longitude: $1)
        }
    }

    #if !os(watchOS)
    static var stickerPlacements: [MemberCardStickerPlacement] {
        [
            MemberCardStickerPlacement(assetName: "sticker_sun", xRatio: 0.60, yRatio: 0.28, scale: 0.85, rotation: 0.16, zIndex: 1),
            MemberCardStickerPlacement(assetName: "sticker_umbrella", xRatio: 0.58, yRatio: 0.70, scale: 1.0, rotation: -0.2, zIndex: 2),
            MemberCardStickerPlacement(assetName: "sticker_oscar", xRatio: 0.82, yRatio: 0.30, scale: 1.1, rotation: -0.1, zIndex: 3),
            MemberCardStickerPlacement(assetName: "sticker_grumpy_cloud", xRatio: 0.82, yRatio: 0.70, scale: 0.85, rotation: 0.12, zIndex: 4),
        ]
    }
    #endif

    static func notificationTime(_ date: Date) -> String {
        let german = Locale.current.language.languageCode?.identifier == "de"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: german ? "de_DE" : "en_US")
        formatter.dateFormat = german ? "HH:mm" : "h:mm a"
        return german ? "\(formatter.string(from: date)) Uhr" : formatter.string(from: date)
    }

    static func lockScreenNotificationCopy() -> [(title: String, body: String)] {
        func clock(_ hour: Int, _ minute: Int) -> String {
            let date = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now)
            return notificationTime(date ?? .now)
        }
        let rainStart = clock(10, 5)
        let rainEnd = clock(11, 20)
        let alertEnd = clock(18, 0)
        return [
            (
                title: localized(de: "Warnung vor ergiebigem Dauerregen",
                          en: "Warning of persistent heavy rain",
                          tr: "ŞİDDETLİ YAĞIŞ UYARISI"),
                body: localized(
                    de: "Es tritt ergiebiger Dauerregen auf. Gültig bis \(alertEnd). (Leipzig)",
                    en: "Persistent heavy rain is occurring. Valid until \(alertEnd). (Leipzig)",
                    tr: "Şiddetli ve sürekli yağış bekleniyor. \(alertEnd) saatine kadar geçerli. (Leipzig)"
                )
            ),
            (
                title: localized(de: "Regen zieht auf", en: "Rain soon", tr: "Yağmur yaklaşıyor"),
                body: localized(
                    de: "Leichter Regen in Leipzig ab \(rainStart), voraussichtlich bis \(rainEnd).",
                    en: "Light Rain in Leipzig from \(rainStart), likely until \(rainEnd).",
                    tr: "Leipzig'de \(rainStart) itibarıyla hafif yağmur, tahminen \(rainEnd) saatine kadar."
                )
            ),
        ]
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

enum ScreenshotLockScreenNotifications {
    static let deliveryDelay: TimeInterval = 14

    @MainActor
    static func schedule() async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) == true
        else { return }
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
        for (index, copy) in ScreenshotFixtures.lockScreenNotificationCopy().enumerated() {
            let content = UNMutableNotificationContent()
            content.title = copy.title
            content.body = copy.body
            let request = UNNotificationRequest(
                identifier: "screenshot.lock.\(index)",
                content: content,
                trigger: UNTimeIntervalNotificationTrigger(
                    timeInterval: deliveryDelay + Double(index) * 2, repeats: false
                )
            )
            try? await center.add(request)
        }
    }
}
#endif