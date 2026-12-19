import Foundation

// Histories, the planning check, favourites and the shopping list: the web app's planning helpers.

public func sortEventsDesc(_ events: [DinnerEvent]) -> [DinnerEvent] {
    events.stableSorted { $0.date > $1.date }
}

public func sortEventsAsc(_ events: [DinnerEvent]) -> [DinnerEvent] {
    events.stableSorted { $0.date < $1.date }
}

/// Every dinner a guest came to, newest first.
public func guestHistory(_ state: DinnerState, guestId: String, excluding excludeEventId: String? = nil) -> [DinnerEvent] {
    sortEventsDesc(state.events.filter { $0.id != excludeEventId && $0.guestIds.contains(guestId) })
}

public struct DishServing: Equatable, Sendable {
    public let event: DinnerEvent
    public let entry: MenuEntry
    public let guests: [Guest]
    public let otherDishes: [Recipe]
}

/// Every time a dish was served: when, to whom, and what else was on the menu.
public func dishHistory(_ state: DinnerState, dishId: String) -> [DishServing] {
    sortEventsDesc(state.events.filter { $0.dishes.contains { $0.dishId == dishId } }).map { event in
        DishServing(
            event: event,
            entry: event.dishes.first { $0.dishId == dishId }!,
            guests: event.guestIds.compactMap(state.guest),
            otherDishes: event.dishes.filter { $0.dishId != dishId }.compactMap { state.recipe($0.dishId) }
        )
    }
}

// MARK: - allergy / dislike check

public struct Conflict: Equatable, Hashable, Sendable {
    public enum Kind: String, Sendable { case allergy, dislike }
    public let kind: Kind
    public let term: String
}

/// Which of a guest's allergies/dislikes appear in a dish's name, main ingredient or listed ingredients.
public func dishConflicts(_ guest: Guest, _ dish: Recipe) -> [Conflict] {
    let haystacks = [dish.name, dish.mainIngredient] + dish.ingredients
    var out: [Conflict] = []
    for (kind, terms) in [(Conflict.Kind.allergy, guest.allergies), (.dislike, guest.dislikes)] {
        for term in terms where haystacks.contains(where: { termMatches(term, $0) }) {
            out.append(Conflict(kind: kind, term: term))
        }
    }
    return out
}

public func isFavorite(_ guest: Guest, _ dishId: String) -> Bool { guest.favorites.contains(dishId) }

/// Events (newest first, excluding one event) where this guest was served this dish.
public func servedEvents(_ state: DinnerState, guestId: String, dishId: String, excluding excludeEventId: String? = nil) -> [DinnerEvent] {
    sortEventsDesc(state.events.filter {
        $0.id != excludeEventId && $0.guestIds.contains(guestId) && $0.dishes.contains { $0.dishId == dishId }
    })
}

/// Makes a dish a favourite of every listed guest, or removes it from all of them. Returns only the guests that changed.
public func setFavorite(_ guests: [Guest], dishId: String, on: Bool) -> [Guest] {
    guests.filter { isFavorite($0, dishId) != on }.map { g in
        var g = g
        g.favorites = on ? g.favorites + [dishId] : g.favorites.filter { $0 != dishId }
        return g
    }
}

public struct ServedFlag: Equatable, Sendable {
    public let guest: Guest
    public let dish: Recipe
    /// Past dinners where this guest had this dish, newest first.
    public let events: [DinnerEvent]
    public let favorite: Bool
}

public struct GuestConflict: Equatable, Hashable, Sendable {
    public let guest: Guest
    public let dish: Recipe
    public let kind: Conflict.Kind
    public let term: String
}

public struct PlanningCheck: Equatable, Sendable {
    public var served: [ServedFlag]
    public var conflicts: [GuestConflict]

    public var isEmpty: Bool { served.isEmpty && conflicts.isEmpty }
    public var allergies: [GuestConflict] { conflicts.filter { $0.kind == .allergy } }
    public var dislikes: [GuestConflict] { conflicts.filter { $0.kind == .dislike } }
}

/// The planning check: for the draft event's guests × dishes, report dishes each guest has been served before
/// (or loves), and dishes that hit a guest's allergy or dislike.
public func autocheck(_ state: DinnerState, _ draft: DinnerEvent) -> PlanningCheck {
    let guests = draft.guestIds.compactMap(state.guest)
    let dishes = draft.dishes.compactMap { state.recipe($0.dishId) }
    var served: [ServedFlag] = []
    var conflicts: [GuestConflict] = []
    for dish in dishes {
        for guest in guests {
            let past = servedEvents(state, guestId: guest.id, dishId: dish.id, excluding: draft.id)
            let favorite = isFavorite(guest, dish.id)
            if !past.isEmpty || favorite { served.append(ServedFlag(guest: guest, dish: dish, events: past, favorite: favorite)) }
            for c in dishConflicts(guest, dish) {
                conflicts.append(GuestConflict(guest: guest, dish: dish, kind: c.kind, term: c.term))
            }
        }
    }
    return PlanningCheck(served: served, conflicts: conflicts)
}

