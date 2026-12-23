import Foundation
import Observation
import WidgetKit
import DinnerKit

/// The app's single source of truth. Screens read `state` and call the methods here to change it; every
/// change is stamped, written to disk at once, queued for iCloud, and reflected in the widget.
///
/// - Guests and dinners are private: they sync to this person's private iCloud database.
/// - Recipes are the family's: they sync to the public database, and only their author can change them.
@MainActor
@Observable
final class DinnerStore {
    private(set) var state = DinnerState()
    /// Recipe ids changed here and not yet confirmed by iCloud.
    private(set) var pendingRecipes: Set<String> = []
    var profile = Profile.load()
    var sync = SyncStatus()
    /// A short message shown briefly at the bottom of the screen ("Added Jane to your guest list").
    var toast: String?

    @ObservationIgnored var privateSync: PrivateSync?
    @ObservationIgnored var recipeSync: RecipeSync?
    @ObservationIgnored private var lastRecipeFetch: Date?
    @ObservationIgnored private let persist: Bool
    @ObservationIgnored private var widgetReload: Task<Void, Never>?

    init(demo: Bool = AppConfig.isDemo) {
        persist = !demo
        if demo {
            state = SampleData.state(today: isoDay())
            profile = Profile(authorName: "Ian", hasOnboarded: true)
        } else {
            load()
        }
    }

    // MARK: - reading

    var today: String { isoDay() }

    /// Recipes shown in lists and pickers: everything the family hasn't removed.
    var liveRecipes: [Recipe] { state.recipes.filter { !$0.archived } }

    func guest(_ id: String) -> Guest? { state.guest(id) }
    func recipe(_ id: String) -> Recipe? { state.recipe(id) }
    func event(_ id: String) -> DinnerEvent? { state.event(id) }

    func guestName(_ id: String) -> String { state.guest(id)?.name ?? "Removed guest" }
    func recipeName(_ id: String) -> String { state.recipe(id)?.name ?? "Removed dish" }

    /// Only a recipe's author can change it (CloudKit enforces this too). Recipes not yet shared are yours.
    func canEdit(_ recipe: Recipe) -> Bool {
        guard let author = recipe.authorID else { return true }
        return author == profile.userRecordName || author == Profile.currentUserMarker || !AppConfig.cloudKitEnabled
    }

    /// Recipes this person put in the book, whoever they're credited to.
    private func isMine(_ recipe: Recipe) -> Bool {
        guard let author = recipe.authorID else { return true }
        return author == profile.userRecordName || author == Profile.currentUserMarker
    }

    func authorLabel(_ recipe: Recipe) -> String {
        let credit = recipe.credit
        if isMine(recipe) && (credit.isEmpty || sameCredit(credit, profile.authorName)) { return "Added by you" }
        return credit.isEmpty ? "Added by a family member" : "Added by \(credit)"
    }

    /// Puts this person's current name on their own recipes that have none, or have the name they used before,
    /// so the "Added by" filter lists them once. Recipes credited to someone else are left alone.
    ///
    /// Fetches the family's recipes first and does nothing if that fails: saving sends the whole recipe, so
    /// working from an out-of-date copy could undo a change made on another device.
    func updateMyCredits() async {
        if let recipeSync, await !recipeSync.refresh() { return }
        let name = profile.authorName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let changed = recredit(state.recipes.filter(isMine), from: profile.creditedName ?? "", to: name)
        if profile.creditedName != name {
            profile.creditedName = name
            profile.save()
        }
        guard !changed.isEmpty else { return }
        for r in changed {
            upsertQuiet(&state.recipes, r)
            pendingRecipes.insert(r.id)
        }
        saveRecipes()
        recipeSync?.pushSoon()
    }

    // MARK: - guests

    @discardableResult
    func createGuest(named name: String) -> Guest {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = findByName(state.guests, trimmed) { return existing }
        let g = Guest(name: trimmed)
        save(g)
        return g
    }

