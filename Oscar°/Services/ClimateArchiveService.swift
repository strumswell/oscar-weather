// Persisted daily-high history cache, filled from oscar-server with the hosted archive as fallback.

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
        var utcOffsetSeconds: Int?
    }

    private struct CellRef: Codable {
        let latitude: Double
        let longitude: Double
        let elevation: Double
        let timezone: String
    }

    private struct Request {
        let placeKey: String
        let query: Operations.getClimateTmax.Input.Query
        let timezone: String
        let today: String
        let recent: String
    }

    typealias Proxy = @Sendable (Operations.getClimateTmax.Input.Query) async throws
        -> Components.Schemas.ClimateTmaxResponse
    typealias Hosted = @Sendable (
        _ latitude: Double, _ longitude: Double, _ startDate: String, _ endDate: String,
        _ timezone: String, _ elevation: String?
    ) async throws -> Components.Schemas.ArchiveResponse

    private let earliestDate = "1940-01-01"
    private let busyPatience: TimeInterval = 120
    private let fileManager = FileManager.default
    private let cacheDirectory: URL
    private let proxy: Proxy
    private let hosted: Hosted
    private let clock: @Sendable () -> Date
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private var memory: [String: CacheEntry] = [:]
    private var refreshes: [String: Task<Void, Never>] = [:]

    func dropMemory() {
        memory.removeAll()
    }

    func waitForRefresh() async {
        for task in refreshes.values {
            await task.value
        }
    }

    private var fullCallTimestamps: [Date] = []
    private let maxFullCallsPerMinute = 2
    private let window: TimeInterval = 60

    private static let sandboxDirectory = (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory)
        .appendingPathComponent("ClimateArchiveCache", isDirectory: true)

    static let sharedDirectory = FileManager.default
        .containerURL(forSecurityApplicationGroupIdentifier: AppGroup.identifier)?
        .appendingPathComponent("Library/Caches/ClimateArchiveCache", isDirectory: true)

    init(
        directory: URL? = nil,
        proxy: @escaping Proxy = { try await APIClient.shared.getClimateTmax($0) },
        hosted: @escaping Hosted = {
            try await APIClient.shared.getArchive(
                latitude: $0, longitude: $1, startDate: $2, endDate: $3, timezone: $4, elevation: $5)
        },
        clock: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) {
        cacheDirectory = directory ?? Self.sharedDirectory ?? Self.sandboxDirectory
        self.proxy = proxy
        self.hosted = hosted
        self.clock = clock
        self.sleep = sleep
        if directory == nil, let sharedDirectory = Self.sharedDirectory, !Bundle.main.bundlePath.hasSuffix(".appex") {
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
        todayHigh: Double?,
        in directory: URL? = ClimateArchiveStore.sharedDirectory
    ) -> ClimateSummary? {
        guard let directory else { return nil }
        let placeKey = locationKey(latitude: latitude, longitude: longitude)
        guard let cell = read(CellRef.self, refKey(placeKey), in: directory),
              let entry = read(CacheEntry.self, cellKey(cell), in: directory)
        else { return nil }
        return makeSummary(entry, cell: cell, today: today, todayHigh: todayHigh)
    }

    func summary(
        latitude: Double,
        longitude: Double,
        elevation: Double?,
        timezone: String?,
        utcOffsetSeconds: Int?,
        today: Date,
        todayHigh: Double?,
        onWaiting: @Sendable () -> Void
    ) async throws -> ClimateSummary? {
        let request = Request(
            placeKey: Self.locationKey(latitude: latitude, longitude: longitude),
            query: .init(
                latitude: latitude, longitude: longitude,
                utc_offset_seconds: utcOffsetSeconds ?? TimeZone.current.secondsFromGMT(for: today),
                elevation: elevation),
            timezone: timezone ?? TimeZone.current.identifier,
            today: Self.dayString(today),
            recent: Self.dayString(Calendar.current.date(byAdding: .day, value: -90, to: today) ?? today))
        let refKey = Self.refKey(request.placeKey)

        if let cell = Self.read(CellRef.self, refKey, in: cacheDirectory),
           let entry = loadEntry(key: Self.cellKey(cell)) {
            startRefresh(entry, cell: cell, request: request)
            return Self.makeSummary(entry, cell: cell, today: today, todayHigh: todayHigh)
        }

        let (cell, entry) = try await lookUp(request, onWaiting: onWaiting)
        return Self.makeSummary(entry, cell: cell, today: today, todayHigh: todayHigh)
    }

    private static func makeSummary(
        _ entry: CacheEntry, cell: CellRef, today: Date, todayHigh: Double?
    ) -> ClimateSummary? {
        guard !entry.time.isEmpty else { return nil }
        var tmax = entry.tmax
        if let cellElevation = entry.elevation {
            let shift = (cellElevation - cell.elevation) * 0.0065
            tmax = tmax.map { value in value.map { (($0 + shift) * 10).rounded() / 10 } }
        }
        return ClimateSummary.make(
            time: entry.time, tmax: tmax, referenceDate: today, todayOverride: todayHigh,
            timeZone: TimeZone(identifier: cell.timezone) ?? .current)
    }

    private func startRefresh(_ entry: CacheEntry, cell: CellRef, request: Request) {
        let key = Self.cellKey(cell)
        guard entry.lastFetchDay != request.today, refreshes[key] == nil else { return }
        refreshes[key] = Task {
            if await refresh(entry, cell: cell, request: request) == nil {
                try? fileManager.removeItem(at: Self.fileURL(Self.refKey(request.placeKey), in: cacheDirectory))
            }
            refreshes[key] = nil
        }
    }

    private func refresh(
        _ entry: CacheEntry, cell: CellRef, request: Request,
        probe: Components.Schemas.ClimateTmaxResponse? = nil
    ) async -> CacheEntry? {
        guard entry.lastFetchDay != request.today else { return entry }
        var entry = entry
        var query = request.query
        query.utc_offset_seconds = entry.utcOffsetSeconds ?? query.utc_offset_seconds
        query.since = min(entry.time.last ?? earliestDate, request.recent)
        do {
            let response: Components.Schemas.ClimateTmaxResponse
            if let probe, query.since == request.recent {
                response = probe
            } else {
                response = try await proxy(query)
            }
            guard Self.locationKey(latitude: response.latitude, longitude: response.longitude)
                == Self.locationKey(latitude: cell.latitude, longitude: cell.longitude)
            else { return nil }
            let tmax = response.temperature_2m_max
            let time = try Self.days(from: response.start, count: tmax.count)
            merge(into: &entry, time: time, tmax: tmax)
            entry.lastFetchDay = request.today
            save(entry: entry, key: Self.cellKey(cell))
        } catch {
            Self.logger.error(
                "Climate delta fetch failed: \(error.localizedDescription, privacy: .public)")
        }
        return entry
    }

    private func lookUp(
        _ request: Request, onWaiting: @Sendable () -> Void
    ) async throws -> (CellRef, CacheEntry) {
        let deadline = clock().addingTimeInterval(busyPatience)
        var query = request.query
        query.since = request.recent
        var notified = false
        while true {
            do {
                let response = try await proxy(query)
                let cell = CellRef(
                    latitude: response.latitude, longitude: response.longitude,
                    elevation: query.elevation ?? response.elevation, timezone: request.timezone)
                let key = Self.cellKey(cell)
                let offset = response.utc_offset_seconds ?? query.utc_offset_seconds
                if query.since == nil {
                    let tmax = response.temperature_2m_max
                    let time = try Self.days(from: response.start, count: tmax.count)
                    var fresh = CacheEntry(
                        time: time, tmax: tmax, lastFetchDay: request.today, elevation: response.elevation,
                        utcOffsetSeconds: offset)
                    trimTrailingNils(&fresh)
                    guard !fresh.time.isEmpty else { throw ClimateProxyError.down }
                    save(entry: fresh, key: key)
                    write(cell, key: Self.refKey(request.placeKey))
                    return (cell, fresh)
                }
                if let existing = loadEntry(key: key) {
                    write(cell, key: Self.refKey(request.placeKey))
                    let sameOffset = existing.utcOffsetSeconds == nil || existing.utcOffsetSeconds == offset
                    let refreshed = await refresh(
                        existing, cell: cell, request: request, probe: sameOffset ? response : nil)
                    return (cell, refreshed ?? existing)
                }
                query.since = nil
            } catch let error as ClimateProxyError {
                try Task.checkCancellation()
                switch error {
                case .busy(let retryAfter) where clock() < deadline:
                    if !notified {
                        onWaiting()
                        notified = true
                    }
                    try await sleep(retryAfter)
                case .busy, .down:
                    return try await hostedEntry(request, onWaiting: onWaiting)
                case .offline:
                    throw error
                }
            }
        }
    }

    private func hostedEntry(
        _ request: Request, onWaiting: @Sendable () -> Void
    ) async throws -> (CellRef, CacheEntry) {
        let cell = try await hostedCellRef(request)
        let key = Self.cellKey(cell)
        if let existing = loadEntry(key: key) { return (cell, existing) }
        try await acquireFullCallSlot(onWaiting: onWaiting)
        let payload = try await hosted(
            cell.latitude, cell.longitude, earliestDate, request.today, cell.timezone, "nan")
        var fresh = CacheEntry(
            time: payload.daily?.time ?? [], tmax: payload.daily?.temperature_2m_max ?? [],
            lastFetchDay: request.today, elevation: payload.elevation)
        trimTrailingNils(&fresh)
        save(entry: fresh, key: key)
        return (cell, fresh)
    }

    private func hostedCellRef(_ request: Request) async throws -> CellRef {
        let key = Self.refKey(request.placeKey)
        if let cell = Self.read(CellRef.self, key, in: cacheDirectory) { return cell }
        let payload = try await hosted(
            request.query.latitude, request.query.longitude, earliestDate, earliestDate, "auto", nil)
        guard let cellLatitude = payload.latitude,
              let cellLongitude = payload.longitude,
              let elevation = payload.elevation,
              let timezone = payload.timezone
        else { throw URLError(.cannotParseResponse) }
        let cell = CellRef(latitude: cellLatitude, longitude: cellLongitude, elevation: elevation, timezone: timezone)
        write(cell, key: key)
        return cell
    }

    private func acquireFullCallSlot(onWaiting: @Sendable () -> Void) async throws {
        var notified = false
        while true {
            let now = clock()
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
            try await sleep(wait)
        }
    }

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

    private static func dayFormatter(_ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    private static func dayString(_ date: Date) -> String {
        dayFormatter(.current).string(from: date)
    }

    private static func days(from start: String, count: Int) throws -> [String] {
        let formatter = dayFormatter(.gmt)
        guard let first = formatter.date(from: start) else { throw ClimateProxyError.down }
        return (0..<count).map { formatter.string(from: first.addingTimeInterval(Double($0) * 86_400)) }
    }
}
