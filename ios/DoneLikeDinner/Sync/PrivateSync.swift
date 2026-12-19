import CloudKit
import DinnerKit
import os

/// Syncs this person's guests and dinners with their private iCloud database, using Apple's CKSyncEngine.
/// The engine batches, retries, listens for pushes and handles account changes; this class turns records
/// into the app's models and back, and settles conflicts the same way the web app's merge does:
/// the more recent edit wins.
@MainActor
final class PrivateSync {
    private let log = Logger(subsystem: "DoneLikeDinner", category: "PrivateSync")
    private weak var store: DinnerStore?
    private var engine: CKSyncEngine!
    private var meta: Meta

    private struct Meta: Codable {
        var engineState: CKSyncEngine.State.Serialization?
        /// The server's system fields (change tag etc.) per record, so later saves update rather than conflict.
        var systemFields: [String: Data] = [:]
    }

    private static var metaURL: URL { AppConfig.sharedFolder.appendingPathComponent("private-sync.json") }

    init(container: CKContainer, store: DinnerStore) {
        self.store = store
        meta = (try? Data(contentsOf: Self.metaURL)).flatMap { try? JSONDecoder().decode(Meta.self, from: $0) } ?? Meta()
        let firstRun = meta.engineState == nil
        let config = CKSyncEngine.Configuration(database: container.privateCloudDatabase, stateSerialization: meta.engineState, delegate: self)
        engine = CKSyncEngine(config)
        if firstRun {
            // New install, or the first time with iCloud: make our zone and upload anything already here (an import, say).
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudSchema.zoneID))])
            enqueueAll(store)
        }
    }

    // MARK: called by the store

    func saved(_ kind: DinnerStore.PrivateKind, _ id: String) {
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(CloudSchema.recordID(kind, id))])
    }

    func deleted(_ kind: DinnerStore.PrivateKind, _ id: String) {
        let rid = CloudSchema.recordID(kind, id)
        meta.systemFields[rid.recordName] = nil
        engine.state.add(pendingRecordZoneChanges: [.deleteRecord(rid)])
    }

    /// Pull to refresh, or coming back to the app.
    func syncNow() async {
        store?.sync.isSyncing = true
        defer { store?.sync.isSyncing = false }
        do {
            try await engine.fetchChanges()
            try await engine.sendChanges()
            store?.sync.lastSynced = Date()
            store?.sync.lastError = nil
        } catch {
            log.error("sync failed: \(error.localizedDescription)")
            store?.sync.lastError = Self.describe(error)
        }
    }

    private func enqueueAll(_ store: DinnerStore) {
        let changes = store.allPrivateRecordIDs.map { CKSyncEngine.PendingRecordZoneChange.saveRecord(CloudSchema.recordID($0.0, $0.1)) }
        if !changes.isEmpty { engine.state.add(pendingRecordZoneChanges: changes) }
    }

    private func saveMeta() {
        guard let data = try? JSONEncoder().encode(meta) else { return }
        try? data.write(to: Self.metaURL, options: [.atomic])
    }

    private func record(for id: CKRecord.ID) -> CKRecord? {
        guard let store, let (kind, localID) = CloudSchema.parse(id) else { return nil }
        let saved = meta.systemFields[id.recordName]
        switch kind {
        case .guest:
            guard let g = store.guest(localID) else { return nil }
            let r = CKRecord.restoring(saved, type: CloudSchema.guestType, id: id)
            g.write(to: r)
            return r
        case .event:
            guard let e = store.event(localID) else { return nil }
            let r = CKRecord.restoring(saved, type: CloudSchema.eventType, id: id)
            e.write(to: r)
            return r
        }
    }

    private func apply(_ record: CKRecord) {
        guard let store else { return }
        meta.systemFields[record.recordID.recordName] = record.systemFieldsData
        switch record.recordType {
        case CloudSchema.guestType:
            if let g = Guest(record: record), (store.guest(g.id)?.updatedAt ?? "") <= (g.updatedAt ?? "") { store.applyRemote(guest: g) }
        case CloudSchema.eventType:
            if let e = DinnerEvent(record: record), (store.event(e.id)?.updatedAt ?? "") <= (e.updatedAt ?? "") { store.applyRemote(event: e) }
        default:
            break
        }
    }

    static func describe(_ error: Error) -> String {
        guard let ck = error as? CKError else { return "Couldn’t sync: \(error.localizedDescription)" }
        switch ck.code {
        case .networkUnavailable, .networkFailure: return "Offline. Changes will sync when you’re back online."
        case .quotaExceeded: return "Your iCloud storage is full, so new changes aren’t syncing."
        case .notAuthenticated: return "Sign in to iCloud to sync."
        default: return "Couldn’t sync just now. It’ll try again shortly."
        }
    }
}

