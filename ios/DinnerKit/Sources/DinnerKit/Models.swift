import Foundation

// The records match the web app's backup format field for field, so a backup made there loads here
// and a backup made here loads there. Decoding is forgiving (missing keys, numbers stored as strings),
// exactly like the web app's validateBackup/normalizeDish.

public let courses = ["Cocktail / appetizer", "Starter", "Soup", "Salad", "Main", "Side", "Cheese", "Dessert", "Sauces & Dressings"]

/// The recipe-card categories, matching the chef's printed recipe pages (numbered 1–8 on the card).
public let categories = ["Appy", "Pasta", "Starch", "Entrée", "Veggie", "Dessert", "Snack", "Other"]

/// Group names as printed in the cookbook's index pages.
public let categoryHeadings: [String: String] = [
    "Appy": "Appetizers", "Pasta": "Pastas", "Starch": "Other Starches (rice & potato dishes)", "Entrée": "Entrées",
    "Veggie": "Veggie Dishes", "Dessert": "Desserts", "Snack": "Snacks", "Other": "Other Stuff (sauces & things)",
]

public let styles: [Int: String] = [1: "Plain", 2: "Day to day", 3: "Elegant"]
public let complexities: [Int: String] = [1: "Simple", 2: "A bit of work", 3: "Whoa, nellie!"]

public enum Reception: String, CaseIterable, Codable, Sendable {
    case none = ""
    case hit, ok, miss

    public var label: String {
        switch self {
        case .none: return ""
        case .hit: return "Loved it"
        case .ok: return "Fine"
        case .miss: return "Fell flat"
        }
    }
}

/// A record that syncs and merges: it has an id and is stamped with the time of its last edit.
public protocol DinnerRecord: Identifiable, Equatable, Codable, Sendable where ID == String {
    var id: String { get set }
    var updatedAt: String? { get set }
}

public protocol Named {
    var name: String { get }
}

// MARK: - Guest (private to each person)

public struct Guest: DinnerRecord, Named, Hashable {
    public var id: String
    public var name: String
    public var drinks: String
    public var likes: String
    public var dislikes: [String]
    public var allergies: [String]
    public var notes: String
    /// Recipe ids this guest loves.
    public var favorites: [String]
    public var updatedAt: String?

    public init(id: String = newId(), name: String, drinks: String = "", likes: String = "", dislikes: [String] = [],
                allergies: [String] = [], notes: String = "", favorites: [String] = [], updatedAt: String? = nil) {
        self.id = id
        self.name = name
        self.drinks = drinks
        self.likes = likes
        self.dislikes = dislikes
        self.allergies = allergies
        self.notes = notes
        self.favorites = favorites
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey { case id, name, drinks, likes, dislikes, allergies, notes, favorites, updatedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = c.lenientString(.name)
        drinks = c.lenientString(.drinks)
        likes = c.lenientString(.likes)
        dislikes = c.lenientList(.dislikes, splitOn: ",;\n")
        allergies = c.lenientList(.allergies, splitOn: ",;\n")
        notes = c.lenientString(.notes)
        favorites = c.lenientList(.favorites, splitOn: ",")
        updatedAt = c.optionalString(.updatedAt)
    }
}

// MARK: - Recipe (shared with the family; the web app calls it a "dish")

public struct Recipe: DinnerRecord, Named, Hashable {
    public var id: String
    public var name: String
    public var course: String
    public var category: String
    public var mainIngredient: String
    /// 1–3, 0 when not set.
    public var style: Int
    /// 1–3, 0 when not set.
    public var complexity: Int
    /// Times as written on the card, "H:MM".
    public var prep: String
    public var cook: String
    public var total: String
    public var ingredients: [String]
    public var instructions: String
    /// "Cooking style" on the card.
    public var cuisine: String
    public var source: String
    /// 0.5–5 in halves, 0 when not rated.
    public var stars: Double
    public var notes: String
    public var updatedAt: String?

    // Shared-recipe fields (not in the web app). The author is the only person who can change it.
    public var authorID: String?
    /// Who the recipe came from, shown as "Added by". Not always the author: see Credits.swift.
    public var authorName: String?
    /// Removed by its author. Kept so past dinners still show the dish's name.
    public var archived: Bool

