import CommonCrypto
import CryptoKit
import Foundation

struct ClubReward: Codable, Equatable {
    var tier: String?
    var styles: [String]?
    var years: Int?
    var titles: [String]?
    var redeemedAt: Date?
    var until: Date?

    func isExpired(at date: Date) -> Bool {
        until.map { date > $0 } ?? false
    }
}

struct ClubUnlocks: Equatable {
    var founder = false
    var styles: Set<String> = []
    var years: Int?
    var titles: [String] = []

    static let none = ClubUnlocks()

    init() {}

    init(_ rewards: [ClubReward], now: Date = .now) {
        for reward in rewards {
            founder = founder || reward.tier == "founder"
            styles.formUnion(reward.styles ?? [])
            if let years = reward.years {
                let since = reward.redeemedAt ?? now
                let elapsed = max(0, Calendar.current.dateComponents([.year], from: since, to: now).year ?? 0)
                self.years = max(self.years ?? 0, years + elapsed)
            }
            titles += (reward.titles ?? []).filter { !titles.contains($0) }
        }
    }
}

enum ClubCodes {
    enum Failure: Error { case unknown, alreadyRedeemed, expired }

    static let length = 12
    private static let salt = Array("oscar.club.v1".utf8)
    private static let rounds: UInt32 = 300_000

    private static let table: [String: String] = [
        "9e6ec409fcd1f8e8f4d163a02beaac33": "EXooWYqwXZSKw4E/fL/MvRpAP56/SqWoFTWfZUbRTdSK/whSSNbW+RFcPV2tRw==",
        "a74362085533af472911177c1926aced": "fGCMQBpauft+fCrVwS/Yys676BsT71FnApqcNMvJsjeQCwKAXYgB2N2aoRITIwZJeUmUDBl/dA==",
        "b262c50fc98ffbe577f0d92942b0d4c6": "JaP5okHg+UjqlbtRREUXJDDqVEw1YzbPjzz1PAf7TTVeNx+7/0mb",
        "26d3b41cfda35287af070fe2c9594cd1": "PDA5Zey8vHQf1/xr093KIEFpbaP/kdI158TNZPZEdOgc5JIozYEH",
        "ce40558cde4b5d32bde7368e06486497": "q4mvfuJ9L9NieyObIJ/iLfxPo2pOxhaW8QwvvkyMR3utxmDT+ZGj",
        "7bacf72bf5b3e836b0c87dfc61ad0aea": "twjq4e4v0e2UL4poqfeLluju8tVFP0IizhH1uxOg8npS/UmLjK98",
        "4f0b0d443589d9779220649421260f87": "gMnPrK94AK6H67CmiXj8ysc3Sz1RU3rLmNFVHyCjgtxuZ6wZZcvI",
        "75f529720cbbde9999bb93224bc42355": "7hyCEGIVHqTM9cqWcyP625OD5H8HwYRH7aAeaBdwdDHTQ3IAiQIi",
        "6cf23d6ba72661ab5b81c2454787c1c1": "tPsLReNE78dp39gpiucgHTOMurDbBtkSYOYZU3pmPsFQ6GjkXl+1",
        "c579ea33954cf534193fcce6a118d50e": "2s35mXvjgzVFadLwdEjL4mVHR7eZ9U/qxh9gBFSujtVNmKFo6CNiA50gNCC7TqLFEXom07fg2eePN3B8qe6lcolR0IRaNebsUljk",
        "053f46b18b23085ce78c137fd580c657": "k+yjfAGwask5uYU4FS/8T3zHtC6eH3oE9S/GUn8iy1R+fTzFawCqxmGMrhzmz9oPD70r7lX0H/ZlEzj8pmGnwomumGKeTYH3w3t56C7B+t74h9bZxs4VHuIZPL+7",
    ]

    static func normalized(_ input: String) -> String {
        String(input.uppercased().filter(\.isHexDigit).prefix(length))
    }

