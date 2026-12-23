import Foundation

// Who a recipe came from. `authorName` is the credit shown on the card and used by the "Added by" filter.
// It is separate from `authorID`, which decides who may edit: one person can load someone else's collection,
// credit it to them, and still look after the recipes.

extension Recipe {
    /// The name this recipe is credited to, or "" when nobody's name was recorded.
    public var credit: String { (authorName ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The recipe with a credit filled in: the one it already has, then the one on the copy being replaced,
    /// then the person saving it. Editing a recipe never changes who it came from.
    public func credited(replacing existing: Recipe?, savedBy name: String) -> Recipe {
        var out = self
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        out.authorName = [credit, existing?.credit ?? "", name].first { !$0.isEmpty }
        return out
    }
}

/// Compares names ignoring case, accents and punctuation. A name with no Latin letters is compared as written.
func creditKey(_ name: String) -> String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let key = norm(trimmed)
    return key.isEmpty ? trimmed : key
}

public func sameCredit(_ a: String, _ b: String) -> Bool { creditKey(a) == creditKey(b) }

/// One entry in the "Added by" filter.
public struct RecipeContributor: Equatable, Sendable, Identifiable {
    /// "" for recipes with no name recorded.
    public let name: String
    public let count: Int
    public var id: String { name }
}

/// Everyone the recipes are credited to, A–Z, with recipes that have no name last.
/// Names that differ only in case, accents or punctuation are one person.
public func contributors(_ recipes: [Recipe]) -> [RecipeContributor] {
    var names: [String: String] = [:]
    var counts: [String: Int] = [:]
    for r in recipes {
        let key = creditKey(r.credit)
        if names[key] == nil { names[key] = r.credit }
        counts[key, default: 0] += 1
    }
    return names.map { RecipeContributor(name: $0.value, count: counts[$0.key]!) }
        .sorted { a, b in
            if a.name.isEmpty != b.name.isEmpty { return b.name.isEmpty }
            return nameLess(a.name, b.name)
        }
}

/// The person's own recipes that should now carry `name`: ones saved before they gave a name, and ones under
/// the name they used before. Returns only the recipes that change.
public func recredit(_ mine: [Recipe], from oldName: String, to name: String) -> [Recipe] {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if name.isEmpty { return [] }
    return mine.compactMap { r in
        guard r.credit.isEmpty || sameCredit(r.credit, oldName), r.credit != name else { return nil }
        var r = r
        r.authorName = name
        return r
    }
}

/// A backup file can carry a "credits" list naming who a set of recipes came from:
/// `"credits": [{ "name": "Joan", "recipeIds": ["…"] }]`. Nothing else about those recipes changes.
public struct RecipeCredit: Codable, Equatable, Sendable {
    public var name: String
    public var recipeIds: [String]

    public init(name: String, recipeIds: [String]) {
        self.name = name
        self.recipeIds = recipeIds
    }
}

/// The credits in a backup file; none if it has no such list or it can't be read.
public func readCredits(_ data: Data) -> [RecipeCredit] {
    struct File: Decodable { var credits: [RecipeCredit]? }
    return (try? JSONDecoder().decode(File.self, from: data))?.credits ?? []
}

/// Puts the credited names on the recipes that are here. Returns the ids of the ones that changed.
public func applyCredits(_ recipes: inout [Recipe], _ credits: [RecipeCredit]) -> Set<String> {
    var names: [String: String] = [:]
    for c in credits {
        let name = c.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { for id in c.recipeIds { names[id] = name } }
    }
    var changed = Set<String>()
    for i in recipes.indices {
        guard let name = names[recipes[i].id], recipes[i].credit != name else { continue }
        recipes[i].authorName = name
        changed.insert(recipes[i].id)
    }
    return changed
}