public struct Suitability: Equatable, Sendable {
    public struct Favorite: Equatable, Sendable {
        public let guest: Guest
        public let events: [DinnerEvent]
    }
    /// Guests at this event who have had the dish before.
    public let servedTo: [Guest]
    public let conflicts: [GuestConflict]
    public let favOf: [Favorite]
}

/// For each dish: which of the event's guests have had it before, allergy/dislike clashes, and whose favourite it is.
public func dishSuitability(_ state: DinnerState, _ event: DinnerEvent) -> [String: Suitability] {
    let guests = event.guestIds.compactMap(state.guest)
    let past = state.events.filter { $0.id != event.id }
    var out: [String: Suitability] = [:]
    for dish in state.recipes {
        let servedTo = guests.filter { g in past.contains { $0.guestIds.contains(g.id) && $0.dishes.contains { $0.dishId == dish.id } } }
        let conflicts = guests.flatMap { g in dishConflicts(g, dish).map { GuestConflict(guest: g, dish: dish, kind: $0.kind, term: $0.term) } }
        let favOf = guests.filter { isFavorite($0, dish.id) }
            .map { Suitability.Favorite(guest: $0, events: servedEvents(state, guestId: $0.id, dishId: dish.id, excluding: event.id)) }
        out[dish.id] = Suitability(servedTo: servedTo, conflicts: conflicts, favOf: favOf)
    }
    return out
}

// MARK: - dates as text

/// Today's date as "YYYY-MM-DD" in the device's time zone.
public func isoDay(_ date: Date = Date(), calendar: Calendar = .current) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
}

/// A dinner dated after today is planned, and doesn't count as a visit yet.
public func isPlanned(_ event: DinnerEvent, today: String) -> Bool { event.date > today }

/// The most recent event that has actually happened.
public func lastPast(_ events: [DinnerEvent], today: String) -> DinnerEvent? {
    events.first { !isPlanned($0, today: today) }
}

/// Courses in menu order, unknown courses last.
public func courseRank(_ course: String?) -> Int {
    courses.firstIndex(of: course ?? "") ?? courses.count
}

/// The menu sorted by course, the way it's served.
public func sortedMenu(_ state: DinnerState, _ event: DinnerEvent) -> [MenuEntry] {
    event.dishes.stableSorted { courseRank(state.recipe($0.dishId)?.course) < courseRank(state.recipe($1.dishId)?.course) }
}

/// The next dinner on or after today, soonest first.
public func upcomingEvents(_ state: DinnerState, today: String) -> [DinnerEvent] {
    sortEventsAsc(state.events.filter { $0.date >= today })
}

// MARK: - shopping list

/// A line like "GLAZE:" or "DIPPING THINGS:" is a heading on the card, not something to buy.
public func isIngredientHeading(_ line: String) -> Bool {
    line.trimmingCharacters(in: .whitespaces).hasSuffix(":") && line == line.uppercased()
}

public struct ShoppingLine: Equatable, Sendable, Identifiable {
    public let key: String
    public let text: String
    public let heading: Bool
    public var id: String { key }
}

public struct ShoppingGroup: Equatable, Sendable, Identifiable {
    public let dish: Recipe
    public let lines: [ShoppingLine]
    public var id: String { dish.id }
}

/// Shopping list items for an event, grouped by dish in menu order. Each item has a stable key so
/// "already have it" ticks survive edits elsewhere.
public func shoppingList(_ state: DinnerState, _ event: DinnerEvent) -> [ShoppingGroup] {
    event.dishes.compactMap { state.recipe($0.dishId) }.map { dish in
        ShoppingGroup(dish: dish, lines: dish.ingredients.enumerated().map { i, text in
            ShoppingLine(key: "\(dish.id)|\(i)|\(norm(text))", text: text, heading: isIngredientHeading(text))
        })
    }
}

/// What's left to buy, as plain text for Notes, Messages or Reminders.
public func shoppingText(_ state: DinnerState, _ event: DinnerEvent, have: Set<String>) -> String {
    var parts: [String] = []
    for group in shoppingList(state, event) {
        var need: [String] = []
        var pendingHeading: String?
        for line in group.lines {
            if line.heading { pendingHeading = line.text; continue }
            if have.contains(line.key) { continue }
            if let h = pendingHeading {
                need.append("  \(h)")
                pendingHeading = nil
            }
            need.append("  ☐ \(line.text)")
        }
        if !need.isEmpty { parts.append("\(group.dish.name)\n\(need.joined(separator: "\n"))") }
    }
    return parts.joined(separator: "\n\n")
}

public func remainingToBuy(_ state: DinnerState, _ event: DinnerEvent) -> Int {
    let have = Set(event.have)
    return shoppingList(state, event).reduce(0) { n, g in n + g.lines.filter { !$0.heading && !have.contains($0.key) }.count }
}
