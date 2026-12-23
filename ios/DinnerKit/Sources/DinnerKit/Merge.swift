import Foundation

// MARK: - merging duplicates (same guest or dish entered twice)

private func unionList(_ a: [String], _ b: [String]) -> [String] {
    var out = a
    for x in b where !out.contains(where: { norm($0) == norm(x) }) { out.append(x) }
    return out
}

/// Joins two texts without repeating one that the other already contains.
func joinText(_ a: String, _ b: String, _ sep: String) -> String {
    let a = a.trimmingCharacters(in: .whitespacesAndNewlines)
    let b = b.trimmingCharacters(in: .whitespacesAndNewlines)
    if b.isEmpty || norm(a) == norm(b) || norm(a).contains(norm(b)) { return a }
    if a.isEmpty || norm(b).contains(norm(a)) { return b }
    return "\(a)\(sep)\(b)"
}

public enum MergeError: Error, LocalizedError, Equatable {
    case sameRecord(String)
    public var errorDescription: String? {
        switch self { case .sameRecord(let what): return "Pick two different \(what)." }
    }
}

public struct GuestMerge: Equatable, Sendable {
    public let guest: Guest
    /// Events that changed; the caller saves these and deletes the dropped guest.
    public let events: [DinnerEvent]
}

/// Folds `dropId` into `keepId`. Nothing is lost: lists are unioned, text is joined.
public func mergeGuests(_ state: DinnerState, keep keepId: String, drop dropId: String) throws -> GuestMerge {
    guard keepId != dropId, let keep = state.guest(keepId), let drop = state.guest(dropId) else { throw MergeError.sameRecord("guests") }
    var guest = keep
    guest.drinks = joinText(keep.drinks, drop.drinks, ", ")
    guest.likes = joinText(keep.likes, drop.likes, ", ")
    guest.notes = joinText(keep.notes, drop.notes, "\n")
    guest.allergies = unionList(keep.allergies, drop.allergies)
    guest.dislikes = unionList(keep.dislikes, drop.dislikes)
    guest.favorites = (keep.favorites + drop.favorites).uniqued()
    let events = state.events.filter { $0.guestIds.contains(dropId) }.map { e in
        var e = e
        e.guestIds = e.guestIds.map { $0 == dropId ? keepId : $0 }.uniqued()
        return e
    }
    return GuestMerge(guest: guest, events: events)
}

public struct DishMerge: Equatable, Sendable {
    public let dish: Recipe
    public let events: [DinnerEvent]
    /// Guests whose favourites pointed at the dropped dish.
    public let guests: [Guest]
}

public func mergeDishes(_ state: DinnerState, keep keepId: String, drop dropId: String) throws -> DishMerge {
    guard keepId != dropId, let keep = state.recipe(keepId), let drop = state.recipe(dropId) else { throw MergeError.sameRecord("dishes") }
    var dish = keep
    func pick(_ a: String, _ b: String) -> String { a.isEmpty ? b : a }
    func pick(_ a: Int, _ b: Int) -> Int { a == 0 ? b : a }
    dish.course = pick(keep.course, drop.course)
    dish.category = pick(keep.category, drop.category)
    dish.mainIngredient = pick(keep.mainIngredient, drop.mainIngredient)
    dish.style = pick(keep.style, drop.style)
    dish.complexity = pick(keep.complexity, drop.complexity)
    dish.prep = pick(keep.prep, drop.prep)
    dish.cook = pick(keep.cook, drop.cook)
    dish.total = pick(keep.total, drop.total)
    dish.cuisine = pick(keep.cuisine, drop.cuisine)
    dish.source = pick(keep.source, drop.source)
    dish.stars = keep.stars == 0 ? drop.stars : keep.stars
    dish.ingredients = unionList(keep.ingredients, drop.ingredients)
    dish.instructions = joinText(keep.instructions, drop.instructions, "\n\n")
    dish.notes = joinText(keep.notes, drop.notes, "\n")

    let events = state.events.filter { $0.dishes.contains { $0.dishId == dropId } }.map { e -> DinnerEvent in
        var e = e
        guard let kept = e.dishes.first(where: { $0.dishId == keepId }) else {
            e.dishes = e.dishes.map { $0.dishId == dropId ? MenuEntry(dishId: keepId, reception: $0.reception, note: $0.note) : $0 }
            return e
        }
        // Both were on the same menu: keep one entry, preserving any reception and notes.
        let dropped = e.dishes.first { $0.dishId == dropId }!
        let merged = MenuEntry(dishId: keepId, reception: kept.reception == .none ? dropped.reception : kept.reception,
                               note: joinText(kept.note, dropped.note, "; "))
        e.dishes = e.dishes.filter { $0.dishId != dropId }.map { $0.dishId == keepId ? merged : $0 }
        return e
    }
    let guests = state.guests.filter { isFavorite($0, dropId) }.map { g in
        var g = g
        g.favorites = g.favorites.map { $0 == dropId ? keepId : $0 }.uniqued()
        return g
    }
    return DishMerge(dish: dish, events: events, guests: guests)
}