    func save(_ guest: Guest) {
        var g = guest
        g.updatedAt = isoTimestamp()
        upsert(&state.guests, g)
        privateChanged(.guest, g.id)
    }

    /// Deletes a guest and takes them off every dinner.
    func delete(guest id: String) {
        for e in state.events where e.guestIds.contains(id) {
            var e = e
            e.guestIds.removeAll { $0 == id }
            save(e)
        }
        state.guests.removeAll { $0.id == id }
        tombstone(id, store: "guests")
        privateDeleted(.guest, id)
    }

    func toggleFavorite(dishId: String, forEveryoneAt event: DinnerEvent) -> Bool {
        let guests = event.guestIds.compactMap(state.guest)
        let on = !guests.allSatisfy { isFavorite($0, dishId) }
        for g in setFavorite(guests, dishId: dishId, on: on) { save(g) }
        return on
    }

    // MARK: - dinners

    func save(_ event: DinnerEvent) {
        var e = event
        e.updatedAt = isoTimestamp()
        upsert(&state.events, e)
        privateChanged(.event, e.id)
    }

    /// Drops dinners that were started but never filled in (no title, guests, dishes or notes).
    func pruneEmptyEvents(except open: Set<String> = []) {
        for e in state.events where !open.contains(e.id) && e.title.isEmpty && e.guestIds.isEmpty && e.dishes.isEmpty && e.beverages.isEmpty
            && e.worked.isEmpty && e.didnt.isEmpty && e.notes.isEmpty {
            delete(event: e.id)
        }
    }

    func delete(event id: String) {
        state.events.removeAll { $0.id == id }
        tombstone(id, store: "events")
        privateDeleted(.event, id)
    }

    // MARK: - recipes

    @discardableResult
    func createRecipe(named name: String, course: String = "") -> Recipe {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = findByName(liveRecipes, trimmed) { return existing }
        let r = Recipe(name: trimmed, course: course)
        save(r)
        return r
    }

    /// Saves a recipe this person may edit. Returns false (and changes nothing) for someone else's recipe.
    @discardableResult
    func save(_ recipe: Recipe) -> Bool {
        if let existing = state.recipe(recipe.id), !canEdit(existing) { return false }
        var r = recipe.normalized()
        r.updatedAt = isoTimestamp()
        if r.authorID == nil, let me = profile.userRecordName { r.authorID = me }
        r = r.credited(replacing: state.recipe(r.id), savedBy: profile.authorName)
        upsert(&state.recipes, r)
        pendingRecipes.insert(r.id)
        saveRecipes()
        recipeSync?.pushSoon()
        scheduleWidgetRefresh()
        return true
    }

    /// Removes a recipe from the family's book. It's kept out of sight so past dinners still show its name.
    func archive(recipe id: String) {
        guard var r = state.recipe(id), canEdit(r) else { return }
        r.archived = true
        save(r)
        for g in setFavorite(state.guests, dishId: id, on: false) { save(g) }
    }

    /// A personal copy of someone else's recipe, to change as you like.
    func copy(recipe original: Recipe) -> Recipe {
        var r = original
        r.id = newId()
        r.authorID = nil
        r.authorName = nil
        r.archived = false
        let base = original.name
        var name = "\(base) (my version)"
        var n = 2
        while findByName(liveRecipes, name) != nil { name = "\(base) (my version \(n))"; n += 1 }
        r.name = name
        save(r)
        return r
    }

    // MARK: - merging duplicates

    func mergeGuests(keep: String, drop: String) throws {
        let r = try DinnerKit.mergeGuests(state, keep: keep, drop: drop)
        save(r.guest)
        for e in r.events { save(e) }
        state.guests.removeAll { $0.id == drop }
        tombstone(drop, store: "guests")
        privateDeleted(.guest, drop)
    }

