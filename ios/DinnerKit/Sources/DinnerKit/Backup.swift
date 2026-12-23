import Foundation

public enum BackupError: Error, LocalizedError, Equatable {
    case notOurs
    case unreadable(String)
    case noId(String)
    case nothingInside
    case creditsForMissingRecipes
    case recipeWithoutName

    public var errorDescription: String? {
        switch self {
        case .notOurs: return "This isn’t a Done Like Dinner recipe or backup file. Nothing was imported."
        case .unreadable(let k): return "The “\(k)” part of this file can’t be read. Nothing was imported."
        case .noId(let k): return "A record in “\(k)” has no id. Nothing was imported."
        case .nothingInside: return "There are no recipes, guests or dinners in this file. Nothing was imported."
        case .creditsForMissingRecipes:
            return "This file only says who added certain recipes, and none of those recipes are in the app. Nothing was imported."
        case .recipeWithoutName: return "A recipe in this file has no name. Nothing was imported."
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

/// Reads the backup part of a file from the web app or this app. A list that isn't there counts as empty;
/// throws on one that can't be used, and fills in missing fields.
public func readBackup(_ data: Data) throws -> DinnerState {
    guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw BackupError.notOurs }
    return try readBackup(root)
}

func readBackup(_ root: [String: Any]) throws -> DinnerState {
    var lists: [String: Any] = [:]
    for key in ["guests", "dishes", "events"] {
        let list = try listIn(root, key)
        for r in list {
            guard let r = r as? [String: Any], r["id"] is String else { throw BackupError.noId(key) }
        }
        lists[key] = list
    }
    let file = try JSONDecoder().decode(BackupRead.self, from: JSONSerialization.data(withJSONObject: lists))
    let deleted = (root["deleted"] as? [Any] ?? []).compactMap { item -> Tombstone? in
        guard let t = item as? [String: Any], let id = t["id"] as? String, let at = t["deletedAt"] as? String, !at.isEmpty else { return nil }
        return Tombstone(id: id, store: t["store"] as? String ?? "", deletedAt: at)
    }
    return DinnerState(guests: file.guests, recipes: file.dishes, events: file.events, deleted: deleted)
}

/// A named list in a file: empty when it isn't there, an error when it's something other than a list.
func listIn(_ root: [String: Any], _ key: String) throws -> [Any] {
    guard let value = root[key], !(value is NSNull) else { return [] }
    guard let list = value as? [Any] else { throw BackupError.unreadable(key) }
    return list
}

/// Writes a backup the web app can read too. Recipes go under "dishes", as the web app names them.
public func writeBackup(_ state: DinnerState, now: Date = Date()) throws -> Data {
    let file = BackupFile(app: "done-like-dinner", version: 1, exportedAt: isoTimestamp(now), guests: state.guests,
                          dishes: state.recipes, events: state.events, deleted: state.deleted)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(file)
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