// MARK: - merging a backup from another device or the web app

public struct MergeCounts: Equatable, Sendable {
    public var added = 0, updated = 0, removed = 0
    /// In the file but not used: the copy here is newer, or it was deleted here since.
    public var skipped = 0
    public init(added: Int = 0, updated: Int = 0, removed: Int = 0, skipped: Int = 0) {
        self.added = added
        self.updated = updated
        self.removed = removed
        self.skipped = skipped
    }
    /// Whether nothing here changes.
    public var isEmpty: Bool { added == 0 && updated == 0 && removed == 0 }
}

public struct MergeSummary: Equatable, Sendable {
    public var guests = MergeCounts()
    public var recipes = MergeCounts()
    public var events = MergeCounts()
    public var matchedByName = 0
    public var hasChanges: Bool { !(guests.isEmpty && recipes.isEmpty && events.isEmpty) }
}

/// Same record apart from when it was saved (e.g. the same recipe file loaded on both devices).
private func sameContent<T: DinnerRecord>(_ a: T, _ b: T) -> Bool {
    var a = a, b = b
    a.updatedAt = nil
    b.updatedAt = nil
    return a == b
}

/// The same recipe card, whoever it's credited to and whenever it was saved. The name is left out.
func sameCard(_ a: Recipe, _ b: Recipe) -> Bool {
    var a = a
    (a.id, a.name, a.updatedAt, a.authorID, a.authorName, a.archived) = (b.id, b.name, b.updatedAt, b.authorID, b.authorName, b.archived)
    return a == b
}

