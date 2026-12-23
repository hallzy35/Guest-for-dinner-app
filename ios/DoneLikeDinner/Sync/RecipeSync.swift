import CloudKit
import DinnerKit
import os

/// Keeps the family recipe book in step with CloudKit's public database.
///
/// - Reading needs no iCloud account; adding or changing a recipe does.
/// - CloudKit's `_creator` role means only a recipe's author can change it. The app hides editing for
///   everyone else, and if a change slips through anyway, the server refuses it and the app takes it back.
/// - Recipes are never hard-deleted. The author archives them, so every device sees the removal on its next
///   refresh (a query can't see deletions) and other people's past dinners still show the dish's name.
@MainActor
final class RecipeSync {
    private let log = Logger(subsystem: "DoneLikeDinner", category: "RecipeSync")
    private let container: CKContainer
    private var database: CKDatabase { container.publicCloudDatabase }
    private weak var store: DinnerStore?
    private var pushTask: Task<Void, Never>?
    private var refreshing = false

    init(container: CKContainer, store: DinnerStore) {
        self.container = container
        self.store = store
    }

    /// Who this person is in iCloud, so their own recipes are recognised as theirs.
    func identifyUser() async {
        guard let store else { return }
        do {
            let id = try await container.userRecordID()
            if store.profile.userRecordName != id.recordName {
                store.profile.userRecordName = id.recordName
                store.profile.save()
            }
        } catch {
            log.info("no iCloud user yet: \(error.localizedDescription)")
        }
    }

    /// Fetches recipes changed since the last fetch (all of them the first time). Returns whether it finished,
    /// so callers know they're looking at the latest copies.
    @discardableResult
    func refresh() async -> Bool {
        guard let store, !refreshing else { return false }
        refreshing = true
        defer { refreshing = false }
        let started = Date()
        // A minute of overlap covers clock differences between this device and the server.
        let since = store.recipeFetchCursor?.addingTimeInterval(-60)
        let predicate = since.map { NSPredicate(format: "modificationDate > %@", $0 as NSDate) } ?? NSPredicate(value: true)
        let query = CKQuery(recordType: CloudSchema.recipeType, predicate: predicate)
        query.sortDescriptors = [NSSortDescriptor(key: "modificationDate", ascending: true)]
        do {
            var fetched: [Recipe] = []
            var (results, cursor) = try await database.records(matching: query, resultsLimit: CKQueryOperation.maximumResults)
            while true {
                for (_, result) in results {
                    if case .success(let record) = result { fetched.append(Recipe(record: record, me: store.profile.userRecordName)) }
                }
                guard let next = cursor else { break }
                (results, cursor) = try await database.records(continuingMatchFrom: next, resultsLimit: CKQueryOperation.maximumResults)
            }
            store.applyRemote(recipes: fetched, fetchedAt: started)
            return true
        } catch let error as CKError where error.code == .unknownItem {
            // No recipe has ever been saved, so the record type doesn't exist yet in this environment.
            store.applyRemote(recipes: [], fetchedAt: started)
            return true
        } catch {
            log.error("recipe refresh failed: \(error.localizedDescription)")
            store.sync.lastError = PrivateSync.describe(error)
            return false
        }
    }

    /// Sends local changes a moment later, so a burst of edits goes up as one save.
    func pushSoon() {
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await self?.push()
        }
    }

    func push() async {
        guard let store, !store.pendingRecipes.isEmpty else { return }
        let recipes = store.pendingRecipes.compactMap(store.recipe)
        for chunk in stride(from: 0, to: recipes.count, by: 200).map({ Array(recipes[$0..<min($0 + 200, recipes.count)]) }) {
            let records = chunk.map { recipe -> CKRecord in
                let r = CKRecord(recordType: CloudSchema.recipeType, recordID: CKRecord.ID(recordName: recipe.id))
                recipe.write(to: r)
                return r
            }
            do {
                // .allKeys writes every field without needing the server's change tag: the newest save wins.
                let (saved, _) = try await database.modifyRecords(saving: records, deleting: [], savePolicy: .allKeys, atomically: false)
                for (id, result) in saved {
                    switch result {
                    case .success(let record):
                        store.recipeConfirmed(Recipe(record: record, me: store.profile.userRecordName))
                    case .failure(let error as CKError) where error.code == .permissionFailure:
                        log.error("not allowed to change \(id.recordName)")
                        store.recipeRejected(id.recordName)
                        store.toast = "Only the person who added a recipe can change it."
                    case .failure(let error):
                        log.error("recipe save failed: \(error.localizedDescription)")
                        store.sync.lastError = PrivateSync.describe(error)
                    }
                }
            } catch {
                log.error("recipe push failed: \(error.localizedDescription)")
                store.sync.lastError = PrivateSync.describe(error)
                return
            }
        }
    }
}
