import Foundation

// The recipe index, as in the back of the printed cookbook.

/// "1:45" → 105 minutes; blank or unreadable → nil.
public func totalMinutes(_ dish: Recipe) -> Int? { minutes(fromCardTime: dish.total) }

public func minutes(fromCardTime text: String) -> Int? {
    let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
    guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]), !parts[0].isEmpty, (1...2).contains(parts[1].count),
          parts[0].allSatisfy(\.isNumber), parts[1].allSatisfy(\.isNumber) else { return nil }
    return h * 60 + m
}

public enum IndexMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case category, cuisine, stars, quick, az
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .category: return "By category & time"
        case .cuisine: return "By cooking style"
        case .stars: return "Best rated"
        case .quick: return "Under 30 minutes"
        case .az: return "A–Z"
        }
    }
}

public struct DishFilters: Equatable, Codable, Sendable {
    public var q: String = ""
    public var category: String = ""
    public var course: String = ""
    public var cuisine: String = ""
    public var style: Int = 0
    public var complexity: Int = 0
    public var minStars: Double = 0
    public var maxMinutes: Int = 0
    /// The name a recipe is credited to; "" means recipes with no name, nil means anyone.
    public var addedBy: String?

    public init(q: String = "", category: String = "", course: String = "", cuisine: String = "", style: Int = 0,
                complexity: Int = 0, minStars: Double = 0, maxMinutes: Int = 0, addedBy: String? = nil) {
        self.q = q
        self.category = category
        self.course = course
        self.cuisine = cuisine
        self.style = style
        self.complexity = complexity
        self.minStars = minStars
        self.maxMinutes = maxMinutes
        self.addedBy = addedBy
    }

    /// Filters other than the search text.
    public var activeCount: Int {
        [!category.isEmpty, !course.isEmpty, !cuisine.isEmpty, style != 0, complexity != 0, minStars != 0, maxMinutes != 0, addedBy != nil].filter { $0 }.count
    }

    public func cleared() -> DishFilters { DishFilters(q: q) }
}

private func catRank(_ c: String) -> Int { categories.firstIndex(of: c) ?? categories.count }

private func byTime(_ a: Recipe, _ b: Recipe) -> Int {
    switch (totalMinutes(a), totalMinutes(b)) {
    case (nil, nil): return 0
    case (nil, _): return 1
    case (_, nil): return -1
    case let (x?, y?): return x - y
    }
}

private func byName(_ a: Recipe, _ b: Recipe) -> Int {
    switch nameOrder(a.name, b.name) {
    case .orderedAscending: return -1
    case .orderedDescending: return 1
    case .orderedSame: return 0
    }
}

public func filterDishes(_ dishes: [Recipe], _ f: DishFilters = DishFilters()) -> [Recipe] {
    let q = norm(f.q)
    let addedBy = f.addedBy.map(creditKey)
    return dishes.filter { d in
        if !q.isEmpty && !norm(([d.name, d.mainIngredient, d.cuisine, d.source, d.course] + d.ingredients).joined(separator: " ")).contains(q) { return false }
        if !f.category.isEmpty && d.category != f.category { return false }
        if !f.course.isEmpty && d.course != f.course { return false }
        if !f.cuisine.isEmpty && d.cuisine != f.cuisine { return false }
        if let addedBy, creditKey(d.credit) != addedBy { return false }
        if f.style != 0 && d.style != f.style { return false }
        if f.complexity != 0 && d.complexity != f.complexity { return false }
        if f.minStars != 0 && d.stars < f.minStars { return false }
        // A recipe with no time listed is never excluded by a time limit.
        if f.maxMinutes != 0, let t = totalMinutes(d), t > f.maxMinutes { return false }
        return true
    }
}

public struct IndexGroup: Equatable, Sendable, Identifiable {
    public let heading: String
    public let items: [Recipe]
    public var id: String { heading }
}

