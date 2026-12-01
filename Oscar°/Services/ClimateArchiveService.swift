//
//  ClimateArchiveService.swift
//  Oscar°
//
//  Persisted, unlimited cache of a location's raw daily-high history plus the in-process rate
//  limiter that protects the (very expensive) cold archive fetch. A cold location pulls ~85 years
//  of daily data in one request; thereafter we only ever fetch the missing recent days and merge
//  them in. The home-screen widget only reads the cache, it never fetches.
//

import Foundation
import OSLog

actor ClimateArchiveStore {
    static let shared = ClimateArchiveStore()

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Oscar",
        category: "Climate"
    )

    private struct CacheEntry: Codable {
        var time: [String]
        var tmax: [Double?]
        var lastFetchDay: String
        var elevation: Double?
    }

    private struct CellRef: Codable {
        let latitude: Double
        let longitude: Double
        let elevation: Double
        let timezone: String
    }

    private let earliestDate = "1940-01-01"
    private let fileManager = FileManager.default
    private let cacheDirectory: URL
    private var memory: [String: CacheEntry] = [:]

    func dropMemory() {
        memory.removeAll()
    }

    private var fullCallTimestamps: [Date] = []
    private let maxFullCallsPerMinute = 2
    private let window: TimeInterval = 60

    private static let sandboxDirectory = (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory)
        .appendingPathComponent("ClimateArchiveCache", isDirectory: true)

    private static let sharedDirectory = FileManager.default
        .containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier)?
        .appendingPathComponent("Library/Caches/ClimateArchiveCache", isDirectory: true)

    private init() {
        cacheDirectory = Self.sharedDirectory ?? Self.sandboxDirectory
        if let sharedDirectory = Self.sharedDirectory, !Bundle.main.bundlePath.hasSuffix(".appex") {
            Self.migrate(from: Self.sandboxDirectory, to: sharedDirectory)
        }
    }

    private static func migrate(from old: URL, to new: URL) {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: old.path) else { return }
        if !fileManager.fileExists(atPath: new.path) {
            try? fileManager.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? fileManager.moveItem(at: old, to: new)) != nil { return }
            try? fileManager.createDirectory(at: new, withIntermediateDirectories: true)
        }
        guard let files = try? fileManager.contentsOfDirectory(at: old, includingPropertiesForKeys: nil) else { return }
        var allMoved = true
        for file in files {
            let target = new.appendingPathComponent(file.lastPathComponent)
            if fileManager.fileExists(atPath: target.path) { continue }
            if (try? fileManager.moveItem(at: file, to: target)) == nil
                && (try? fileManager.copyItem(at: file, to: target)) == nil {
                allMoved = false
            }
        }
        if allMoved {
            try? fileManager.removeItem(at: old)
        }
    }

    static func cachedSummary(
        latitude: Double,
        longitude: Double,
        today: Date,
        todayHigh: Double?
    ) -> ClimateSummary? {
        guard let directory = sharedDirectory else { return nil }
        let placeKey = locationKey(latitude: latitude, longitude: longitude)
        if let entry = read(CacheEntry.self, placeKey, in: directory) {
            return makeSummary(entry, cell: nil, today: today, todayHigh: todayHigh)
        }
        guard let cell = read(CellRef.self, refKey(placeKey), in: directory),
              let entry = read(CacheEntry.self, cellKey(cell), in: directory)
        else { return nil }
        return makeSummary(entry, cell: cell, today: today, todayHigh: todayHigh)
    }

    func summary(
        latitude: Double,
        longitude: Double,
        today: Date,
        todayHigh: Double?,
        onWaiting: @Sendable () -> Void
    ) async throws -> ClimateSummary? {
        let placeKey = Self.locationKey(latitude: latitude, longitude: longitude)
        var cell: CellRef?
        if loadEntry(key: placeKey) == nil {
            cell = try await cellRef(placeKey: placeKey, latitude: latitude, longitude: longitude)
        }
        let key = cell.map(Self.cellKey) ?? placeKey
        let todayStr = Self.dayString(today)
        var entry = loadEntry(key: key)

        if entry?.lastFetchDay != todayStr {
            if var existing = entry {
                let lastDay = existing.time.last ?? earliestDate
                let refreshStart = Self.dayString(
                    Calendar.current.date(byAdding: .day, value: -90, to: today) ?? today)
                let start = min(lastDay, refreshStart)
                do {
                    let fetched = try await fetch(
                        latitude: latitude, longitude: longitude, cell: cell, start: start, end: todayStr)
                    merge(into: &existing, time: fetched.time, tmax: fetched.tmax)
                    existing.lastFetchDay = todayStr
                    save(entry: existing, key: key)
                    entry = existing
                } catch {
                    Self.logger.error(
                        "Climate delta fetch failed: \(error.localizedDescription, privacy: .public)")
                }
            } else {
                try await acquireFullCallSlot(onWaiting: onWaiting)
                let fetched = try await fetch(
                    latitude: latitude, longitude: longitude, cell: cell, start: earliestDate, end: todayStr)
                var fresh = CacheEntry(
                    time: fetched.time, tmax: fetched.tmax, lastFetchDay: todayStr, elevation: fetched.elevation)
                trimTrailingNils(&fresh)
                save(entry: fresh, key: key)
                entry = fresh
            }
        }

        guard let entry else { return nil }
        return Self.makeSummary(entry, cell: cell, today: today, todayHigh: todayHigh)
    }

    private static func makeSummary(
        _ entry: CacheEntry, cell: CellRef?, today: Date, todayHigh: Double?
    ) -> ClimateSummary? {
        guard !entry.time.isEmpty else { return nil }
        var tmax = entry.tmax
        if let cell, let cellElevation = entry.elevation {
            let shift = (cellElevation - cell.elevation) * 0.0065
            tmax = tmax.map { value in value.map { (($0 + shift) * 10).rounded() / 10 } }
        }
        return ClimateSummary.make(
            time: entry.time, tmax: tmax, referenceDate: today, todayOverride: todayHigh)
    }

    // MARK: - Networking

    private func fetch(
        latitude: Double, longitude: Double, cell: CellRef?, start: String, end: String
    ) async throws -> (time: [String], tmax: [Double?], elevation: Double?) {
        let payload = try await APIClient.shared.getArchive(
            latitude: cell?.latitude ?? latitude,
            longitude: cell?.longitude ?? longitude,
            startDate: start,
            endDate: end,
            timezone: cell?.timezone ?? "auto",
            elevation: cell == nil ? nil : "nan"
        )
        return (payload.daily?.time ?? [], payload.daily?.temperature_2m_max ?? [], payload.elevation)
    }

    private func cellRef(placeKey: String, latitude: Double, longitude: Double) async throws -> CellRef {
        let key = Self.refKey(placeKey)
        if let cell = Self.read(CellRef.self, key, in: cacheDirectory) { return cell }
        let payload = try await APIClient.shared.getArchive(
            latitude: latitude, longitude: longitude, startDate: earliestDate, endDate: earliestDate)
        guard let cellLatitude = payload.latitude,
              let cellLongitude = payload.longitude,
              let elevation = payload.elevation,
              let timezone = payload.timezone
        else { throw URLError(.cannotParseResponse) }
        let cell = CellRef(latitude: cellLatitude, longitude: cellLongitude, elevation: elevation, timezone: timezone)
        write(cell, key: key)
        return cell
    }

    // MARK: - Rate limiting

    private func acquireFullCallSlot(onWaiting: @Sendable () -> Void) async throws {
        var notified = false
        while true {
            let now = Date()
            fullCallTimestamps.removeAll { now.timeIntervalSince($0) >= window }
            if fullCallTimestamps.count < maxFullCallsPerMinute {
                fullCallTimestamps.append(now)
                return
            }
            if !notified {
                onWaiting()
                notified = true
            }
            let oldest = fullCallTimestamps.min() ?? now
            let wait = max(window - now.timeIntervalSince(oldest) + 0.05, 0.1)
            try await Task.sleep(for: .seconds(wait))
        }
    }

    // MARK: - Merge helpers

    private func merge(into entry: inout CacheEntry, time: [String], tmax: [Double?]) {
        guard !time.isEmpty else { return }
        var map: [String: Double?] = [:]
        for (i, day) in entry.time.enumerated() where i < entry.tmax.count {
            map.updateValue(entry.tmax[i], forKey: day)
        }
        for (i, day) in time.enumerated() where i < tmax.count {
            if let incoming = tmax[i] {
                map.updateValue(incoming, forKey: day)
            } else if map.index(forKey: day) == nil {
                map.updateValue(nil, forKey: day)
            }
        }
        let sortedDays = map.keys.sorted()
        entry.time = sortedDays
        entry.tmax = sortedDays.map { map[$0] ?? nil }
        trimTrailingNils(&entry)
    }

    private func trimTrailingNils(_ entry: inout CacheEntry) {
        while let last = entry.tmax.last, last == nil {
            entry.tmax.removeLast()
            if !entry.time.isEmpty { entry.time.removeLast() }
        }
    }

    // MARK: - Persistence (unlimited, no TTL)

    private func loadEntry(key: String) -> CacheEntry? {
        if let cached = memory[key] { return cached }
        guard let entry = Self.read(CacheEntry.self, key, in: cacheDirectory) else { return nil }
        memory[key] = entry
        return entry
    }

    private func save(entry: CacheEntry, key: String) {
        memory[key] = entry
        write(entry, key: key)
    }

    private func write<T: Encodable>(_ value: T, key: String) {
        try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        do {
            try JSONEncoder().encode(value).write(to: Self.fileURL(key, in: cacheDirectory), options: .atomic)
        } catch {
            Self.logger.error(
                "Climate cache write failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func read<T: Decodable>(_ type: T.Type, _ key: String, in directory: URL) -> T? {
        guard let data = try? Data(contentsOf: fileURL(key, in: directory)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func fileURL(_ key: String, in directory: URL) -> URL {
        directory.appendingPathComponent("\(key.sha256Hex).json")
    }

    static func locationKey(latitude: Double, longitude: Double) -> String {
        String(format: "%.2f,%.2f", latitude, longitude)
    }

    private static func refKey(_ placeKey: String) -> String {
        "era5-ref|" + placeKey
    }

    private static func cellKey(_ cell: CellRef) -> String {
        "era5|" + locationKey(latitude: cell.latitude, longitude: cell.longitude) + "|" + cell.timezone
    }

    private static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