    static func key(for code: String) -> SymmetricKey {
        let password = Array(normalized(code).utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        _ = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2),
            password.map { Int8(bitPattern: $0) }, password.count,
            salt, salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds,
            &derived, derived.count
        )
        return SymmetricKey(data: derived)
    }

    static func identifier(for key: SymmetricKey) -> String {
        let digest = key.withUnsafeBytes { SHA256.hash(data: Data($0)) }
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    static func open(_ code: String, in table: [String: String] = table) throws -> (id: String, reward: ClubReward) {
        let key = key(for: code)
        let id = identifier(for: key)
        guard let sealed = table[id].flatMap({ Data(base64Encoded: $0) }),
              let box = try? AES.GCM.SealedBox(combined: sealed),
              let json = try? AES.GCM.open(box, using: key),
              let reward = try? JSONDecoder().decode(ClubReward.self, from: json)
        else { throw Failure.unknown }
        return (id, reward)
    }

    static func seal(_ reward: ClubReward, code: String) throws -> (id: String, box: String) {
        let key = key(for: code)
        let json = try JSONEncoder().encode(reward)
        let sealed = try AES.GCM.seal(json, using: key)
        return (identifier(for: key), sealed.combined?.base64EncodedString() ?? "")
    }
}

@MainActor
@Observable
final class ClubRewardStore {
    static let shared = ClubRewardStore()

    private(set) var redeemed: [String: ClubReward] = [:]
    private(set) var pioneerTrace: [Double] = []

    private static let key = "clubRewards"
    private static let traceKey = "clubPioneerTrace"
    @ObservationIgnored private let cloud = NSUbiquitousKeyValueStore.default

    var unlocks: ClubUnlocks {
        ClubUnlocks(redeemed.keys.sorted().compactMap { redeemed[$0] })
    }

    private init() {
        merge(AppGroup.defaults.data(forKey: Self.key))
        pioneerTrace = AppGroup.defaults.array(forKey: Self.traceKey) as? [Double] ?? []
        mergeCloud()
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: cloud,
            queue: .main
        ) { _ in
            Task { @MainActor in ClubRewardStore.shared.mergeCloud() }
        }
    }

    private func mergeCloud() {
        merge(cloud.data(forKey: Self.key))
        if pioneerTrace.isEmpty, let trace = cloud.array(forKey: Self.traceKey) as? [Double], !trace.isEmpty {
            pioneerTrace = trace
            AppGroup.defaults.set(trace, forKey: Self.traceKey)
        }
    }

    private func merge(_ data: Data?) {
        guard let data, let stored = try? JSONDecoder().decode([String: ClubReward].self, from: data) else { return }
        redeemed.merge(stored) { mine, _ in mine }
    }

    func redeem(_ code: String) async throws -> ClubReward {
        let result = try await Task.detached(priority: .userInitiated) { try ClubCodes.open(code) }.value
        mergeCloud()
        if redeemed[result.id] == nil, result.reward.isExpired(at: .now) { throw ClubCodes.Failure.expired }
        var reward = result.reward
        reward.redeemedAt = redeemed[result.id]?.redeemedAt ?? .now
        guard redeemed[result.id] != reward else { throw ClubCodes.Failure.alreadyRedeemed }
        redeemed[result.id] = reward
        guard let data = try? JSONEncoder().encode(redeemed) else { return reward }
        AppGroup.defaults.set(data, forKey: Self.key)
        cloud.set(data, forKey: Self.key)
        return reward
    }

    func capturePioneerTrace(times: [Double], pressure: [Double], now: Date = .now) {
        guard unlocks.styles.contains(MemberTier.pioneer.rawValue), pioneerTrace.isEmpty,
              let trace = Self.pioneerSamples(times: times, pressure: pressure, now: now) else { return }
        pioneerTrace = trace
        AppGroup.defaults.set(trace, forKey: Self.traceKey)
        cloud.set(trace, forKey: Self.traceKey)
    }

    nonisolated static func pioneerSamples(times: [Double], pressure: [Double], now: Date) -> [Double]? {
        let upcoming = zip(times, pressure).filter { $0.0 >= now.timeIntervalSince1970 }.map { $0.1 }
        guard upcoming.count >= 72 else { return nil }
        return upcoming.prefix(168).enumerated().filter { $0.offset % 3 == 0 }.map { $0.element }
    }
}
