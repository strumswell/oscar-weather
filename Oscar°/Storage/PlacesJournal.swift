// The device's own copy of every place record, with what iCloud still has to receive.

import Foundation

struct PlacesJournal: Codable, Equatable {
    private(set) var records: [String: PlaceRecord] = [:]
    private(set) var unsent: Set<String> = []
    var systemFields: [String: Data] = [:]
    var engineState: Data?
    var accountID: String?
    var lastSync: Date?

    var livePlaces: [SavedPlace] {
        records.values
            .filter(\.exists.value)
            .sorted { ($0.exists.time, $0.key) < ($1.exists.time, $1.key) }
            .map(\.place)
    }

    func isDeleted(_ key: String) -> Bool {
        records[key]?.exists.value == false
    }

    mutating func adopt(_ places: [SavedPlace], now: Int64) {
        for (index, place) in places.enumerated() where place.hasValidCoordinate && records[place.key] == nil {
            records[place.key] = PlaceRecord(adopting: place, now: now + Int64(index))
            unsent.insert(place.key)
        }
    }

    mutating func record(_ edit: PlaceEdit, now: Int64) {
        let place = edit.place
        guard place.hasValidCoordinate else { return }
        var record = records[place.key] ?? PlaceRecord(adopting: place, now: now)
        record.apply(edit, now: now)
        records[place.key] = record
        unsent.insert(place.key)
    }

    mutating func receive(_ incoming: PlaceRecord) {
        let key = incoming.key
        let merged = records[key]?.merged(with: incoming) ?? incoming
        records[key] = merged
        if merged == incoming {
            unsent.remove(key)
        } else {
            unsent.insert(key)
        }
    }

    mutating func confirmSent(_ sent: PlaceRecord) {
        if records[sent.key] == sent { unsent.remove(sent.key) }
    }

    mutating func skipSending(_ key: String) {
        unsent.remove(key)
    }

    mutating func joinAccount(_ id: String, now: Int64) {
        if accountID == nil {
            for (index, place) in livePlaces.enumerated() {
                records[place.key]?.exists.time = now + Int64(index)
            }
            unsent = Set(records.keys)
        }
        accountID = id
    }

    mutating func leaveAccount() {
        accountID = nil
        records = records.filter(\.value.exists.value)
        unsent.formIntersection(records.keys)
    }

    mutating func forgetCloud() {
        unsent = Set(records.keys)
        systemFields = [:]
        engineState = nil
        lastSync = nil
    }
}

extension PlacesJournal {
    static func load(from url: URL) throws -> PlacesJournal {
        guard FileManager.default.fileExists(atPath: url.path) else { return PlacesJournal() }
        let data = try Data(contentsOf: url)
        return (try? JSONDecoder().decode(PlacesJournal.self, from: data)) ?? PlacesJournal()
    }

    func save(to url: URL) throws {
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
