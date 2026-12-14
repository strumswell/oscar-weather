import Foundation
import Testing
@testable import Oscar_

struct SyntheticRadarTests {
    @Test
    func fastGridMatchesPerPixelSampling() {
        for minutes in [0.0, 45, 120] {
            let slow = SyntheticRadar.valueGrid(minutes: minutes) { lat, lon, t in
                let v = SyntheticRadar.intensity(lat: lat, lon: lon, minutes: t)
                return v >= 0.02 ? UInt8(1 + min(219, v * 219)) : 0
            }
            #expect(SyntheticRadar.radarGrid(minutes: minutes) == slow)
        }
    }

    @Test
    func liveActivityStateDecodesWithAndWithoutPrecipKind() throws {
        let base = #"{"phase":"raining","endIsOpen":false,"peakMmPerHour":2,"observedAt":0,"timeline":[]"#
        func decode(_ extra: String) throws -> RainRadarActivityAttributes.ContentState {
            try JSONDecoder().decode(RainRadarActivityAttributes.ContentState.self, from: Data((base + extra + "}").utf8))
        }
        #expect(try decode("").precipKind == nil)
        #expect(try decode(#","precipKind":"snow""#).precipKind == "snow")
        #expect(try decode(#","precipKind":"hail""#).precipKind == "hail")
    }

    @Test
    func snowGateUsesColdestGroundInView() {
        let field = RadarGridPayload(indices: [UInt8](repeating: 100, count: 8), width: 4, height: 2)
        var ground = [UInt8](repeating: 0, count: 8)
        ground[3] = 50
        let relief = RadarGridPayload(indices: ground, width: 4, height: 2)
        let radar = OscarRadarBounds(north: 50, south: 40, west: 0, east: 40)
        func possible(_ view: OscarRadarBounds?, threshold: Double = 3.25, fields: [RadarGridPayload]? = nil) -> Bool {
            OscarRadarState.snowPossible(fields: fields ?? [field], relief: relief, view: view, radar: radar,
                                         fieldScale: 0.1, fieldOffset: -4, lapse: 0.0065 * 20, threshold: threshold)
        }
        #expect(possible(nil))
        #expect(possible(OscarRadarBounds(north: 49, south: 48, west: 31, east: 32)))
        #expect(!possible(OscarRadarBounds(north: 49, south: 41, west: 1, east: 25)))
        #expect(!possible(OscarRadarBounds(north: 60, south: 55, west: 0, east: 40)))
        #expect(!possible(OscarRadarBounds(north: 49, south: 41, west: 1, east: 25), threshold: 5.9))
        #expect(possible(OscarRadarBounds(north: 49, south: 41, west: 1, east: 25), threshold: 6.01))
        #expect(possible(OscarRadarBounds(north: 49, south: 41, west: 1, east: 25),
                         fields: [RadarGridPayload(indices: [0], width: 1, height: 1)]))
    }
}

struct TimelineScrubberAxisTests {
    private func axisLabels(_ times: [TimeInterval]) throws -> [String] {
        let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = berlin
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = berlin
        formatter.dateFormat = "EEE HH:mm"
        return TimelineScrubber.axisMarks(times: times, trackWidth: 300, calendar: calendar) { date, isDay in
            (text: formatter.string(from: date) + (isDay ? " day" : ""), width: isDay ? 16 : 38)
        }
        .map { $0.text }
    }

    @Test
    func evenRadarTimelineKeepsHalfHourTicks() throws {
        let first = try Date("2026-12-10T18:25:00Z", strategy: .iso8601).timeIntervalSince1970
        let times = (0..<25).map { first + TimeInterval($0) * 300 }
        #expect(try axisLabels(times) == ["Thu 19:30", "Thu 20:00", "Thu 20:30", "Thu 21:00"])
    }

    @Test
    func ecmwfTimelineLabelsDaysAndNoon() throws {
        let first = try Date("2026-12-10T12:00:00Z", strategy: .iso8601).timeIntervalSince1970
        let hourly = (0...36).map { first + TimeInterval($0) * 3600 }
        let fourHourly = (1...12).map { first + 36 * 3600 + TimeInterval($0) * 4 * 3600 }
        let times = hourly + fourHourly
        #expect(times.count == 49)
        #expect(try axisLabels(times) == ["Fri 00:00 day", "Fri 12:00", "Sat 00:00 day", "Sun 00:00 day", "Mon 00:00 day"])
    }
}

struct RadarFrameSelectionTests {
    private func frames(start: String, count: Int, observed: Int?) throws -> [RadarFrameInfo] {
        let first = try Date(start, strategy: .iso8601)
        let formatter = ISO8601DateFormatter()
        let items = (0..<count).map { index in
            let stamp = formatter.string(from: first.addingTimeInterval(Double(index) * 300))
            let flag = observed.map { #","is_forecast":\#(index >= $0)"# } ?? ""
            return #"{"key":"k\#(index)","timestamp":"\#(stamp)"\#(flag)}"#
        }
        let json = #"{"bounds":{"north":1,"south":0,"west":0,"east":1},"frames":["# + items.joined(separator: ",") + "]}"
        return try JSONDecoder().decode(RadarFramesResponse.self, from: Data(json.utf8)).frames
    }

    @Test
    func liveIsTheLastObservedFrame() throws {
        let europe = try frames(start: "2026-12-14T13:45:00Z", count: 25, observed: 7)
        let now = try Date("2026-12-14T14:38:00Z", strategy: .iso8601)
        let kept = recentRadarFrames(europe, now: now)
        #expect(kept.first?.key == "k1")
        #expect(kept.count == 24)
        #expect(liveFrameIndex(kept, now: now).map { kept[$0].key } == "k6")
    }

    @Test
    func stalledIngestFallsBackToTheClock() throws {
        let europe = try frames(start: "2026-12-14T13:45:00Z", count: 25, observed: 7)
        let now = try Date("2026-12-14T15:30:00Z", strategy: .iso8601)
        let kept = recentRadarFrames(europe, now: now)
        #expect(kept.first?.key == "k16")
        #expect(liveFrameIndex(kept, now: now).map { kept[$0].key } == "k21")
    }

    @Test
    func withoutFlagsLiveFallsBackToTheClock() throws {
        let old = try frames(start: "2020-01-01T12:00:00Z", count: 4, observed: nil)
        #expect(recentRadarFrames(old).isEmpty)
        #expect(liveFrameIndex(old) == 3)
        #expect(liveFrameIndex([]) == nil)
    }

    @Test
    func radarSourceIsPickedPerPlace() {
        #expect(RadarRegion.bestSource(latitude: 52.52, longitude: 13.40) == .germany)
        #expect(RadarRegion.bestSource(latitude: 47.27, longitude: 10.18) == .germany)
        #expect(RadarRegion.bestSource(latitude: 48.85, longitude: 2.35) == .europe)
        #expect(RadarRegion.bestSource(latitude: 48.21, longitude: 16.37) == .europe)
        let berlin = [52.52, 13.40]
        #expect(RadarRegion.isNewPlace(nil, latitude: 52.52, longitude: 13.40))
        #expect(!RadarRegion.isNewPlace(berlin, latitude: 52.56, longitude: 13.34))
        #expect(RadarRegion.isNewPlace(berlin, latitude: 48.85, longitude: 2.35))
    }
}