    /// Merges two recipes. Your dinners and favourites always follow the one you keep. The recipe cards are
    /// combined and the duplicate removed only where you wrote them; someone else's recipe stays for them.
    func mergeRecipes(keep: String, drop: String) throws {
        let r = try DinnerKit.mergeDishes(state, keep: keep, drop: drop)
        if let kept = state.recipe(keep), canEdit(kept) { save(r.dish) }
        for e in r.events { save(e) }
        for g in r.guests { save(g) }
        if let dropped = state.recipe(drop), canEdit(dropped) { archive(recipe: drop) }
    }

    // MARK: - backups and imports

    /// What importing this backup would change, before anything is saved.
    func previewImport(_ data: Data) throws -> (state: DinnerState, summary: MergeSummary) {
        let incoming = try readBackup(data)
        var (merged, summary) = mergeBackup(local: state, incoming: incoming)
        let unchanged = Set(merged.recipes.filter { $0 == state.recipe($0.id) }.map(\.id))
        // Count a recipe once: ones the merge already added or updated are in the summary.
        let credited = applyCredits(&merged.recipes, readCredits(data)).intersection(unchanged)
        summary.recipes.updated += credited.filter { id in state.recipe(id).map(canEdit) ?? false }.count
        return (merged, summary)
    }

    /// Applies a merged backup. Recipes someone else wrote are never overwritten.
    func applyImport(_ merged: DinnerState) {
        let before = state
        for g in merged.guests where g != before.guest(g.id) { upsertQuiet(&state.guests, g); privateChanged(.guest, g.id, persistNow: false) }
        for e in merged.events where e != before.event(e.id) { upsertQuiet(&state.events, e); privateChanged(.event, e.id, persistNow: false) }
        for g in before.guests where merged.guest(g.id) == nil { state.guests.removeAll { $0.id == g.id }; privateDeleted(.guest, g.id, persistNow: false) }
        for e in before.events where merged.event(e.id) == nil { state.events.removeAll { $0.id == e.id }; privateDeleted(.event, e.id, persistNow: false) }
        for r in merged.recipes where r != before.recipe(r.id) {
            if let existing = before.recipe(r.id), !canEdit(existing) { continue }
            var r = r
            if r.authorID == nil { r.authorID = profile.userRecordName }
            r = r.credited(replacing: before.recipe(r.id), savedBy: profile.authorName)
            upsertQuiet(&state.recipes, r)
            pendingRecipes.insert(r.id)
        }
        state.deleted = merged.deleted
        savePrivate()
        saveRecipes()
        recipeSync?.pushSoon()
        scheduleWidgetRefresh()
    }

    func exportBackup() throws -> Data {
        let data = try writeBackup(state)
        profile.lastBackup = Date()
        profile.save()
        return data
    }

    /// Adds dish names from a pasted or scanned list. Names already in the book are skipped.
    func addRecipes(_ items: [ParsedDish]) -> Int {
        var added = 0
        for item in items where findByName(liveRecipes, item.name) == nil && !item.name.isEmpty {
            save(Recipe(name: item.name, course: item.course))
            added += 1
        }
        return added
    }

    /// Loads recipe cards from a recipe file: new ones are added, ones already in the book are updated (if yours).
    func loadRecipeFile(_ items: [RecipeImportItem]) -> (added: Int, updated: Int, skipped: Int) {
        var added = 0, updated = 0, skipped = 0
        for item in items {
            if let existing = findByName(liveRecipes, item.recipe.name) {
                if canEdit(existing) { save(applyRecipe(existing, item.recipe)); updated += 1 } else { skipped += 1 }
            } else {
                save(item.recipe)
                added += 1
            }
        }
        return (added, updated, skipped)
    }

    // MARK: - changes arriving from iCloud (not re-sent)

