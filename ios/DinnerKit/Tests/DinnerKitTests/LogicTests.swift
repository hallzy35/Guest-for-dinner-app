import XCTest
@testable import DinnerKit

// Ported from the web app's test/logic.test.js, test/planning.test.js and test/favorites.test.js.

func R(_ id: String, _ name: String, course: String = "", ingredients: [String] = [], main: String = "") -> Recipe {
    Recipe(id: id, name: name, course: course, mainIngredient: main, ingredients: ingredients)
}

func E(_ id: String, _ date: String, _ guests: [String], _ dishes: [String], title: String = "", beverages: String = "",
       didnt: String = "", receptions: [Reception] = []) -> DinnerEvent {
    DinnerEvent(id: id, date: date, title: title, guestIds: guests,
                dishes: dishes.enumerated().map { MenuEntry(dishId: $1, reception: $0 < receptions.count ? receptions[$0] : .none) },
                beverages: beverages, didnt: didnt)
}

let logicState = DinnerState(
    guests: [
        Guest(id: "jane", name: "Jane Austen", drinks: "G&T", dislikes: ["mushrooms"]),
        Guest(id: "tom", name: "Tom Smith", drinks: "Red wine", likes: "chocolate", allergies: ["tree nuts", "shellfish"]),
        Guest(id: "ann", name: "Annabel Jones", notes: "Vegetarian"),
    ],
    recipes: [
        R("well", "Beef Wellington", course: "Main", ingredients: ["beef", "mushroom duxelles", "puff pastry"]),
        R("tart", "Lemon tart", course: "Dessert"),
        R("salad", "Pear & walnut salad", course: "Salad", ingredients: ["walnuts", "pear"]),
    ],
    events: [
        E("e1", "2024-03-12", ["jane", "tom"], ["well", "tart"], title: "Spring", beverages: "Chablis", receptions: [.hit, .ok]),
        E("e2", "2025-01-05", ["tom"], ["tart"], didnt: "Too much food"),
    ]
)

final class LogicTests: XCTestCase {
    func testNorm() {
        XCTAssertEqual(norm("  Crème Brûlée! "), "creme brulee")
        XCTAssertEqual(norm("G&T"), "g t")
        XCTAssertEqual(norm("Hors d'oeuvres"), "hors d oeuvres")
    }

    func testSuggestRanksPrefixFirstAndHonoursExclusions() {
        XCTAssertEqual(suggest(logicState.guests, "an").map(\.id), ["ann", "jane"])
        XCTAssertEqual(suggest(logicState.guests, "jo").map(\.id), ["ann"])
        XCTAssertEqual(suggest(logicState.guests, "a", excluding: ["ann"]).map(\.id), ["jane"])
    }

    func testGuestHistoryNewestFirst() {
        XCTAssertEqual(guestHistory(logicState, guestId: "tom").map(\.id), ["e2", "e1"])
    }

    func testDishHistoryReportsGuestsAndCompanions() {
        let h = dishHistory(logicState, dishId: "well")
        XCTAssertEqual(h.count, 1)
        XCTAssertEqual(h[0].guests.map(\.id), ["jane", "tom"])
        XCTAssertEqual(h[0].otherDishes.map(\.id), ["tart"])
    }

    func testTermMatchesToleratesPlurals() {
        XCTAssertTrue(termMatches("mushrooms", "mushroom duxelles"))
        XCTAssertTrue(termMatches("tree nuts", "Tree nut praline"))
        XCTAssertFalse(termMatches("nuts", "nutmeg"))
        XCTAssertTrue(termMatches("walnut", "Pear & walnut salad"))
    }

    func testDishConflicts() {
        XCTAssertEqual(dishConflicts(logicState.guests[0], logicState.recipes[0]), [Conflict(kind: .dislike, term: "mushrooms")])
        XCTAssertEqual(dishConflicts(logicState.guests[1], logicState.recipes[0]), [])
    }

    func testAutocheckFlagsRepeatsAndIgnoresItself() {
        let draft = E("new", "2026-01-01", ["jane", "tom", "ann"], ["tart", "well"])
        let r = autocheck(logicState, draft)
        let pairs = r.served.map { "\($0.guest.id):\($0.dish.id):\($0.events.map(\.id).joined(separator: ","))" }.sorted()
        XCTAssertEqual(pairs, ["jane:tart:e1", "jane:well:e1", "tom:tart:e2,e1", "tom:well:e1"])
        XCTAssertEqual(r.conflicts.map { "\($0.guest.id):\($0.dish.id):\($0.kind.rawValue)" }, ["jane:well:dislike"])

        let selfCheck = autocheck(logicState, logicState.events[1])
        XCTAssertEqual(selfCheck.served.map { "\($0.guest.id):\($0.dish.id)" }, ["tom:tart"])
        XCTAssertEqual(selfCheck.served[0].events.map(\.id), ["e1"])
    }

    func testSearchCoversGuestsDishesAndNotes() {
        XCTAssertEqual(search(logicState, "tart").recipes.map(\.id), ["tart"])
        XCTAssertEqual(search(logicState, "g&t").guests.map(\.id), ["jane"])
        XCTAssertEqual(search(logicState, "chablis").events.map(\.id), ["e1"])
        XCTAssertEqual(search(logicState, "shellfish").guests.map(\.id), ["tom"])
        XCTAssertEqual(search(logicState, "too much").events.map(\.id), ["e2"])
    }

    func testSearchHidesArchivedRecipes() {
        var s = logicState
        s.recipes[1].archived = true
        XCTAssertEqual(search(s, "tart").recipes, [])
    }

    func testPlural() {
        XCTAssertEqual(plural(1, "visit"), "1 visit")
        XCTAssertEqual(plural(2, "dish"), "2 dishes")
        XCTAssertEqual(plural(0, "recipe"), "0 recipes")
    }