    public init(id: String = newId(), name: String = "", course: String = "", category: String = "", mainIngredient: String = "",
                style: Int = 0, complexity: Int = 0, prep: String = "", cook: String = "", total: String = "",
                ingredients: [String] = [], instructions: String = "", cuisine: String = "", source: String = "",
                stars: Double = 0, notes: String = "", updatedAt: String? = nil, authorID: String? = nil,
                authorName: String? = nil, archived: Bool = false) {
        self.id = id
        self.name = name
        self.course = course
        self.category = category
        self.mainIngredient = mainIngredient
        self.style = style
        self.complexity = complexity
        self.prep = prep
        self.cook = cook
        self.total = total
        self.ingredients = ingredients
        self.instructions = instructions
        self.cuisine = cuisine
        self.source = source
        self.stars = stars
        self.notes = notes
        self.updatedAt = updatedAt
        self.authorID = authorID
        self.authorName = authorName
        self.archived = archived
    }

    enum CodingKeys: String, CodingKey {
        case id, name, course, category, mainIngredient, style, complexity, prep, cook, total, ingredients, instructions,
             cuisine, source, stars, notes, updatedAt, authorID, authorName, archived
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.optionalString(.id) ?? newId()
        name = c.lenientString(.name)
        course = c.lenientString(.course)
        category = c.lenientString(.category)
        mainIngredient = c.lenientString(.mainIngredient)
        style = Int(c.lenientNumber(.style).rounded())
        complexity = Int(c.lenientNumber(.complexity).rounded())
        prep = c.lenientString(.prep)
        cook = c.lenientString(.cook)
        total = c.lenientString(.total)
        ingredients = c.lenientList(.ingredients, splitOn: "\n")
        instructions = c.lenientString(.instructions)
        cuisine = c.lenientString(.cuisine)
        source = c.lenientString(.source)
        stars = c.lenientNumber(.stars)
        notes = c.lenientString(.notes)
        updatedAt = c.optionalString(.updatedAt)
        authorID = c.optionalString(.authorID)
        authorName = c.optionalString(.authorName)
        archived = (try? c.decode(Bool.self, forKey: .archived)) ?? false
        self = normalized()
    }

    /// Fills in and coerces recipe fields, so older records and imported files look alike (the web app's normalizeDish).
    public func normalized() -> Recipe {
        var out = self
        let trim = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        out.name = trim(name)
        out.ingredients = ingredients.map(trim).filter { !$0.isEmpty }
        out.style = (1...3).contains(style) ? style : 0
        out.complexity = (1...3).contains(complexity) ? complexity : 0
        let halves = (stars * 2).rounded() / 2
        out.stars = halves >= 0.5 && halves <= 5 ? halves : 0
        if course == "Other" { out.course = "Sauces & Dressings" } // renamed course
        if !categories.contains(category) {
            if let n = Double(trim(category)), n >= 1, n <= 8, n == n.rounded() { out.category = categories[Int(n) - 1] } else { out.category = "" }
        }
        out.course = trim(out.course)
        out.mainIngredient = trim(mainIngredient)
        out.prep = trim(prep)
        out.cook = trim(cook)
        out.total = trim(total)
        out.instructions = trim(instructions)
        out.cuisine = trim(cuisine)
        out.source = trim(source)
        out.notes = trim(notes)
        return out
    }

    public var categoryNumber: Int? { categories.firstIndex(of: category).map { $0 + 1 } }
}

// MARK: - Dinner event (private to each person)

public struct MenuEntry: Codable, Equatable, Hashable, Sendable {
    public var dishId: String
    public var reception: Reception
    public var note: String

    public init(dishId: String, reception: Reception = .none, note: String = "") {
        self.dishId = dishId
        self.reception = reception
        self.note = note
    }

    enum CodingKeys: String, CodingKey { case dishId, reception, note }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dishId = c.lenientString(.dishId)
        reception = Reception(rawValue: c.lenientString(.reception)) ?? .none
        note = c.lenientString(.note)
    }
}