    func applyRemote(guest: Guest) { upsertQuiet(&state.guests, guest); savePrivate(); scheduleWidgetRefresh() }
    func applyRemote(event: DinnerEvent) { upsertQuiet(&state.events, event); savePrivate(); scheduleWidgetRefresh() }
    func applyRemoteDelete(guest id: String) { state.guests.removeAll { $0.id == id }; savePrivate(); scheduleWidgetRefresh() }
    func applyRemoteDelete(event id: String) { state.events.removeAll { $0.id == id }; savePrivate(); scheduleWidgetRefresh() }

    func applyRemote(recipes: [Recipe], fetchedAt: Date) {
        for r in recipes where !pendingRecipes.contains(r.id) { upsertQuiet(&state.recipes, r) }
        lastRecipeFetch = fetchedAt
        saveRecipes()
        scheduleWidgetRefresh()
    }

    func recipeConfirmed(_ recipe: Recipe) {
        pendingRecipes.remove(recipe.id)
        if let local = state.recipe(recipe.id), local.updatedAt == recipe.updatedAt { upsertQuiet(&state.recipes, recipe) }
        saveRecipes()
    }

    /// iCloud refused a change (someone else's recipe): drop the local change; the next refresh restores theirs.
    func recipeRejected(_ id: String) {
        pendingRecipes.remove(id)
        saveRecipes()
    }

    var recipeFetchCursor: Date? { lastRecipeFetch }
    var allPrivateRecordIDs: [(PrivateKind, String)] {
        state.guests.map { (.guest, $0.id) } + state.events.map { (.event, $0.id) }
    }

    // MARK: - internals

    enum PrivateKind { case guest, event }

    private func upsert<T: DinnerRecord>(_ list: inout [T], _ item: T) {
        upsertQuiet(&list, item)
    }

    private func upsertQuiet<T: DinnerRecord>(_ list: inout [T], _ item: T) {
        if let i = list.firstIndex(where: { $0.id == item.id }) { list[i] = item } else { list.append(item) }
    }

    private func tombstone(_ id: String, store: String) {
        state.deleted.removeAll { $0.id == id }
        state.deleted.append(Tombstone(id: id, store: store, deletedAt: isoTimestamp()))
    }

    private func privateChanged(_ kind: PrivateKind, _ id: String, persistNow: Bool = true) {
        if persistNow { savePrivate() }
        privateSync?.saved(kind, id)
        if persistNow { scheduleWidgetRefresh() }
    }

    private func privateDeleted(_ kind: PrivateKind, _ id: String, persistNow: Bool = true) {
        if persistNow { savePrivate() }
        privateSync?.deleted(kind, id)
        if persistNow { scheduleWidgetRefresh() }
    }

    // MARK: - files

    private struct PrivateFile: Codable {
        var guests: [Guest]
        var events: [DinnerEvent]
        var deleted: [Tombstone]
    }

    private struct RecipesFile: Codable {
        var recipes: [Recipe]
        var pending: [String]
        var lastFetch: Date?
    }

    nonisolated private static var privateURL: URL { AppConfig.sharedFolder.appendingPathComponent("private.json") }
    nonisolated private static var recipesURL: URL { AppConfig.sharedFolder.appendingPathComponent("recipes.json") }

    private func load() {
        let decoder = JSONDecoder()
        if let data = try? Data(contentsOf: Self.privateURL), let file = try? decoder.decode(PrivateFile.self, from: data) {
            state.guests = file.guests
            state.events = file.events
            state.deleted = file.deleted
        }
        if let data = try? Data(contentsOf: Self.recipesURL), let file = try? decoder.decode(RecipesFile.self, from: data) {
            state.recipes = file.recipes
            pendingRecipes = Set(file.pending)
            lastRecipeFetch = file.lastFetch
        }
    }