    // MARK: planning.test.js

    let planState = DinnerState(
        guests: [Guest(id: "jane", name: "Jane", allergies: ["shrimp"]), Guest(id: "tom", name: "Tom", dislikes: ["mushrooms"])],
        recipes: [
            R("cake", "Apple Spice Cake", ingredients: ["2 cups flour", "GLAZE:", "3 Tbsp brown sugar", "1 tsp vanilla"]),
            R("shrimp", "Poached Shrimp", ingredients: ["2 lbs shrimp", "1 bay leaf"]),
            R("risotto", "Mushroom Pasta", ingredients: ["1 pound fresh mushrooms"]),
            R("tart", "Lemon tart"),
        ],
        events: [E("past", "2020-01-01", ["tom"], ["tart"])]
    )

    func testSuitabilityFlagsRepeatsAndClashes() {
        let ev = E("new", "2026-01-01", ["jane", "tom"], ["shrimp", "cake"])
        let s = dishSuitability(planState, ev)
        XCTAssertEqual(s["tart"]!.servedTo.map(\.id), ["tom"])
        XCTAssertEqual(s["shrimp"]!.conflicts.map { [$0.guest.id, $0.kind.rawValue] }, [["jane", "allergy"]])
        XCTAssertEqual(s["risotto"]!.conflicts.map { [$0.guest.id, $0.kind.rawValue] }, [["tom", "dislike"]])
        XCTAssertEqual(s["cake"]!.servedTo.count + s["cake"]!.conflicts.count, 0)
    }

    func testIngredientHeadings() {
        XCTAssertTrue(isIngredientHeading("GLAZE:"))
        XCTAssertFalse(isIngredientHeading("juice of 1 lemon:"))
        XCTAssertFalse(isIngredientHeading("2 cups flour"))
    }

    func testShoppingTextSkipsWhatYouHave() {
        let ev = E("new", "2026-01-01", ["jane", "tom"], ["shrimp", "cake"])
        let cake = shoppingList(planState, ev).first { $0.dish.id == "cake" }!
        let vanilla = cake.lines.first { $0.text == "1 tsp vanilla" }!.key
        let sugar = cake.lines.first { $0.text == "3 Tbsp brown sugar" }!.key
        var t = shoppingText(planState, ev, have: [vanilla])
        XCTAssertTrue(t.contains("Poached Shrimp\n  ☐ 2 lbs shrimp\n  ☐ 1 bay leaf"))
        XCTAssertTrue(t.contains("GLAZE:\n  ☐ 3 Tbsp brown sugar"))
        XCTAssertFalse(t.contains("vanilla"))
        t = shoppingText(planState, ev, have: [vanilla, sugar])
        XCTAssertFalse(t.contains("GLAZE"))
        var withHave = ev
        withHave.have = [vanilla]
        XCTAssertEqual(remainingToBuy(planState, withHave), 4)
    }

    // MARK: favorites.test.js

    let favState = DinnerState(
        guests: [Guest(id: "jane", name: "Jane", favorites: ["pie"]), Guest(id: "tom", name: "Tom")],
        recipes: [R("pie", "Pecan Pie"), R("pie2", "Pecan pie (old)"), R("tart", "Lemon tart")],
        events: [E("a", "2024-03-01", ["jane"], ["pie"]), E("b", "2025-03-01", ["jane", "tom"], ["pie", "tart"])]
    )

    func testFavouritesInPlanningData() {
        let s = dishSuitability(favState, E("new", "2026-01-01", ["jane", "tom"], []))
        XCTAssertEqual(s["pie"]!.favOf.map(\.guest.id), ["jane"])
        XCTAssertEqual(s["pie"]!.favOf[0].events.map(\.id), ["b", "a"])
        XCTAssertEqual(s["tart"]!.favOf.count, 0)
    }

    func testAutocheckMarksFavourites() {
        var st = favState
        st.guests[1].favorites = ["pie2"]
        let r = autocheck(st, E("new", "2026-01-01", ["jane", "tom"], ["pie", "tart", "pie2"]))
        let flags = r.served.map { "\($0.guest.id) \($0.dish.id) \($0.favorite) \($0.events.count)" }
        XCTAssertEqual(flags, ["jane pie true 2", "tom pie false 1", "jane tart false 1", "tom tart false 1", "tom pie2 true 0"])
    }

    func testSetFavoriteReturnsOnlyChanges() {
        XCTAssertEqual(setFavorite(favState.guests, dishId: "pie", on: true).map { "\($0.id):\($0.favorites)" }, ["tom:[\"pie\"]"])
        XCTAssertEqual(setFavorite(favState.guests, dishId: "pie", on: false).map { "\($0.id):\($0.favorites)" }, ["jane:[]"])
    }

    func testMergingKeepsFavouritesPointingAtSurvivors() throws {
        var st = favState
        st.guests[1].favorites = ["pie2"]
        let d = try mergeDishes(st, keep: "pie", drop: "pie2")
        XCTAssertEqual(d.guests.map { "\($0.id):\($0.favorites)" }, ["tom:[\"pie\"]"])
        let g = try mergeGuests(st, keep: "jane", drop: "tom")
        XCTAssertEqual(g.guest.favorites, ["pie", "pie2"])
    }

    func testSortedMenuByCourse() {
        let s = DinnerState(recipes: [R("d", "Tart", course: "Dessert"), R("m", "Lamb", course: "Main"), R("x", "Mystery"), R("s", "Soup", course: "Soup")])
        let ev = E("e", "2026-01-01", [], ["d", "x", "m", "s"])
        XCTAssertEqual(sortedMenu(s, ev).map(\.dishId), ["s", "m", "d", "x"])
    }
}
