// Keeps the saved places the same on all devices of one Apple Account, through the user's private iCloud database.

import CloudKit
import CryptoKit
import Foundation
import Observation
import OSLog
import UIKit

@MainActor
@Observable
final class PlacesSync {
    static let shared = PlacesSync()

    enum Problem {
        case signedOut
        case storageFull
    }

    private(set) var isEnabled = UserDefaults.standard.object(forKey: PlacesSync.enabledKey) as? Bool ?? true
    private(set) var stoppedItself = UserDefaults.standard.bool(forKey: PlacesSync.stoppedItselfKey)
    private(set) var problem: Problem?
    private var journal = PlacesJournal()
    private var isAccountAvailable = false
    private var noticeSeen = UserDefaults.standard.bool(forKey: PlacesSync.noticeSeenKey)

    var lastSync: Date? { journal.lastSync }
    var showsNotice: Bool { isEnabled && isAccountAvailable && !noticeSeen }

    @ObservationIgnored private var engine: CKSyncEngine?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private let container = CKContainer(identifier: "iCloud.cloud.bolte.Oscar")

    private static let enabledKey = "placesSyncEnabled"
    private static let stoppedItselfKey = "placesSyncStoppedItself"
    private static let noticeSeenKey = "placesSyncNoticeSeen"
    private static let payloadField = "payload"
    private static let journalURL = URL.applicationSupportDirectory.appending(path: "places-sync.json")
    private static let recordType = "Place"
    private static let zoneID = CKRecordZone.ID(zoneName: "Places")
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Oscar", category: "PlacesSync")

    private init() {}

