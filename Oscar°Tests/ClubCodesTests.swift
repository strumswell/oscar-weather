import Foundation
import Testing
@testable import Oscar_

struct ClubCodesTests {
    @Test func sealedRewardOpensOnlyWithItsCode() throws {
        let reward = ClubReward(tier: "founder", years: 3, titles: ["Wetterfrosch"])
        let sealed = try ClubCodes.seal(reward, code: "1a2b-3c4d-5e6f")
        let table = [sealed.id: sealed.box]
        #expect(try ClubCodes.open("1A2B3C4D5E6F", in: table).reward == reward)
        #expect(throws: ClubCodes.Failure.self) { try ClubCodes.open("1A2B3C4D5E60", in: table) }
    }

    @Test func untilDecodesAndExpiresAfterCutoff() throws {
        let reward = try JSONDecoder().decode(ClubReward.self, from: Data(#"{"styles":["seasonOne"],"until":838814400}"#.utf8))
        let cutoff = try Date("2027-08-01T12:00:00Z", strategy: .iso8601)
        #expect(reward.styles == ["seasonOne"])
        #expect(reward.until == cutoff)
        #expect(!reward.isExpired(at: cutoff.addingTimeInterval(-1)))
        #expect(reward.isExpired(at: cutoff.addingTimeInterval(1)))
        #expect(ClubUnlocks([reward], now: cutoff.addingTimeInterval(86_400)).styles == ["seasonOne"])
        #expect(!ClubReward(styles: ["seasonOne"]).isExpired(at: .distantFuture))
    }

    @Test func sealedRewardKeepsUntil() throws {
        let reward = ClubReward(styles: ["seasonOne"], titles: ["Erstausgabe"], until: Date(timeIntervalSinceReferenceDate: 838_814_400))
        let sealed = try ClubCodes.seal(reward, code: "1a2b-3c4d-5e6f")
        let opened = try ClubCodes.open("1A2B3C4D5E6F", in: [sealed.id: sealed.box]).reward
        #expect(opened.until == reward.until)
        #expect(opened == reward)
    }

    @Test func seasonSamplesTakeTheComingWeekEveryThirdHour() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let times = (-5..<200).map { now.timeIntervalSince1970 + Double($0) * 3600 }
        let pressure = times.indices.map { Double($0) }
        let week = ClubRewardStore.seasonSamples(times: times, pressure: pressure, now: now)
        #expect(week?.count == 56)
        #expect(week?.first == 5)
        #expect(week?[1] == 8)
        #expect(week?.last == 170)
        #expect(ClubRewardStore.seasonSamples(times: Array(times.prefix(76)), pressure: pressure, now: now) == nil)
        #expect(ClubRewardStore.seasonSamples(times: Array(times.prefix(77)), pressure: pressure, now: now)?.count == 24)
    }

    @Test func unlocksMerge() {
        let unlocks = ClubUnlocks([
            ClubReward(years: 2),
            ClubReward(tier: "founder", years: 5, titles: ["A"])
        ])
        #expect(unlocks.founder)
        #expect(unlocks.years == 5)
        var stats = UsageStats()
        stats.firstLaunch = .now
        let status = MemberStatus(stats: stats, isSupporter: false, chosenTitle: "A", unlocks: unlocks)
        #expect(status.tier == .founder)
        #expect(status.years == 5)
        #expect(status.title == "A")

        let redeemed = Date.now.addingTimeInterval(-2.1 * 365 * 86_400)
        #expect(ClubUnlocks([ClubReward(years: 3, redeemedAt: redeemed)]).years == 5)

        stats.firstLaunch = .now.addingTimeInterval(-7.2 * 365 * 86_400)
        #expect(MemberStatus(stats: stats, isSupporter: false, chosenTitle: nil, unlocks: unlocks).years == 7)
    }
}
