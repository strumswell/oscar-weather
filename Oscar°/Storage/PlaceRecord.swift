// One saved place as it travels between devices, and the rules for merging two versions of it.

import Foundation

struct Stamped<Value: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    var value: Value
    var time: Int64
}

struct PlaceRecord: Codable, Equatable, Sendable {
    static let unknownTime: Int64 = 0

    var name: String
    var latitude: Double
    var longitude: Double
    var exists: Stamped<Bool>
    var emoji: Stamped<String>?
    var customLabel: Stamped<String>?

    init(adopting place: SavedPlace, now: Int64) {
        name = place.name
        latitude = place.latitude
        longitude = place.longitude
        exists = Stamped(value: true, time: now)
        emoji = place.emoji.map { Stamped(value: $0, time: Self.unknownTime) }
        customLabel = place.customLabel.map { Stamped(value: $0, time: Self.unknownTime) }
    }

    var key: String { SavedPlace.key(latitude: latitude, longitude: longitude) }

    var place: SavedPlace {
        SavedPlace(
            name: name,
            latitude: latitude,
            longitude: longitude,
            emoji: emoji?.value,
            customLabel: customLabel?.value
        )
    }

    mutating func apply(_ edit: PlaceEdit, now: Int64) {
        let latest = max(exists.time, emoji?.time ?? 0, customLabel?.time ?? 0)
        let time = max(now, latest + 1)
        switch edit {
        case .added:
            exists = Stamped(value: true, time: time)
            if emoji != nil { emoji = Stamped(value: "", time: time) }
            if customLabel != nil { customLabel = Stamped(value: "", time: time) }
        case .relabelled(let place):
            exists = Stamped(value: true, time: time)
            if place.emoji ?? "" != emoji?.value ?? "" {
                emoji = Stamped(value: place.emoji ?? "", time: time)
            }
            if place.customLabel ?? "" != customLabel?.value ?? "" {
                customLabel = Stamped(value: place.customLabel ?? "", time: time)
            }
        case .deleted:
            exists = Stamped(value: false, time: time)
        }
    }

    func merged(with other: PlaceRecord) -> PlaceRecord {
        let isFirst = name == other.name
            ? (latitude, longitude) < (other.latitude, other.longitude)
            : name.bytesPrecede(other.name)
        var result = isFirst ? self : other
        result.exists = Self.newest(exists, other.exists) { $0 || $1 }
        result.emoji = Self.newest(emoji, other.emoji)
        result.customLabel = Self.newest(customLabel, other.customLabel)
        return result
    }

    private static func newest(_ a: Stamped<String>?, _ b: Stamped<String>?) -> Stamped<String>? {
        guard let a, let b else { return a ?? b }
        return newest(a, b) {
            if $0.isEmpty || $1.isEmpty { return $0 + $1 }
            return $0.bytesPrecede($1) ? $0 : $1
        }
    }

    private static func newest<Value>(
        _ a: Stamped<Value>,
        _ b: Stamped<Value>,
        onTie: (Value, Value) -> Value
    ) -> Stamped<Value> {
        if a.time != b.time { return a.time > b.time ? a : b }
        return Stamped(value: onTie(a.value, b.value), time: a.time)
    }
}

extension PlaceRecord {
    private struct Payload: Codable {
        static let currentVersion = 1
        let version: Int
        let place: PlaceRecord
    }

    init?(payload: Data) {
        guard let decoded = try? JSONDecoder().decode(Payload.self, from: payload),
              decoded.version == Payload.currentVersion,
              decoded.place.place.hasValidCoordinate else { return nil }
        self = decoded.place
    }

    func payload() throws -> Data {
        try JSONEncoder().encode(Payload(version: Payload.currentVersion, place: self))
    }
}

private extension String {
    func bytesPrecede(_ other: String) -> Bool {
        utf8.lexicographicallyPrecedes(other.utf8)
    }
}
