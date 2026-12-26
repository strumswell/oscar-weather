import Foundation
import Testing
@testable import Oscar_

struct PlaceMergeTests {
    private func place(
        _ name: String,
        _ latitude: Double = 51.5085,
        _ longitude: Double = -0.1257,
        emoji: String? = nil,
        label: String? = nil
    ) -> SavedPlace {
        SavedPlace(name: name, latitude: latitude, longitude: longitude, emoji: emoji, customLabel: label)
    }

    private func exchange(_ a: inout PlacesJournal, _ b: inout PlacesJournal) {
        for _ in 0..<3 {
            for record in Array(a.records.values) where a.unsent.contains(record.key) {
                b.receive(record)
                a.confirmSent(record)
            }
            for record in Array(b.records.values) where b.unsent.contains(record.key) {
                a.receive(record)
                b.confirmSent(record)
            }
        }
    }

    @Test
    func mergingIgnoresOrderAndRepetition() {
        var versions = [
            PlaceRecord(adopting: place("London"), now: 10),
            PlaceRecord(adopting: place("Londres", emoji: "🎡"), now: 10),
            PlaceRecord(adopting: place("London", emoji: "🏠", label: "Zuhause"), now: 20),
            PlaceRecord(adopting: place("London", label: "Daheim"), now: 20),
        ]
        var deleted = versions[0]
        deleted.apply(.deleted(place("London")), now: 20)
        var cleared = versions[2]
        cleared.apply(.relabelled(place("London")), now: 30)
        var relabelled = versions[1]
        relabelled.apply(.relabelled(place("London", emoji: "🐻")), now: 30)
        versions += [deleted, cleared, relabelled]

        for a in versions {
            #expect(a.merged(with: a) == a)
            for b in versions {
                #expect(a.merged(with: b) == b.merged(with: a))
                #expect(a.merged(with: b).merged(with: b) == a.merged(with: b))
                for c in versions {
                    #expect(a.merged(with: b).merged(with: c) == a.merged(with: b.merged(with: c)))
                }
            }
        }
    }

    @Test
    func changesToDifferentPartsBothSurvive() {
        var phone = PlacesJournal()
        var pad = PlacesJournal()
        phone.adopt([place("Leipzig")], now: 1)
        pad.adopt([place("Leipzig")], now: 2)
        phone.record(.relabelled(place("Leipzig", label: "Büro")), now: 10)
        pad.record(.relabelled(place("Leipzig", emoji: "🏢")), now: 11)
        exchange(&phone, &pad)
        #expect(phone.livePlaces == [place("Leipzig", emoji: "🏢", label: "Büro")])
        #expect(phone.records == pad.records)
        #expect(phone.unsent.isEmpty && pad.unsent.isEmpty)
    }

    @Test
    func firstSyncKeepsEveryPlaceAndNeverReplacesNewerLabels() {
        var phone = PlacesJournal()
        phone.adopt([place("London", emoji: "🎡"), place("Rom", 41.89, 12.51)], now: 100)
        phone.record(.relabelled(place("London", emoji: "🎡", label: "Arbeit")), now: 110)
        phone.record(.deleted(place("Rom", 41.89, 12.51)), now: 120)

        var pad = PlacesJournal()
        pad.adopt([place("London", emoji: "🏠", label: "Zuhause"), place("Rom", 41.89, 12.51)], now: 200)
        exchange(&phone, &pad)

        #expect(phone.records == pad.records)
        let london = phone.livePlaces.first { $0.name == "London" }
        #expect(london?.customLabel == "Arbeit")
        #expect(london?.emoji == "🎡")
        #expect(phone.livePlaces.contains { $0.name == "Rom" })

        phone.record(.deleted(place("Rom", 41.89, 12.51)), now: 300)
        exchange(&phone, &pad)
        #expect(!pad.livePlaces.contains { $0.name == "Rom" })
    }

    @Test
    func deletingAddingAndRenamingFollowTheNewestChange() {
        var phone = PlacesJournal()
        var pad = PlacesJournal()
        phone.adopt([place("Essen", emoji: "🎭")], now: 1)
        exchange(&phone, &pad)

        phone.record(.deleted(place("Essen")), now: 10)
        exchange(&phone, &pad)
        #expect(pad.livePlaces.isEmpty)
        #expect(pad.isDeleted(place("Essen").key))

        pad.record(.added(place("Essen")), now: 20)
        exchange(&phone, &pad)
        #expect(phone.livePlaces == [place("Essen")])

        phone.record(.deleted(place("Essen")), now: 30)
        pad.record(.relabelled(place("Essen", label: "Oma")), now: 40)
        exchange(&phone, &pad)
        #expect(phone.livePlaces == [place("Essen", label: "Oma")])
        #expect(phone.records == pad.records)
    }

    @Test
    func aSlowClockStillWinsAfterSeeingTheOtherChange() {
        var phone = PlacesJournal()
        var pad = PlacesJournal()
        phone.adopt([place("Essen")], now: 1_000_000)
        exchange(&phone, &pad)
        pad.record(.deleted(place("Essen")), now: 5)
        exchange(&phone, &pad)
        #expect(phone.livePlaces.isEmpty)
    }