private func mergeStore<T: DinnerRecord>(_ local: [T], _ theirs: [T], deleted: [String: Tombstone],
                                         same: (T, T) -> Bool = sameContent) -> ([T], MergeCounts) {
    let stamp = { (r: T?) in r?.updatedAt ?? "" }
    let mineById = Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let theirsById = Dictionary(theirs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var counts = MergeCounts()
    var out: [T] = []
    for id in (local.map(\.id) + theirs.map(\.id)).uniqued() {
        let mine = mineById[id]
        let other = theirsById[id]
        let pick: T
        if let mine {
            if let other, !sameContent(mine, other), stamp(other) > stamp(mine) { pick = other } else { pick = mine }
        } else {
            pick = other!
        }
        if let gone = deleted[id], gone.deletedAt >= stamp(pick) {
            if mine != nil { counts.removed += 1 } else { counts.skipped += 1 }
            continue
        }
        if let mine, let other, pick == mine, !same(mine, other) { counts.skipped += 1 }
        if mine == nil { counts.added += 1 } else if pick != mine { counts.updated += 1 }
        out.append(pick)
    }
    return (out, counts)
}

/// Combines this device's data with a backup from elsewhere, using the web app's rules:
/// - a record on only one side is kept; on both, the more recent edit wins (ties keep this device's);
/// - a deletion sticks unless the record was edited again after it was deleted;
/// - guests and dishes with different ids but the same name are treated as one record, so the same
///   recipe file loaded twice doesn't double up. Recipes removed from the book don't count as the same.
public func mergeBackup(local: DinnerState, incoming: DinnerState) -> (state: DinnerState, summary: MergeSummary) {
    let r = mergeBackupTracked(local: local, incoming: incoming)
    return (r.state, r.summary)
}

/// Also returns which recipe here each recipe matched by name became (file id → id here).
func mergeBackupTracked(local: DinnerState, incoming: DinnerState) -> (state: DinnerState, summary: MergeSummary, sameDish: [String: String]) {
    var deleted: [String: Tombstone] = [:]
    var deletedOrder: [String] = []
    for t in local.deleted + incoming.deleted {
        if let existing = deleted[t.id] {
            if t.deletedAt > existing.deletedAt { deleted[t.id] = t }
        } else {
            deleted[t.id] = t
            deletedOrder.append(t.id)
        }
    }

    // Incoming guests/dishes that are the same as a local one under a different id.
    var sameGuest: [String: String] = [:]
    for r in incoming.guests where local.guest(r.id) == nil {
        if let twin = findByName(local.guests, r.name), incoming.guest(twin.id) == nil { sameGuest[r.id] = twin.id }
    }
    var sameDish: [String: String] = [:]
    var taken: [String: Recipe] = [:]
    let byName = recipesByName(local.recipes)
    for r in incoming.recipes where local.recipe(r.id) == nil {
        guard let twin = byName[nameKey(r.name)], incoming.recipe(twin.id) == nil else { continue }
        // Two different recipes in the file that share a name stay two; only the first is matched.
        if let first = taken[twin.id], !sameCard(first, r) { continue }
        if taken[twin.id] == nil { taken[twin.id] = r }
        sameDish[r.id] = twin.id
    }
    let gid = { (id: String) in sameGuest[id] ?? id }
    let did = { (id: String) in sameDish[id] ?? id }

    let theirGuests = incoming.guests.map { g -> Guest in
        var g = g
        g.id = gid(g.id)
        g.favorites = g.favorites.map(did).uniqued()
        return g
    }
    let theirDishes = incoming.recipes.map { d -> Recipe in
        var d = d
        d.id = did(d.id)
        // Files from the web app don't say who a recipe came from, so keep what's recorded here.
        if let known = local.recipe(d.id) {
            if d.credit.isEmpty, !known.credit.isEmpty { d.authorName = known.authorName }
            if d.authorID == nil { d.authorID = known.authorID }
        }
        return d
    }
    let theirEvents = incoming.events.map { e -> DinnerEvent in
        var e = e
        e.guestIds = e.guestIds.map(gid).uniqued()
        var seen = Set<String>()
        e.dishes = e.dishes.map { MenuEntry(dishId: did($0.dishId), reception: $0.reception, note: $0.note) }
            .filter { seen.insert($0.dishId).inserted }
        return e
    }

    var summary = MergeSummary()
    summary.matchedByName = sameGuest.count + sameDish.count
    var out = DinnerState(deleted: deletedOrder.map { deleted[$0]! })
    (out.guests, summary.guests) = mergeStore(local.guests, theirGuests, deleted: deleted)
    (out.recipes, summary.recipes) = mergeStore(local.recipes, theirDishes, deleted: deleted, same: sameCard)
    (out.events, summary.events) = mergeStore(local.events, theirEvents, deleted: deleted)

    // Drop references to guests and dishes that were deleted.
    let liveGuests = Set(out.guests.map(\.id)), liveDishes = Set(out.recipes.map(\.id))
    let live = { (id: String) in deleted[id] == nil || liveGuests.contains(id) || liveDishes.contains(id) }
    out.events = out.events.map { e in
        if e.guestIds.allSatisfy(live) && e.dishes.allSatisfy({ live($0.dishId) }) { return e }
        var e = e
        e.guestIds = e.guestIds.filter(live)
        e.dishes = e.dishes.filter { live($0.dishId) }
        return e
    }
    out.guests = out.guests.map { g in
        if g.favorites.allSatisfy(live) { return g }
        var g = g
        g.favorites = g.favorites.filter(live)
        return g
    }
    return (out, summary, sameDish)
}