extension PrivateSync: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            meta.engineState = update.stateSerialization
            saveMeta()

        case .accountChange(let change):
            switch change.changeType {
            case .signIn:
                store?.sync.account = .available
                syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudSchema.zoneID))])
                if let store { enqueueAll(store) }
            case .signOut, .switchAccounts:
                // Keep what's on this device (it's the family's own iPad), but forget the old account's change tags.
                meta.systemFields = [:]
                saveMeta()
                store?.sync.account = .noAccount
            @unknown default:
                break
            }

        case .fetchedDatabaseChanges(let changes):
            for deletion in changes.deletions where deletion.zoneID == CloudSchema.zoneID {
                // The zone was removed (e.g. "Delete data from iCloud" in Settings). Recreate it from this device's copy.
                meta.systemFields = [:]
                syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudSchema.zoneID))])
                if let store { enqueueAll(store) }
            }
            saveMeta()

        case .fetchedRecordZoneChanges(let changes):
            for modification in changes.modifications { apply(modification.record) }
            for deletion in changes.deletions {
                meta.systemFields[deletion.recordID.recordName] = nil
                guard let (kind, id) = CloudSchema.parse(deletion.recordID) else { continue }
                kind == .guest ? store?.applyRemoteDelete(guest: id) : store?.applyRemoteDelete(event: id)
            }
            saveMeta()
            store?.sync.lastSynced = Date()

        case .sentRecordZoneChanges(let sent):
            for record in sent.savedRecords { meta.systemFields[record.recordID.recordName] = record.systemFieldsData }
            var retry: [CKSyncEngine.PendingRecordZoneChange] = []
            var needsZone = false
            for failure in sent.failedRecordSaves {
                let id = failure.record.recordID
                switch failure.error.code {
                case .serverRecordChanged:
                    guard let server = failure.error.serverRecord else { continue }
                    let local = failure.record["updatedAt"] as? String ?? ""
                    let remote = server["updatedAt"] as? String ?? ""
                    meta.systemFields[id.recordName] = server.systemFieldsData
                    if remote >= local { apply(server) } else { retry.append(.saveRecord(id)) }
                case .zoneNotFound:
                    needsZone = true
                    meta.systemFields[id.recordName] = nil
                    retry.append(.saveRecord(id))
                case .unknownItem:
                    meta.systemFields[id.recordName] = nil
                    retry.append(.saveRecord(id))
                case .quotaExceeded:
                    store?.sync.lastError = Self.describe(failure.error)
                default:
                    log.error("save failed for \(id.recordName): \(failure.error.localizedDescription)")
                }
            }
            if needsZone { syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudSchema.zoneID))]) }
            if !retry.isEmpty { syncEngine.state.add(pendingRecordZoneChanges: retry) }
            saveMeta()
            if sent.failedRecordSaves.isEmpty { store?.sync.lastSynced = Date() }

        case .sentDatabaseChanges, .willFetchChanges, .willFetchRecordZoneChanges, .didFetchRecordZoneChanges,
             .didFetchChanges, .willSendChanges, .didSendChanges:
            break

        @unknown default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        var records: [CKRecord.ID: CKRecord] = [:]
        for change in changes {
            guard case .saveRecord(let id) = change else { continue }
            if let record = record(for: id) { records[id] = record } else { syncEngine.state.remove(pendingRecordZoneChanges: [change]) }
        }
        let prepared = records
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { prepared[$0] }
    }
}