    @Test
    func onlyTheExactVersionCountsAsSent() throws {
        var journal = PlacesJournal()
        journal.adopt([place("Essen")], now: 1)
        let key = place("Essen").key
        let sent = try #require(journal.records[key])
        journal.record(.relabelled(place("Essen", label: "Oma")), now: 2)
        journal.confirmSent(sent)
        #expect(journal.unsent == [key])
        journal.confirmSent(try #require(journal.records[key]))
        #expect(journal.unsent.isEmpty)
    }

    @Test
    func payloadKeepsExactCoordinatesAndRejectsWhatItCannotRead() throws {
        let record = PlaceRecord(adopting: place("Zürich", 47.36667123456789, 8.55, emoji: "🏔️"), now: 7)
        let payload = try record.payload()
        #expect(PlaceRecord(payload: payload) == record)
        #expect(PlaceRecord(payload: Data("{}".utf8)) == nil)
        let newer = String(decoding: payload, as: UTF8.self).replacingOccurrences(of: "\"version\":1", with: "\"version\":2")
        #expect(PlaceRecord(payload: Data(newer.utf8)) == nil)
        let invalid = PlaceRecord(adopting: place("X", 95, 0), now: 1)
        #expect(PlaceRecord(payload: try invalid.payload()) == nil)
    }

    @Test
    func deletionsStayWithTheAccountTheyWereMadeIn() {
        var journal = PlacesJournal()
        journal.adopt([place("Essen"), place("Berlin", 52.52)], now: 1)
        journal.record(.deleted(place("Berlin", 52.52)), now: 5)
        journal.accountID = "A"
        journal.forgetCloud()
        #expect(journal.accountID == "A")
        journal.leaveAccount()
        #expect(journal.accountID == nil)
        #expect(journal.livePlaces == [place("Essen")])
        #expect(!journal.isDeleted(place("Berlin", 52.52).key))
        #expect(journal.unsent == [place("Essen").key])
    }

    @Test
    func devicesAgreeOnTheWinnerWhenOneTextStartsWithTheOther() throws {
        func stored(_ text: String) -> String { NSString(characters: Array(text.utf16), length: text.utf16.count) as String }
        for (short, long) in [("東京", "東京都"), ("❤️", "❤️‍🔥")] {
            let mine = PlaceRecord(adopting: place(stored(short), emoji: stored(short)), now: 1)
            let theirs = PlaceRecord(adopting: place(stored(long), emoji: stored(long)), now: 1)
            let onMyDevice = mine.merged(with: try #require(PlaceRecord(payload: theirs.payload())))
            let onTheirDevice = theirs.merged(with: try #require(PlaceRecord(payload: mine.payload())))
            #expect(onMyDevice == onTheirDevice)
        }
    }

    @Test
    func joiningAnAccountCountsAsAddingThePlacesNow() {
        var phone = PlacesJournal()
        phone.adopt([place("Essen")], now: 1)
        var deletedInTheCloud = PlaceRecord(adopting: place("Essen"), now: 2)
        deletedInTheCloud.apply(.deleted(place("Essen")), now: 5)
        phone.joinAccount("B", now: 10)
        phone.receive(deletedInTheCloud)
        #expect(phone.livePlaces == [place("Essen")])

        phone.joinAccount("B", now: 20)
        deletedInTheCloud.apply(.deleted(place("Essen")), now: 15)
        phone.receive(deletedInTheCloud)
        #expect(phone.livePlaces.isEmpty)
    }

    @Test
    func negativeZeroIsTheSamePlace() {
        #expect(place("Null", -0.0, -0.00002).key == place("Null", 0, 0.00002).key)
    }

    @Test
    func aNewDeviceGetsThePlacesInTheSameOrder() {
        let places = [place("Zuhause", 51.4), place("Arbeit", 51.5), place("Sydney", -33.87), place("Kiel", 54.3)]
        var journal = PlacesJournal()
        journal.adopt(places, now: 1)
        #expect(journal.livePlaces == places)
    }

    @Test
    func anEmptyPlaceStoreDeletesNothing() {
        var journal = PlacesJournal()
        journal.adopt([place("Essen")], now: 1)
        journal.adopt([], now: 2)
        #expect(journal.livePlaces == [place("Essen")])
    }

    @Test
    func anUnreadableJournalIsNotAnEmptyOne() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try PlacesJournal().save(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        #expect(throws: (any Error).self) { try PlacesJournal.load(from: url) }
    }

    @Test
    func invalidCoordinatesNeverEnterTheJournal() {
        var journal = PlacesJournal()
        journal.adopt([place("X", .nan, 0)], now: 1)
        journal.record(.added(place("Y", 0, .infinity)), now: 1)
        #expect(journal.records.isEmpty)
    }

    @Test
    func journalSurvivesSavingAndStartsOverWhenBroken() throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try PlacesJournal.load(from: url) == PlacesJournal())
        var journal = PlacesJournal()
        journal.adopt([place("Essen", 51.45657, 7.01228, emoji: "🎭")], now: 1)
        journal.engineState = Data([1, 2, 3])
        try journal.save(to: url)
        #expect(try PlacesJournal.load(from: url) == journal)
        try Data("broken".utf8).write(to: url)
        #expect(try PlacesJournal.load(from: url) == PlacesJournal())
    }
}