/// The groups for the chosen index, each sorted the way the printed index is.
public func buildIndex(_ dishes: [Recipe], mode: IndexMode = .category, filters: DishFilters = DishFilters()) -> [IndexGroup] {
    var f = filters
    if mode == .quick { f.maxMinutes = min(f.maxMinutes == 0 ? 30 : f.maxMinutes, 30) }
    let items = filterDishes(dishes, f)
    if mode == .az { return items.isEmpty ? [] : [IndexGroup(heading: "", items: items.stableSorted { byName($0, $1) < 0 })] }

    let groupKey: (Recipe) -> String = mode == .cuisine
        ? { $0.cuisine.isEmpty ? "No cooking style" : $0.cuisine }
        : { $0.category.isEmpty ? "No category" : $0.category }
    var order: [String] = []
    var groups: [String: [Recipe]] = [:]
    for d in items {
        let k = groupKey(d)
        if groups[k] == nil { order.append(k) }
        groups[k, default: []].append(d)
    }
    let within: (Recipe, Recipe) -> Int
    switch mode {
    case .category, .quick: within = { let t = byTime($0, $1); return t != 0 ? t : byName($0, $1) }
    case .stars: within = { $0.stars != $1.stars ? ($0.stars > $1.stars ? -1 : 1) : byName($0, $1) }
    case .cuisine: within = { let c = catRank($0.category) - catRank($1.category); return c != 0 ? c : byName($0, $1) }
    case .az: within = byName
    }
    let headings = order.stableSorted { a, b in
        mode == .cuisine ? nameLess(a, b) : catRank(a) < catRank(b)
    }
    return headings.map { IndexGroup(heading: $0, items: groups[$0]!.stableSorted { within($0, $1) < 0 }) }
}

/// The printed heading for a group: "Entrée" → "Entrées".
public func indexHeading(_ heading: String, mode: IndexMode) -> String {
    mode == .cuisine ? heading : categoryHeadings[heading] ?? heading
}

// MARK: - sorting by a column of the index table

public enum SortColumn: String, CaseIterable, Codable, Sendable, Identifiable {
    case name, mainIngredient, total, style, complexity, category, stars
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .name: return "Name"
        case .mainIngredient: return "Main ingredient"
        case .total: return "Total"
        case .style: return "Style"
        case .complexity: return "Complexity"
        case .category: return "Category"
        case .stars: return "Stars"
        }
    }
    /// Which way the first tap sorts.
    public var firstAscending: Bool { self != .stars }
}

public struct ColumnSort: Equatable, Codable, Sendable {
    public var column: SortColumn
    public var ascending: Bool
    public init(column: SortColumn, ascending: Bool) {
        self.column = column
        self.ascending = ascending
    }

    /// Tapping a column: first tap sorts its natural way, the next reverses it.
    public static func tapped(_ column: SortColumn, current: ColumnSort?) -> ColumnSort {
        if let current, current.column == column {
            return ColumnSort(column: column, ascending: !current.ascending)
        }
        return ColumnSort(column: column, ascending: column.firstAscending)
    }
}

private enum SortValue {
    case text(String), number(Double)
}

/// Sorts one group of the index by a column. Blank values always go last; ties fall back to name.
public func sortDishes(_ items: [Recipe], by column: SortColumn, ascending: Bool = true) -> [Recipe] {
    let value: (Recipe) -> SortValue? = {
        switch column {
        case .name: let n = norm($0.name); return n.isEmpty ? nil : .text(n)
        case .mainIngredient: let n = norm($0.mainIngredient); return n.isEmpty ? nil : .text(n)
        case .total: return totalMinutes($0).map { .number(Double($0)) }
        case .style: return $0.style == 0 ? nil : .number(Double($0.style))
        case .complexity: return $0.complexity == 0 ? nil : .number(Double($0.complexity))
        case .category: return categories.contains($0.category) ? .number(Double(catRank($0.category))) : nil
        case .stars: return $0.stars == 0 ? nil : .number($0.stars)
        }
    }
    let sign = ascending ? 1 : -1
    return items.stableSorted { a, b in
        let va = value(a), vb = value(b)
        guard let va, let vb else {
            if (va == nil) != (vb == nil) { return va != nil } // the one with a value goes first
            return byName(a, b) < 0
        }
        let c: Int
        switch (va, vb) {
        case let (.text(x), .text(y)): c = x < y ? -1 : (x > y ? 1 : 0)
        case let (.number(x), .number(y)): c = x < y ? -1 : (x > y ? 1 : 0)
        default: c = 0
        }
        return c != 0 ? sign * c < 0 : byName(a, b) < 0
    }
}
