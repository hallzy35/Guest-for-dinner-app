import XCTest
@testable import DinnerKit

// Ported from test/index.test.js and test/features.test.js, plus the new scanning and Siri text.

final class IndexAndTextTests: XCTestCase {
    func D(_ name: String, _ category: String, _ total: String, _ stars: Double, _ cuisine: String, style: Int = 0) -> Recipe {
        Recipe(id: name, name: name, category: category, style: style, total: total, cuisine: cuisine, stars: stars)
    }

    lazy var dishes = [
        D("Garlic Smashed Potatoes", "Starch", "0:45", 4, "Traditional"),
        D("Texas Baked Beans", "Starch", "4:30", 3, "Southern"),
        D("Maple Ham Steaks", "Entrée", "0:15", 4, "Traditional"),
        D("Basic Steamed Lobster", "Entrée", "0:25", 5, "Traditional"),
        D("Arni Kleftiko", "Entrée", "1:15", 5, "Greek", style: 3),
        D("Homemade Paté", "Appy", "", 4, "French"),
    ]

    func testTotalMinutes() {
        XCTAssertEqual(minutes(fromCardTime: "1:53"), 113)
        XCTAssertNil(minutes(fromCardTime: ""))
        XCTAssertNil(minutes(fromCardTime: "soon"))
    }

    func testCategoryAndTime() {
        let idx = buildIndex(dishes, mode: .category)
        XCTAssertEqual(idx.map(\.heading), ["Appy", "Starch", "Entrée"])
        XCTAssertEqual(idx[2].items.map(\.name), ["Maple Ham Steaks", "Basic Steamed Lobster", "Arni Kleftiko"])
        XCTAssertEqual(indexHeading("Entrée", mode: .category), "Entrées")
    }

    func testUnder30IncludesUntimed() {
        XCTAssertEqual(buildIndex(dishes, mode: .quick).flatMap { $0.items.map(\.name) }, ["Homemade Paté", "Maple Ham Steaks", "Basic Steamed Lobster"])
    }

    func testBestRated() {
        XCTAssertEqual(buildIndex(dishes, mode: .stars).first { $0.heading == "Entrée" }!.items.map(\.stars), [5, 5, 4])
    }

    func testCookingStyleGroups() {
        XCTAssertEqual(buildIndex(dishes, mode: .cuisine).map(\.heading), ["French", "Greek", "Southern", "Traditional"])
    }

    func testFiltersCombine() {
        XCTAssertEqual(filterDishes(dishes, DishFilters(style: 3, minStars: 5)).map(\.name), ["Arni Kleftiko"])
        XCTAssertEqual(filterDishes(dishes, DishFilters(q: "lobster")).map(\.name), ["Basic Steamed Lobster"])
        XCTAssertEqual(DishFilters(q: "x", style: 3, minStars: 5).activeCount, 2)
    }

    func testSortByColumnBlanksLast() {
        let items = [
            Recipe(name: "Beta", category: "Dessert", total: "1:00", stars: 4),
            Recipe(name: "Alpha"),
            Recipe(name: "Gamma", category: "Appy", total: "0:20", stars: 5),
            Recipe(name: "Delta", category: "Pasta", total: "0:20", stars: 3),
        ]
        let names = { (r: [Recipe]) in r.map(\.name) }
        XCTAssertEqual(names(sortDishes(items, by: .total, ascending: true)), ["Delta", "Gamma", "Beta", "Alpha"])
        XCTAssertEqual(names(sortDishes(items, by: .total, ascending: false)), ["Beta", "Delta", "Gamma", "Alpha"])
        XCTAssertEqual(names(sortDishes(items, by: .stars, ascending: false)), ["Gamma", "Beta", "Delta", "Alpha"])
        XCTAssertEqual(names(sortDishes(items, by: .category, ascending: true)), ["Gamma", "Delta", "Beta", "Alpha"])
        XCTAssertEqual(names(sortDishes(items, by: .name, ascending: false)), ["Gamma", "Delta", "Beta", "Alpha"])
        XCTAssertEqual(ColumnSort.tapped(.stars, current: nil), ColumnSort(column: .stars, ascending: false))
        XCTAssertEqual(ColumnSort.tapped(.stars, current: ColumnSort(column: .stars, ascending: false)), ColumnSort(column: .stars, ascending: true))
    }

    // MARK: features.test.js

    func testCourseForHeading() {
        XCTAssertEqual(courseForHeading("DESSERTS"), "Dessert")
        XCTAssertEqual(courseForHeading("Side Dishes"), "Side")
        XCTAssertEqual(courseForHeading("Entrées"), "Main")
        XCTAssertEqual(courseForHeading("Hors d'oeuvres"), "Cocktail / appetizer")
        XCTAssertEqual(courseForHeading("Chocolate dessert"), "")
    }

