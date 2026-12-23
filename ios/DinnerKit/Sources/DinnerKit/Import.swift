import Foundation

// Loading a file into the app. Both import screens use this, so either one takes any of these:
// - a backup from this app or the web app: "guests", "dishes", "events", "deleted" (any of them can be missing);
// - a recipe file: a list of recipe cards, or { "recipes": [...] };
// - a list of who recipes came from: "credits" (see Credits.swift);
// - a file with several of these.
//
// Recipes under "dishes" carry an id and the time they were saved, so they follow the backup rules: the newer
// copy wins. Recipe cards carry neither, so they're matched by name, and what's on the card wins.

/// What a file holds, before it's compared with what's in the app.
struct ImportFile {
    var backup = DinnerState()
    var cards: [Recipe] = []
    var credits: [RecipeCredit] = []
}

func readImportFile(_ data: Data) throws -> ImportFile {
    let json = try? JSONSerialization.jsonObject(with: data)
    var root = json as? [String: Any] ?? [:]
    let known = ["guests", "dishes", "events", "deleted", "recipes", "credits"]
    guard json is [Any] || known.contains(where: { root[$0] != nil }) else { throw BackupError.notOurs }

    // Dishes with no id can't follow the backup rules, so they're read as cards.
    let hasId = { (r: Any) in ((r as? [String: Any])?["id"] as? String)?.isEmpty == false }
    let dishes = try listIn(root, "dishes")
    root["dishes"] = dishes.filter(hasId)
    var file = ImportFile(backup: try readBackup(root), credits: readCredits(data))
    let cards = try dishes.filter { !hasId($0) } + (json as? [Any] ?? listIn(root, "recipes"))
    file.cards = try tidyCards(cards.map(readCard), besides: file.backup.recipes)

    let state = file.backup
    if state.guests.isEmpty && state.recipes.isEmpty && state.events.isEmpty && state.deleted.isEmpty && file.cards.isEmpty && file.credits.isEmpty {
        throw BackupError.nothingInside
    }
    return file
}

/// A card is a new recipe unless its name is already in the book, so whose it was and its id in the file don't carry over.
private func readCard(_ raw: Any) throws -> Recipe {
    guard var dict = raw as? [String: Any] else { throw BackupError.recipeWithoutName }
    for key in ["id", "authorID", "archived", "updatedAt"] { dict[key] = nil }
    let card = try JSONDecoder().decode(Recipe.self, from: JSONSerialization.data(withJSONObject: dict))
    if card.name.isEmpty { throw BackupError.recipeWithoutName }
    return card
}

/// Leaves out cards the file also lists as dishes, and sorts out cards that share a name: ones that fit together
/// become one recipe, and different ones are kept apart as "Chili" and "Chili 2".
private func tidyCards(_ cards: [Recipe], besides dishes: [Recipe]) -> [Recipe] {
    let listed = Dictionary(grouping: dishes, by: { nameKey($0.name) })
    var out: [Recipe] = []
    var position: [String: Int] = [:]
    for card in cards where !(listed[nameKey(card.name)] ?? []).contains(where: { sameCard($0, card) }) {
        var named = card
        var n = 1
        while let i = position[nameKey(named.name)] {
            named.name = out[i].name
            let both = applyRecipe(out[i], named)
            if applyRecipe(both, out[i]) == both { out[i] = both; break }
            n += 1
            named.name = "\(card.name) \(n)"
        }
        if position[nameKey(named.name)] == nil {
            position[nameKey(named.name)] = out.count
            out.append(named)
        }
    }
    return out
}

// MARK: - what importing would do

public enum ImportOutcome: Equatable, Sendable {
    case added, updated, removed
    /// Only who it's credited to changes.
    case credited(String)
    case alreadyHere
    /// The copy here was edited more recently.
    case newerHere
    /// Another person in the family added it, so only they can change it.
    case someoneElses
    /// It was removed from the book after this copy was saved.
    case removedEarlier

    public var isSkipped: Bool { self == .newerHere || self == .someoneElses || self == .removedEarlier }
}

/// One recipe in a file and what importing would do with it.
public struct ImportedRecipe: Equatable, Sendable, Identifiable {
    /// The recipe's id in the app.
    public let id: String
    public let name: String
    public let outcome: ImportOutcome
}

public struct ImportPlan: Equatable, Sendable {
    /// Everything in the app as it would be after importing.
    public let state: DinnerState
    public let guests: MergeCounts
    public let events: MergeCounts
    /// Every recipe the file mentions, in the file's order.
    public let recipes: [ImportedRecipe]
    /// Recipes the file names someone for that aren't in the app.
    public let creditsNotHere: Int
    public let hasChanges: Bool

