import Foundation

public enum BackupError: Error, LocalizedError, Equatable {
    case notABackup
    case missing(String)
    case noId(String)
    case noRecipes
    case recipeWithoutName

    public var errorDescription: String? {
        switch self {
        case .notABackup: return "This isn’t a Done Like Dinner backup file."
        case .missing(let k): return "The backup is missing “\(k)”."
        case .noId(let k): return "A record in “\(k)” has no id."
        case .noRecipes: return "No recipes found in this file."
        case .recipeWithoutName: return "A recipe in this file has no name."
        }
    }
}

private struct BackupFile: Codable {
    var app: String?
    var version: Int?
    var exportedAt: String?
    var guests: [Guest]
    var dishes: [Recipe]
    var events: [DinnerEvent]
    var deleted: [Tombstone]?
}

/// What's read back: tombstones are read separately and leniently, so one odd entry can't spoil the file.
private struct BackupRead: Decodable {
    var guests: [Guest]
    var dishes: [Recipe]
    var events: [DinnerEvent]
}

/// Reads a backup from the web app or this app. Throws on anything unusable; fills in missing fields.
public func readBackup(_ data: Data) throws -> DinnerState {
    guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw BackupError.notABackup }
    for key in ["guests", "dishes", "events"] {
        guard let list = root[key] as? [Any] else { throw BackupError.missing(key) }
        for r in list {
            guard let r = r as? [String: Any], r["id"] is String else { throw BackupError.noId(key) }
        }
    }
    let file = try JSONDecoder().decode(BackupRead.self, from: data)
    let deleted = (root["deleted"] as? [Any] ?? []).compactMap { item -> Tombstone? in
        guard let t = item as? [String: Any], let id = t["id"] as? String, let at = t["deletedAt"] as? String, !at.isEmpty else { return nil }
        return Tombstone(id: id, store: t["store"] as? String ?? "", deletedAt: at)
    }
    return DinnerState(guests: file.guests, recipes: file.dishes, events: file.events, deleted: deleted)
}

/// Writes a backup the web app can read too. Recipes go under "dishes", as the web app names them.
public func writeBackup(_ state: DinnerState, now: Date = Date()) throws -> Data {
    let file = BackupFile(app: "done-like-dinner", version: 1, exportedAt: isoTimestamp(now), guests: state.guests,
                          dishes: state.recipes, events: state.events, deleted: state.deleted)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(file)
}

// MARK: - recipe files (made from scanned recipe pages)

public struct RecipeImportItem: Equatable, Sendable, Identifiable {
    public let recipe: Recipe
    /// The recipe already in the app with the same name, which this one updates.
    public let existing: Recipe?
    public var id: String { recipe.id }
}

/// Reads a recipe file — a list of recipes, or { "recipes": [...] } — and works out for each one
/// whether it is new or updates a recipe already in the app (matched by name).
public func planRecipeImport(_ state: DinnerState, _ data: Data) throws -> [RecipeImportItem] {
    let root = try? JSONSerialization.jsonObject(with: data)
    let listObject: Any? = (root as? [Any]) ?? (root as? [String: Any])?["recipes"]
    guard let list = listObject as? [Any], !list.isEmpty else { throw BackupError.noRecipes }
    let live = state.recipes.filter { !$0.archived }
    return try list.map { raw in
        guard var dict = raw as? [String: Any] else { throw BackupError.recipeWithoutName }
        dict.removeValue(forKey: "id") // always a new id; matching is by name
        let json = try JSONSerialization.data(withJSONObject: dict)
        let recipe = try JSONDecoder().decode(Recipe.self, from: json)
        if recipe.name.isEmpty { throw BackupError.recipeWithoutName }
        return RecipeImportItem(recipe: recipe, existing: findByName(live, recipe.name))
    }
}

/// Applies an imported recipe card onto an existing recipe: card fields win where the card has a value,
/// and the recipe keeps its id, author, history and anything the card leaves blank.
public func applyRecipe(_ existing: Recipe, _ card: Recipe) -> Recipe {
    var out = existing
    func take(_ v: String, _ path: WritableKeyPath<Recipe, String>) { if !v.isEmpty { out[keyPath: path] = v } }
    take(card.name, \.name)
    take(card.course, \.course)
    take(card.category, \.category)
    take(card.mainIngredient, \.mainIngredient)
    take(card.prep, \.prep)
    take(card.cook, \.cook)
    take(card.total, \.total)
    take(card.instructions, \.instructions)
    take(card.cuisine, \.cuisine)
    take(card.source, \.source)
    take(card.notes, \.notes)
    if card.style != 0 { out.style = card.style }
    if card.complexity != 0 { out.complexity = card.complexity }
    if card.stars != 0 { out.stars = card.stars }
    if !card.ingredients.isEmpty { out.ingredients = card.ingredients }
    return out.normalized()
}