    func testParseDishList() {
        let text = """
        CONTENTS
        STARTERS
          Gravlax with dill ........ 12
          • Chilled pea soup   14
        MAINS
        1. Beef Wellington, p. 22
        2) Roast chicken with lemon 24
        DESSERTS
        LEMON TART............30
        Lemon tart 30

        Pavlova
        """
        XCTAssertEqual(parseDishList(text), [
            ParsedDish(name: "Gravlax with dill", course: "Starter"),
            ParsedDish(name: "Chilled pea soup", course: "Starter"),
            ParsedDish(name: "Beef Wellington", course: "Main"),
            ParsedDish(name: "Roast chicken with lemon", course: "Main"),
            ParsedDish(name: "Lemon Tart", course: "Dessert"),
            ParsedDish(name: "Pavlova", course: "Dessert"),
        ])
    }

    func testEventTimes() {
        XCTAssertEqual(eventTimes(DinnerEvent(date: "2026-12-31")), EventTimes(allDay: true, start: "20261231", end: "20270101"))
        XCTAssertEqual(eventTimes(DinnerEvent(date: "2026-12-31", time: "22:30")), EventTimes(allDay: false, start: "20261231T223000", end: "20270101T013000"))
    }

    func testCalendarNotesAndGoogleLink() {
        let s = DinnerState(guests: [Guest(id: "james", name: "James Smith", allergies: ["shellfish"])], recipes: [R("w1", "Beef Wellington")])
        let ev = DinnerEvent(id: "e9", date: "2026-11-01", time: "19:00", title: "Supper", guestIds: ["james"], dishes: [MenuEntry(dishId: "w1")])
        XCTAssertEqual(eventDescription(s, ev), "Guests: James Smith\nMenu: Beef Wellington\nJames Smith is allergic to shellfish")
        XCTAssertTrue(googleCalendarURL(s, ev).absoluteString.contains("dates=20261101T190000%2F20261101T220000"))
    }

    // MARK: menu card and Siri

    let sharing = DinnerState(
        guests: [Guest(id: "a", name: "Ann", allergies: ["shellfish"]), Guest(id: "b", name: "Bo"), Guest(id: "c", name: "Cy", allergies: ["nuts"])],
        recipes: [R("s", "Prawn cocktail", course: "Starter", ingredients: ["prawns", "shellfish stock"]), R("m", "Roast lamb", course: "Main"),
                  R("d", "Lemon tart", course: "Dessert")],
        events: [DinnerEvent(id: "sat", date: "2026-12-26", title: "Boxing Day", guestIds: ["a", "b", "c"],
                             dishes: [MenuEntry(dishId: "d"), MenuEntry(dishId: "s"), MenuEntry(dishId: "m")])]
    )

    func testMenuCardLeavesOutPrivateNotes() {
        let text = menuCardText(sharing, sharing.events[0], formattedDate: "Saturday 26 December", hostName: "Ian")
        XCTAssertEqual(text, """
        Boxing Day · Saturday 26 December

        STARTER
        Prawn cocktail

        MAIN
        Roast lamb

        DESSERT
        Lemon tart

        Can’t wait to see you. — Ian
        """)
        XCTAssertFalse(text.contains("allergic"))
    }

    func testDayChoice() {
        // 2026-12-21 is a Monday.
        XCTAssertEqual(weekday(of: "2026-12-21"), 2)
        XCTAssertEqual(dinner(on: .weekday(7), in: sharing, today: "2026-12-21")?.id, "sat")
        XCTAssertEqual(dinner(on: .weekday(7), in: sharing, today: "2026-12-26")?.id, "sat", "today counts")
        XCTAssertNil(dinner(on: .weekday(6), in: sharing, today: "2026-12-21"))
        XCTAssertEqual(dinner(on: .next, in: sharing, today: "2026-12-21")?.id, "sat")
        XCTAssertNil(dinner(on: .tomorrow, in: sharing, today: "2026-12-21"))
        XCTAssertEqual(dinner(on: .tomorrow, in: sharing, today: "2026-12-25")?.id, "sat")
        XCTAssertNil(dinner(on: .next, in: sharing, today: "2026-12-27"))
    }

    func testWhosComingAnswer() {
        let a = whosComingAnswer(sharing, sharing.events[0], dayName: "Saturday")
        XCTAssertEqual(a, "Ann, Bo and Cy are coming Saturday. Ann is allergic to shellfish. Cy is allergic to nuts. Heads up: Prawn cocktail (Ann, shellfish) on the menu.")
        XCTAssertEqual(whosComingAnswer(sharing, nil, dayName: "Friday"), "Nothing’s planned for Friday yet.")
        XCTAssertEqual(menuAnswer(sharing, sharing.events[0], dayName: "Saturday"), "On the menu Saturday: Prawn cocktail, Roast lamb and Lemon tart.")
    }