    public func count(_ matches: (ImportOutcome) -> Bool) -> Int { recipes.filter { matches($0.outcome) }.count }

    public var recipeCounts: MergeCounts {
        MergeCounts(added: count { $0 == .added },
                    updated: count { if case .credited = $0 { return true } else { return $0 == .updated } },
                    removed: count { $0 == .removed },
                    skipped: count(\.isSkipped))
    }
}

/// Works out what importing a file would do. Nothing is saved: `plan.state` is what to save.
/// Recipes that `canEdit` turns down are left exactly as they are.
public func planImport(_ data: Data, into local: DinnerState, now: Date = Date(), canEdit: (Recipe) -> Bool) throws -> ImportPlan {
    let file = try readImportFile(data)
    var (state, summary, sameDish) = mergeBackupTracked(local: local, incoming: file.backup)
    let before = Dictionary(local.recipes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    var position: [String: Int] = [:]
    func index() { position = Dictionary(state.recipes.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a }) }
    index()

    // Other people's recipes stay as they are, and a backup never takes recipes out of the family's book.
    var refused = Set<String>()
    let kept = local.recipes.map { r -> Recipe in
        guard let i = position[r.id], state.recipes[i] != r else { return r }
        if canEdit(r) { return state.recipes[i] }
        refused.insert(r.id)
        return r
    }
    state.recipes = kept + state.recipes.filter { before[$0.id] == nil }
    index()

    var order: [String] = [], outcomes: [String: ImportOutcome] = [:]
    func note(_ id: String, _ outcome: ImportOutcome) {
        if outcomes[id] == nil { order.append(id) }
        outcomes[id] = outcome
    }
    var names: [String: String] = [:]

    for d in file.backup.recipes {
        let id = sameDish[d.id] ?? d.id
        names[id] = d.name
        let old = before[id]
        guard let i = position[id] else { note(id, .removedEarlier); continue }
        let new = state.recipes[i]
        if refused.contains(id) {
            note(id, sameCard(new, d) ? .alreadyHere : .someoneElses)
        } else if old == nil {
            note(id, new.archived ? .removedEarlier : .added)
        } else if let old, old != new, !(old.archived && new.archived) {
            note(id, new.archived ? .removed : .updated)
        } else if new.archived {
            note(id, .removedEarlier)
        } else {
            note(id, sameCard(new, d) ? .alreadyHere : .newerHere)
        }
    }

    var byName = recipesByName(state.recipes)
    for card in file.cards {
        guard let match = byName[nameKey(card.name)] else {
            var r = card
            r.updatedAt = isoTimestamp(now)
            position[r.id] = state.recipes.count
            state.recipes.append(r)
            byName[nameKey(r.name)] = r
            note(r.id, .added)
            continue
        }
        var r = applyRecipe(match, card)
        if r == match {
            if outcomes[r.id] == nil { note(r.id, .alreadyHere) }
        } else if let old = before[r.id], !canEdit(old) {
            note(r.id, .someoneElses)
        } else {
            r.updatedAt = isoTimestamp(now)
            state.recipes[position[r.id]!] = r
            byName[nameKey(r.name)] = r
            if outcomes[r.id] != .added { note(r.id, .updated) }
        }
    }

    let credits = file.credits.map { RecipeCredit(name: $0.name, recipeIds: $0.recipeIds.map { sameDish[$0] ?? $0 }) }
    let creditsNotHere = Set(credits.flatMap(\.recipeIds)).filter { position[$0] == nil }.count
    var recredited = state.recipes
    let changed = applyCredits(&recredited, credits)
    for r in recredited where changed.contains(r.id) {
        if let old = before[r.id], !canEdit(old) {
            note(r.id, .someoneElses)
            continue
        }
        state.recipes[position[r.id]!] = r
        if outcomes[r.id] != .added && outcomes[r.id] != .updated { note(r.id, .credited(r.credit)) }
    }
    for id in credits.flatMap(\.recipeIds) where outcomes[id] == nil && position[id] != nil { note(id, .alreadyHere) }

    if outcomes.isEmpty, creditsNotHere > 0, file.backup.guests.isEmpty, file.backup.events.isEmpty, file.backup.deleted.isEmpty {
        throw BackupError.creditsForMissingRecipes
    }

    let recipes = order.map { id in
        ImportedRecipe(id: id, name: position[id].map { state.recipes[$0].name } ?? names[id] ?? "", outcome: outcomes[id]!)
    }
    let hasChanges = state.recipes != local.recipes || state.guests != local.guests || state.events != local.events
    return ImportPlan(state: state, guests: summary.guests, events: summary.events, recipes: recipes,
                      creditsNotHere: creditsNotHere, hasChanges: hasChanges)
}