public struct DinnerEvent: DinnerRecord, Hashable {
    public var id: String
    /// "YYYY-MM-DD", compared as text like the web app.
    public var date: String
    /// "HH:mm", or "" for no time.
    public var time: String
    public var title: String
    public var guestIds: [String]
    public var dishes: [MenuEntry]
    public var beverages: String
    public var worked: String
    public var didnt: String
    public var notes: String
    /// Shopping-list keys ticked as "already have".
    public var have: [String]
    public var updatedAt: String?

    public init(id: String = newId(), date: String, time: String = "", title: String = "", guestIds: [String] = [],
                dishes: [MenuEntry] = [], beverages: String = "", worked: String = "", didnt: String = "", notes: String = "",
                have: [String] = [], updatedAt: String? = nil) {
        self.id = id
        self.date = date
        self.time = time
        self.title = title
        self.guestIds = guestIds
        self.dishes = dishes
        self.beverages = beverages
        self.worked = worked
        self.didnt = didnt
        self.notes = notes
        self.have = have
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey { case id, date, time, title, guestIds, dishes, beverages, worked, didnt, notes, have, updatedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        date = c.lenientString(.date)
        time = c.lenientString(.time)
        title = c.lenientString(.title)
        guestIds = c.lenientList(.guestIds, splitOn: ",")
        dishes = (try? c.decode([MenuEntry].self, forKey: .dishes)) ?? []
        beverages = c.lenientString(.beverages)
        worked = c.lenientString(.worked)
        didnt = c.lenientString(.didnt)
        notes = c.lenientString(.notes)
        have = c.lenientList(.have, splitOn: "\n")
        updatedAt = c.optionalString(.updatedAt)
    }

    // Swift's synthesized encode would write `have` and `time` even when empty; that's fine and the web app reads them.
}

/// A note of a deletion, so merging a backup from elsewhere doesn't bring the record back.
public struct Tombstone: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var store: String
    public var deletedAt: String

    public init(id: String, store: String, deletedAt: String) {
        self.id = id
        self.store = store
        self.deletedAt = deletedAt
    }
}

/// Everything one person sees: their own guests and events, plus the family's recipes.
public struct DinnerState: Equatable, Sendable {
    public var guests: [Guest]
    public var recipes: [Recipe]
    public var events: [DinnerEvent]
    public var deleted: [Tombstone]

    public init(guests: [Guest] = [], recipes: [Recipe] = [], events: [DinnerEvent] = [], deleted: [Tombstone] = []) {
        self.guests = guests
        self.recipes = recipes
        self.events = events
        self.deleted = deleted
    }

    public func guest(_ id: String) -> Guest? { guests.first { $0.id == id } }
    public func recipe(_ id: String) -> Recipe? { recipes.first { $0.id == id } }
    public func event(_ id: String) -> DinnerEvent? { events.first { $0.id == id } }
}

// MARK: - ids and timestamps

public func newId() -> String { UUID().uuidString.lowercased() }

/// ISO 8601 with milliseconds in UTC, like JavaScript's toISOString(), so stamps from both apps compare as text.
public func isoTimestamp(_ date: Date = Date()) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    f.timeZone = TimeZone(identifier: "UTC")
    return f.string(from: date)
}

// MARK: - forgiving decoding

extension KeyedDecodingContainer {
    func optionalString(_ key: Key) -> String? {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let n = try? decodeIfPresent(Double.self, forKey: key) { return n == n.rounded() ? String(Int(n)) : String(n) }
        return nil
    }

    func lenientString(_ key: Key) -> String { optionalString(key) ?? "" }

    func lenientNumber(_ key: Key) -> Double {
        if let n = try? decodeIfPresent(Double.self, forKey: key) { return n }
        if let s = try? decodeIfPresent(String.self, forKey: key), let n = Double(s.trimmingCharacters(in: .whitespaces)) { return n }
        return 0
    }

    /// An array of strings, or a single string split into items (older or hand-made files).
    func lenientList(_ key: Key, splitOn separators: String) -> [String] {
        if let list = try? decodeIfPresent([String].self, forKey: key) { return list }
        if let s = try? decodeIfPresent(String.self, forKey: key) {
            return s.split(whereSeparator: { separators.contains($0) })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        return []
    }
}