    /// Read-only load for Siri and Shortcuts, which may run before the app's window exists.
    nonisolated static func loadForIntents() -> DinnerState {
        let decoder = JSONDecoder()
        var s = DinnerState()
        if let data = try? Data(contentsOf: privateURL), let file = try? decoder.decode(PrivateFile.self, from: data) {
            s.guests = file.guests
            s.events = file.events
        }
        if let data = try? Data(contentsOf: recipesURL), let file = try? decoder.decode(RecipesFile.self, from: data) {
            s.recipes = file.recipes
        }
        return s
    }

    private func savePrivate() {
        guard persist else { return }
        do {
            let data = try JSONEncoder().encode(PrivateFile(guests: state.guests, events: state.events, deleted: state.deleted))
            try data.write(to: Self.privateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            toast = "Couldn’t save: \(error.localizedDescription)"
        }
    }

    private func saveRecipes() {
        guard persist else { return }
        do {
            let file = RecipesFile(recipes: state.recipes, pending: Array(pendingRecipes), lastFetch: lastRecipeFetch)
            try JSONEncoder().encode(file).write(to: Self.recipesURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            toast = "Couldn’t save: \(error.localizedDescription)"
        }
    }

    // MARK: - widget

    func scheduleWidgetRefresh() {
        widgetReload?.cancel()
        widgetReload = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self else { return }
            self.writeWidgetSnapshot()
        }
    }

    func writeWidgetSnapshot() {
        guard persist else { return }
        let today = self.today
        let dinners = upcomingEvents(state, today: today).prefix(6).map { ev -> WidgetSnapshot.Dinner in
            let guests = ev.guestIds.compactMap(state.guest)
            let check = autocheck(state, ev)
            return WidgetSnapshot.Dinner(
                id: ev.id, date: ev.date, time: ev.time, title: ev.title,
                guests: guests.map(\.name),
                menu: sortedMenu(state, ev).compactMap { state.recipe($0.dishId)?.name },
                allergies: guests.filter { !$0.allergies.isEmpty }.map { "\($0.name): \($0.allergies.joined(separator: ", "))" },
                clashes: check.allergies.map { "\($0.dish.name) (\($0.guest.name))" }
            )
        }
        try? WidgetSnapshot(dinners: Array(dinners), generatedAt: Date()).save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Who this person is, for the recipes they share. Kept on this device.
struct Profile: Codable, Equatable {
    /// CloudKit reports records you created as owned by this name.
    static let currentUserMarker = "__defaultOwner__"

    var authorName: String = ""
    /// The name last put on this person's recipes, so a change of name can be carried over to them.
    var creditedName: String?
    var hasOnboarded: Bool = false
    /// This person's iCloud user record name, which identifies them as a recipe's author.
    var userRecordName: String?
    var lastBackup: Date?

    static func load() -> Profile {
        guard let data = UserDefaults.standard.data(forKey: "profile"), let p = try? JSONDecoder().decode(Profile.self, from: data) else { return Profile() }
        return p
    }

    func save() {
        guard !AppConfig.isDemo else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "profile")
    }
}

/// What the app shows about iCloud.
struct SyncStatus: Equatable {
    enum Account: Equatable { case unknown, available, noAccount, restricted, temporarilyUnavailable, disabled }
    var account: Account = AppConfig.cloudKitEnabled ? .unknown : .disabled
    var isSyncing = false
    var lastSynced: Date?
    var lastError: String?

    var summary: String {
        switch account {
        case .disabled: return "iCloud sync is off in this build."
        case .unknown: return "Checking iCloud…"
        case .noAccount: return "Sign in to iCloud in Settings to sync your dinners and share recipes. Until then, everything stays on this device."
        case .restricted: return "iCloud is restricted on this device, so your data stays here."
        case .temporarilyUnavailable: return "iCloud is temporarily unavailable. Changes will sync when it’s back."
        case .available:
            if isSyncing { return "Syncing…" }
            if let lastError { return lastError }
            if let lastSynced { return "Up to date · \(lastSynced.formatted(.relative(presentation: .named)))" }
            return "Syncing with iCloud."
        }
    }
}