    func start() {
        guard !started, !ScreenshotMode.active, PersistenceController.shared.isLoaded else { return }
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            journal = try PlacesJournal.load(from: Self.journalURL)
        } catch {
            Self.logger.error("Journal unreadable: \(error.localizedDescription, privacy: .public)")
            return
        }
        started = true
        journal.adopt(CityService.shared.cities.map(\.saved), now: Self.now)
        saveJournal()
        CityService.shared.onEdit = { [weak self] in self?.record($0) }
        updatePlaces()
        if isEnabled { startEngine() }
    }

    func refresh() async {
        start()
        guard started, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        updatePlaces()
        guard let engine else { return }
        let status = try? await container.accountStatus()
        isAccountAvailable = status == .available
        if status == .noAccount || status == .restricted {
            problem = .signedOut
        } else if problem == .signedOut {
            problem = nil
        }
        guard isAccountAvailable else { return }
        if !UIApplication.shared.isRegisteredForRemoteNotifications {
            UIApplication.shared.registerForRemoteNotifications()
        }
        sendUnsent()
        do {
            try await engine.fetchChanges()
            try await engine.sendChanges()
            noteSync()
        } catch {
            Self.logger.error("Refresh failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func setEnabled(_ enabled: Bool, byUser: Bool = true) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled
        stoppedItself = !byUser
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        UserDefaults.standard.set(stoppedItself, forKey: Self.stoppedItselfKey)
        if enabled {
            journal.forgetCloud()
            if started {
                saveJournal()
                startEngine()
            }
            Task { await refresh() }
        } else {
            let stopped = engine
            engine = nil
            problem = nil
            Task { await stopped?.cancelOperations() }
        }
    }

    func dismissNotice() {
        noticeSeen = true
        UserDefaults.standard.set(true, forKey: Self.noticeSeenKey)
    }

    private func record(_ edit: PlaceEdit) {
        journal.record(edit, now: Self.now)
        saveJournal()
        sendUnsent()
    }

    private func updatePlaces() {
        CityService.shared.apply(journal.livePlaces, keepsOwnOrder: true) { city in
            isEnabled
                && journal.isDeleted(city.saved.key)
                && !city.isDefault
                && !NotificationSettingsManager.shared.isNotificationPlace(city)
        }
    }

    private func startEngine() {
        guard engine == nil else { return }
        let state = journal.engineState.flatMap {
            try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0)
        }
        let engine = CKSyncEngine(CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: state,
            delegate: self
        ))
        self.engine = engine
        if state == nil { createZone() }
        sendUnsent()
    }

    private func createZone() {
        engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
    }

    private func sendUnsent() {
        guard let engine, !journal.unsent.isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: journal.unsent.map { .saveRecord(Self.recordID(for: $0)) })
    }

    private func noteSync() {
        guard engine != nil, journal.unsent.isEmpty else { return }
        journal.lastSync = .now
        saveJournal()
    }

    private func saveJournal() {
        do {
            try journal.save(to: Self.journalURL)
        } catch {
            Self.logger.error("Journal save failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static var now: Int64 { Int64(Date.now.timeIntervalSince1970 * 1000) }
}

extension PlacesSync: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard syncEngine === engine else { return }
        switch event {
        case .stateUpdate(let update):
            journal.engineState = try? JSONEncoder().encode(update.stateSerialization)
            saveJournal()
        case .accountChange(let change):
            accountChanged(change.changeType)
        case .fetchedDatabaseChanges(let changes):
            if changes.deletions.contains(where: { $0.zoneID == Self.zoneID }) { setEnabled(false, byUser: false) }
        case .fetchedRecordZoneChanges(let changes):
            receive(changes.modifications.map(\.record))
        case .sentDatabaseChanges(let sent):
            if !sent.savedZones.isEmpty { sendUnsent() }
            if sent.failedZoneSaves.contains(where: { $0.error.code == .quotaExceeded }) { problem = .storageFull }
        case .sentRecordZoneChanges(let sent):
            confirm(sent.savedRecords)
            handle(sent.failedRecordSaves)
        case .didFetchRecordZoneChanges(let fetch):
            if fetch.error == nil { noteSync() }
        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard syncEngine === engine else { return nil }
        let records = Dictionary(
            uniqueKeysWithValues: journal.unsent.compactMap(outgoingRecord).map { ($0.recordID, $0) }
        )
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        let sendable = pending.filter { change in
            guard case .saveRecord(let id) = change else { return false }
            return records[id] != nil
        }
        syncEngine.state.remove(pendingRecordZoneChanges: pending.filter { !sendable.contains($0) })
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: sendable) { records[$0] }
    }

    private func accountChanged(_ change: CKSyncEngine.Event.AccountChange.ChangeType) {
        switch change {
        case .signIn(let user):
            if let known = journal.accountID, known != user.recordName {
                leaveAccount()
                return
            }
            journal.joinAccount(user.recordName, now: Self.now)
            saveJournal()
            problem = nil
            if journal.systemFields.isEmpty { createZone() }
            sendUnsent()
        case .signOut:
            problem = .signedOut
        case .switchAccounts:
            leaveAccount()
        @unknown default:
            break
        }
    }

    private func leaveAccount() {
        journal.leaveAccount()
        saveJournal()
        setEnabled(false, byUser: false)
    }

    private func receive(_ records: [CKRecord]) {
        for record in records {
            guard let place = Self.place(in: record) else {
                Self.logger.error("Skipped an unreadable place record")
                continue
            }
            journal.systemFields[place.key] = Self.systemFields(of: record)
            journal.receive(place)
        }
        saveJournal()
        updatePlaces()
        sendUnsent()
    }

    private func confirm(_ records: [CKRecord]) {
        guard records.contains(where: { Self.place(in: $0) != nil }) else { return }
        for record in records {
            guard let place = Self.place(in: record) else { continue }
            journal.systemFields[place.key] = Self.systemFields(of: record)
            journal.confirmSent(place)
        }
        saveJournal()
        problem = nil
        noteSync()
        sendUnsent()
    }

    private func handle(_ failures: [CKSyncEngine.Event.SentRecordZoneChanges.FailedRecordSave]) {
        guard !failures.isEmpty else { return }
        var conflicts: [CKRecord] = []
        var shouldRetry = false
        for failure in failures {
            guard let key = Self.place(in: failure.record)?.key else { continue }
            switch failure.error.code {
            case .serverRecordChanged:
                if let server = failure.error.serverRecord, Self.place(in: server) != nil {
                    conflicts.append(server)
                } else {
                    journal.skipSending(key)
                }
            case .userDeletedZone:
                setEnabled(false, byUser: false)
                return
            case .zoneNotFound:
                let wasReset = failure.error.userInfo[CKErrorUserDidResetEncryptedDataKey] != nil
                guard journal.systemFields.isEmpty, !wasReset else {
                    setEnabled(false, byUser: false)
                    return
                }
                createZone()
            case .unknownItem:
                journal.systemFields[key] = nil
                shouldRetry = true
            case .quotaExceeded:
                problem = .storageFull
            default:
                Self.logger.error("Place not saved: \(failure.error.localizedDescription, privacy: .public)")
            }
        }
        saveJournal()
        if !conflicts.isEmpty {
            receive(conflicts)
        } else if shouldRetry {
            sendUnsent()
        }
    }

    private func outgoingRecord(for key: String) -> CKRecord? {
        guard let payload = try? journal.records[key]?.payload() else { return nil }
        let record = journal.systemFields[key].flatMap(Self.record(fromSystemFields:))
            ?? CKRecord(recordType: Self.recordType, recordID: Self.recordID(for: key))
        record.encryptedValues[Self.payloadField] = payload
        return record
    }

    private static func place(in record: CKRecord) -> PlaceRecord? {
        guard record.recordType == recordType,
              let payload = record.encryptedValues[payloadField] as? Data,
              let place = PlaceRecord(payload: payload),
              record.recordID == recordID(for: place.key) else { return nil }
        return place
    }

    private static func recordID(for key: String) -> CKRecord.ID {
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return CKRecord.ID(recordName: hash, zoneID: zoneID)
    }

    private static func systemFields(of record: CKRecord) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        return archiver.encodedData
    }

    private static func record(fromSystemFields data: Data) -> CKRecord? {
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        unarchiver.requiresSecureCoding = true
        return CKRecord(coder: unarchiver)
    }
}