    // MARK: scanning a cookbook page

    func testParseDuration() {
        XCTAssertEqual(parseDuration("1 hr 10 min"), 70)
        XCTAssertEqual(parseDuration("15 minutes"), 15)
        XCTAssertEqual(parseDuration("1 1/2 hours"), 90)
        XCTAssertEqual(parseDuration("1½ hours"), 90)
        XCTAssertEqual(parseDuration("1:15"), 75)
        XCTAssertNil(parseDuration("a while"))
        XCTAssertEqual(cardTime(75), "1:15")
    }

    func testParseRecipePageWithHeadings() {
        let lines = """
        LEMON DRIZZLE CAKE
        Prep time: 20 minutes   Cook time: 45 minutes
        Serves 8
        Ingredients
        225 g butter, softened
        225 g caster sugar
        4 eggs
        zest of 1 lemon
        1 cup self-raising flour, sifted
        twice
        Method
        1. Heat the oven to 180C. Line a loaf tin with
        baking paper.
        2. Beat the butter and sugar until pale, then add
        the eggs one at a time.
        3. Fold in the flour and zest. Bake for 45 minutes.
        Tip: drizzle while still warm.
        34
        """.components(separatedBy: "\n")
        let d = parseRecipeText(lines).recipe
        XCTAssertEqual(d.name, "Lemon Drizzle Cake")
        XCTAssertEqual(d.prep, "0:20")
        XCTAssertEqual(d.cook, "0:45")
        XCTAssertEqual(d.total, "1:05")
        XCTAssertEqual(d.ingredients, ["225 g butter, softened", "225 g caster sugar", "4 eggs", "zest of 1 lemon", "1 cup self-raising flour, sifted twice"])
        XCTAssertEqual(d.instructions, """
        Heat the oven to 180C. Line a loaf tin with baking paper.

        Beat the butter and sugar until pale, then add the eggs one at a time.

        Fold in the flour and zest. Bake for 45 minutes.
        """)
        XCTAssertEqual(d.notes, "Serves 8\ndrizzle while still warm.")
    }

    func testParseRecipePageWithoutHeadings() {
        let lines = ["Garlic Smashed Potatoes", "2 lbs red potatoes", "4 cloves garlic", "1/2 cup sour cream", "Salt and pepper",
                     "Boil the potatoes in salted water until tender, about 20 minutes.", "Mash with the garlic and sour cream and season."]
        let d = parseRecipeText(lines).recipe
        XCTAssertEqual(d.name, "Garlic Smashed Potatoes")
        XCTAssertEqual(d.ingredients.count, 4)
        XCTAssertTrue(d.instructions.hasPrefix("Boil the potatoes"))
        XCTAssertTrue(d.instructions.contains("\n\nMash with"))
    }

    func testReadingOrderTwoColumns() {
        let boxes = [
            TextBox(text: "Roast Chicken", minX: 0.2, minY: 0.05, maxX: 0.8, maxY: 0.09),
            TextBox(text: "1 chicken", minX: 0.05, minY: 0.2, maxX: 0.3, maxY: 0.23),
            TextBox(text: "Heat oven to 425F.", minX: 0.55, minY: 0.2, maxX: 0.95, maxY: 0.23),
            TextBox(text: "2 lemons", minX: 0.05, minY: 0.25, maxX: 0.3, maxY: 0.28),
            TextBox(text: "Stuff with lemons.", minX: 0.55, minY: 0.25, maxX: 0.95, maxY: 0.28),
            TextBox(text: "4 tbsp butter", minX: 0.05, minY: 0.3, maxX: 0.3, maxY: 0.33),
            TextBox(text: "Roast 90 minutes.", minX: 0.55, minY: 0.3, maxX: 0.95, maxY: 0.33),
        ]
        XCTAssertEqual(readingOrder(boxes), ["Roast Chicken", "1 chicken", "2 lemons", "4 tbsp butter", "Heat oven to 425F.", "Stuff with lemons.", "Roast 90 minutes."])
    }

    func testReadingOrderRejoinsSplitLines() {
        let boxes = [
            TextBox(text: "2 cups", minX: 0.1, minY: 0.1, maxX: 0.2, maxY: 0.12),
            TextBox(text: "flour", minX: 0.22, minY: 0.101, maxX: 0.3, maxY: 0.121),
        ]
        XCTAssertEqual(readingOrder(boxes), ["2 cups flour"])
    }
}
