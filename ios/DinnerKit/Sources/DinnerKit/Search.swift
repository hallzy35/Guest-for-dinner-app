import Foundation

/// Autocomplete: prefix-of-name matches first, then prefix-of-any-word, then substring.
public func suggest<T: Named & Identifiable>(_ list: [T], _ query: String, limit: Int = 8, excluding: [T.ID] = []) -> [T] {
    let q = norm(query)
    if q.isEmpty { return [] }
    let exclude = Set(excluding)
    var scored: [(T, Int)] = []
    for item in list where !exclude.contains(item.id) {
        let n = norm(item.name)
        let score: Int
        if n.hasPrefix(q) { score = 0 }
        else if n.split(separator: " ").contains(where: { $0.hasPrefix(q) }) { score = 1 }
        else if n.contains(q) { score = 2 }
        else { continue }
        scored.append((item, score))
    }
    return scored
        .stableSorted { $0.1 != $1.1 ? $0.1 < $1.1 : nameLess($0.0.name, $1.0.name) }
        .prefix(limit)
        .map(\.0)
}

/// Exact name match, ignoring case, accents and punctuation.
public func findByName<T: Named>(_ list: [T], _ name: String) -> T? {
    let n = norm(name)
    if n.isEmpty { return nil }
    return list.first { norm($0.name) == n }
}

/// Recipes in the book by name, for matching many at once. Leaves out removed ones; the first of a name wins.
func recipesByName(_ recipes: [Recipe]) -> [String: Recipe] {
    Dictionary(recipes.filter { !$0.archived && !$0.name.isEmpty }.map { (nameKey($0.name), $0) }, uniquingKeysWith: { a, _ in a })
}

public struct SearchResults: Equatable, Sendable {
    public var guests: [Guest] = []
    public var recipes: [Recipe] = []
    public var events: [DinnerEvent] = []
    public var isEmpty: Bool { guests.isEmpty && recipes.isEmpty && events.isEmpty }
}

/// Global search across guests, recipes, and event notes and beverages. Names starting with the query come first.
public func search(_ state: DinnerState, _ query: String) -> SearchResults {
    let q = norm(query)
    if q.isEmpty { return SearchResults() }
    let hit = { (s: String) in norm(s).contains(q) }

    let guests = state.guests.filter { g in
        hit(g.name) || hit(g.drinks) || hit(g.likes) || hit(g.notes) || g.allergies.contains(where: hit) || g.dislikes.contains(where: hit)
    }
    let recipes = state.recipes.filter { d in
        !d.archived && (hit(d.name) || hit(d.notes) || hit(d.course) || hit(d.category) || hit(d.mainIngredient) || hit(d.cuisine) ||
            hit(d.source) || d.ingredients.contains(where: hit))
    }
    let events = sortEventsDesc(state.events.filter { e in
        hit(e.title) || hit(e.beverages) || hit(e.worked) || hit(e.didnt) || hit(e.notes) || hit(e.date) || e.dishes.contains { hit($0.note) }
    })

    func nameFirst<T: Named>(_ a: T, _ b: T) -> Bool {
        let aw = norm(a.name).hasPrefix(q) ? 0 : 1
        let bw = norm(b.name).hasPrefix(q) ? 0 : 1
        return aw != bw ? aw < bw : nameLess(a.name, b.name)
    }
    return SearchResults(guests: guests.stableSorted(by: nameFirst), recipes: recipes.stableSorted(by: nameFirst), events: events)
}
