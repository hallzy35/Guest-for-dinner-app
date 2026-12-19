import XCTest
@testable import DinnerKit

// Ported from test/features.test.js, test/merge-backup.test.js and test/recipes.test.js.

final class MergeAndImportTests: XCTestCase {
    func dupState() -> DinnerState {
        DinnerState(
            guests: [
                Guest(id: "jim", name: "Jim Smith", drinks: "G&T", dislikes: ["mushrooms"], notes: "Wife is Ann"),
                Guest(id: "james", name: "James Smith", drinks: "gin and tonic", likes: "cheese", dislikes: ["Mushrooms", "olives"], allergies: ["shellfish"]),
                Guest(id: "ann", name: "Ann Smith"),
            ],
            recipes: [
                R("w1", "Beef Wellington", course: "Main", ingredients: ["beef"]),
                Recipe(id: "w2", name: "Beef wellington (mine)", ingredients: ["mushrooms"], notes: "p. 112"),
            ],
            events: [
                DinnerEvent(id: "e1", date: "2024-01-01", guestIds: ["jim", "ann"], dishes: [MenuEntry(dishId: "w1", note: "rare")]),
                DinnerEvent(id: "e2", date: "2024-06-01", guestIds: ["james", "jim"],
                            dishes: [MenuEntry(dishId: "w1"), MenuEntry(dishId: "w2", reception: .hit, note: "too salty")]),
                DinnerEvent(id: "e3", date: "2024-09-01", guestIds: ["ann"], dishes: [MenuEntry(dishId: "w2", reception: .ok)]),
            ]
        )
    }

    func testMergeGuests() throws {
        let r = try mergeGuests(dupState(), keep: "jim", drop: "james")
        XCTAssertEqual(r.guest.dislikes, ["mushrooms", "olives"])
        XCTAssertEqual(r.guest.allergies, ["shellfish"])
        XCTAssertEqual(r.guest.drinks, "G&T, gin and tonic")
        XCTAssertEqual(r.guest.likes, "cheese")
        XCTAssertEqual(r.guest.notes, "Wife is Ann")
        XCTAssertEqual(r.events.map { "\($0.id):\($0.guestIds)" }, ["e2:[\"jim\"]"])
        XCTAssertThrowsError(try mergeGuests(dupState(), keep: "jim", drop: "jim"))
    }

    func testMergeDishes() throws {
        let r = try mergeDishes(dupState(), keep: "w1", drop: "w2")
        XCTAssertEqual(r.dish.ingredients, ["beef", "mushrooms"])
        XCTAssertEqual(r.dish.course, "Main")
        XCTAssertEqual(r.dish.notes, "p. 112")
        XCTAssertEqual(r.events.first { $0.id == "e2" }!.dishes, [MenuEntry(dishId: "w1", reception: .hit, note: "too salty")])
        XCTAssertEqual(r.events.first { $0.id == "e3" }!.dishes, [MenuEntry(dishId: "w1", reception: .ok)])
        XCTAssertEqual(r.events.count, 2)
    }

    func testMergeDishesKeepsCardFieldsFromEither() throws {
        let s = DinnerState(recipes: [Recipe(id: "k", name: "Pork", instructions: "Step A"), Recipe(id: "d", name: "Pork2", instructions: "Step B", cuisine: "Asian", stars: 4)])
        let r = try mergeDishes(s, keep: "k", drop: "d")
        XCTAssertEqual(r.dish.stars, 4)
        XCTAssertEqual(r.dish.cuisine, "Asian")
        XCTAssertEqual(r.dish.instructions, "Step A\n\nStep B")
    }

    // MARK: merge-backup.test.js

    let T1 = "2026-10-01T10:00:00.000Z", T2 = "2026-10-02T10:00:00.000Z", T3 = "2026-10-03T10:00:00.000Z"

    func base() -> DinnerState {
        DinnerState(
            guests: [Guest(id: "g1", name: "Jane", notes: "old", updatedAt: T1)],
            recipes: [Recipe(id: "d1", name: "Pecan Pie", updatedAt: T1)],
            events: [DinnerEvent(id: "e1", date: "2026-09-01", guestIds: ["g1"], dishes: [MenuEntry(dishId: "d1")], updatedAt: T1)]
        )
    }

    func testNewerEditWins() {
        var mine = base(), theirs = base()
        theirs.guests[0].notes = "from iPad 2"; theirs.guests[0].updatedAt = T2
        mine.recipes[0].stars = 5; mine.recipes[0].updatedAt = T3
        theirs.recipes[0].stars = 3; theirs.recipes[0].updatedAt = T2
        theirs.events.append(DinnerEvent(id: "e2", date: "2026-10-05", guestIds: ["g1"], updatedAt: T2))
        let (state, summary) = mergeBackup(local: mine, incoming: theirs)
        XCTAssertEqual(state.guests[0].notes, "from iPad 2")
        XCTAssertEqual(state.recipes[0].stars, 5)
        XCTAssertEqual(state.events.map(\.id), ["e1", "e2"])
        XCTAssertEqual(summary.guests, MergeCounts(updated: 1))
        XCTAssertEqual(summary.recipes, MergeCounts())
        XCTAssertEqual(summary.events, MergeCounts(added: 1))
    }

    func testDeletionsStickUnlessEditedAfterwards() {
        var mine = base()
        mine.events = []
        mine.deleted = [Tombstone(id: "e1", store: "events", deletedAt: T2)]
        var theirs = base()
        var r = mergeBackup(local: mine, incoming: theirs)
        XCTAssertEqual(r.state.events.count, 0)
        XCTAssertEqual(r.summary.events.added, 0)

        theirs.events[0].updatedAt = T3
        r = mergeBackup(local: mine, incoming: theirs)
        XCTAssertEqual(r.state.events.count, 1)

        var other = base()
        other.recipes = []
        other.deleted = [Tombstone(id: "d1", store: "dishes", deletedAt: T2)]
        r = mergeBackup(local: base(), incoming: other)
        XCTAssertEqual(r.state.recipes.count, 0)
        XCTAssertEqual(r.summary.recipes.removed, 1)
        XCTAssertEqual(r.state.events[0].dishes, [], "menu no longer points at the deleted dish")
    }

    func testSameNameDifferentIdIsOneRecord() {
        let theirs = DinnerState(
            guests: [Guest(id: "gX", name: "jane", favorites: ["dX"], updatedAt: T2)],
            recipes: [Recipe(id: "dX", name: "Pecan pie", updatedAt: T1)],
            events: [DinnerEvent(id: "e9", date: "2026-10-09", guestIds: ["gX"], dishes: [MenuEntry(dishId: "dX")], updatedAt: T2)]
        )
        let (state, summary) = mergeBackup(local: base(), incoming: theirs)
        XCTAssertEqual(state.guests.count, 1)
        XCTAssertEqual(state.recipes.count, 1)
        XCTAssertEqual(summary.matchedByName, 2)
        XCTAssertEqual(state.guests[0].favorites, ["d1"])
        let e9 = state.event("e9")!
        XCTAssertEqual(e9.guestIds, ["g1"])
        XCTAssertEqual(e9.dishes.map(\.dishId), ["d1"])
    }

    func testTiesKeepThisDevice() throws {
        let mine = try readBackup(Data(#"{"guests":[{"id":"g1","name":"Jane","notes":"here"}],"dishes":[],"events":[]}"#.utf8))
        let theirs = try readBackup(Data(#"{"guests":[{"id":"g1","name":"Jane","notes":"there"},{"id":"g2","name":"Tom"}],"dishes":[],"events":[]}"#.utf8))
        let (state, _) = mergeBackup(local: mine, incoming: theirs)
        XCTAssertEqual(state.guests.map { "\($0.id):\($0.notes)" }, ["g1:here", "g2:"])
        XCTAssertEqual(state.deleted, [])
    }

    func testMergingIsRepeatable() {
        var theirs = base()
        theirs.events.append(DinnerEvent(id: "e2", date: "2026-10-05", guestIds: ["g1"], updatedAt: T2))
        let once = mergeBackup(local: base(), incoming: theirs).state
        let twice = mergeBackup(local: once, incoming: theirs)
        XCTAssertEqual(twice.state, once)
        XCTAssertEqual(twice.summary.events, MergeCounts())
    }

    func testIdenticalRecordsAreNotUpdates() {
        var theirs = base()
        theirs.recipes[0].updatedAt = T3
        let (state, summary) = mergeBackup(local: base(), incoming: theirs)
        XCTAssertEqual(summary.recipes, MergeCounts())
        XCTAssertEqual(state.recipes[0].updatedAt, T1)
    }

    // MARK: backups

    func testReadBackupRejectsJunkAndFillsDefaults() throws {
        XCTAssertThrowsError(try readBackup(Data("{}".utf8))) { XCTAssertEqual($0 as? BackupError, .missing("guests")) }
        XCTAssertThrowsError(try readBackup(Data(#"{"guests":[{}],"dishes":[],"events":[]}"#.utf8))) { XCTAssertEqual($0 as? BackupError, .noId("guests")) }
        XCTAssertThrowsError(try readBackup(Data("not json".utf8))) { XCTAssertEqual($0 as? BackupError, .notABackup) }
        let v = try readBackup(Data(#"{"guests":[{"id":"x","name":"X"}],"dishes":[],"events":[{"id":"e","date":"2024-01-01"}]}"#.utf8))
        XCTAssertEqual(v.guests[0].allergies, [])
        XCTAssertEqual(v.guests[0].favorites, [])
        XCTAssertEqual(v.events[0].guestIds, [])
    }

    func testWebAppBackupRoundTrips() throws {
        let web = #"""
        {"app":"done-like-dinner","version":1,"exportedAt":"2026-10-01T00:00:00.000Z",
         "guests":[{"id":"g","name":"Jane","drinks":"G&T","likes":"","dislikes":["olives"],"allergies":["shellfish"],"notes":"","favorites":["d"],"updatedAt":"2026-09-01T00:00:00.000Z"}],
         "dishes":[{"id":"d","name":"Pecan Pie","course":"Dessert","category":"Dessert","mainIngredient":"pecans","style":2,"complexity":1,"prep":"0:20","cook":"0:50","total":"1:10","ingredients":["1 cup pecans"],"instructions":"Bake.","cuisine":"Southern","source":"Mom","stars":4.5,"notes":""}],
         "events":[{"id":"e","date":"2026-09-01","time":"19:00","title":"","guestIds":["g"],"dishes":[{"dishId":"d","reception":"hit","note":"more!"}],"beverages":"","worked":"","didnt":"","notes":"","have":["d|0|1 cup pecans"]}],
         "deleted":[{"id":"old","store":"guests","deletedAt":"2026-08-01T00:00:00.000Z"},{"id":"bad"}]}
        """#
        let s = try readBackup(Data(web.utf8))
        XCTAssertEqual(s.guests[0].favorites, ["d"])
        XCTAssertEqual(s.recipes[0].stars, 4.5)
        XCTAssertEqual(s.events[0].dishes[0].reception, .hit)
        XCTAssertEqual(s.events[0].have, ["d|0|1 cup pecans"])
        XCTAssertEqual(s.deleted.map(\.id), ["old"])
        let again = try readBackup(try writeBackup(s))
        XCTAssertEqual(again, s)
    }

    // MARK: recipes.test.js

    func testNormalizeCoercesCardValues() throws {
        let json = #"{"id":"x","name":" Pork ","category":4,"style":"2","complexity":9,"stars":"4.4","ingredients":"1 tsp oil\n\n2 cups rice, cooked"}"#
        let d = try JSONDecoder().decode(Recipe.self, from: Data(json.utf8))
        XCTAssertEqual(d.name, "Pork")
        XCTAssertEqual(d.category, "Entrée")
        XCTAssertEqual(d.style, 2)
        XCTAssertEqual(d.complexity, 0)
        XCTAssertEqual(d.stars, 4.5)
        XCTAssertEqual(d.ingredients, ["1 tsp oil", "2 cups rice, cooked"])
        XCTAssertEqual(d.instructions, "")
    }

    func testOldCourseRenamed() {
        XCTAssertEqual(Recipe(name: "Aioli", course: "Other").normalized().course, "Sauces & Dressings")
        XCTAssertEqual(courseForHeading("Sauces"), "Sauces & Dressings")
    }

    func testPlanRecipeImport() throws {
        let s = DinnerState(recipes: [Recipe(id: "a", name: "Sweet & Sour Pork", course: "Main")])
        let plan = try planRecipeImport(s, Data(#"{"recipes":[{"name":"sweet & sour pork","stars":4.5},{"name":"Pavlova","id":"keep-me-not"}]}"#.utf8))
        XCTAssertEqual(plan[0].existing?.id, "a")
        XCTAssertNil(plan[1].existing)
        XCTAssertNotEqual(plan[1].recipe.id, "keep-me-not")
        XCTAssertThrowsError(try planRecipeImport(s, Data(#"{"recipes":[]}"#.utf8))) { XCTAssertEqual($0 as? BackupError, .noRecipes) }
        XCTAssertThrowsError(try planRecipeImport(s, Data(#"[{"stars":3}]"#.utf8))) { XCTAssertEqual($0 as? BackupError, .recipeWithoutName) }
    }

    func testApplyRecipeKeepsWhatTheCardLacks() {
        let existing = Recipe(id: "a", name: "Sweet & Sour Pork", course: "Main", source: "Old book", notes: "Mine", authorID: "me")
        let card = Recipe(name: "Sweet & Sour Pork", ingredients: ["pork"], source: "Betty Crocker", stars: 4.5)
        let out = applyRecipe(existing, card)
        XCTAssertEqual(out.id, "a")
        XCTAssertEqual(out.course, "Main")
        XCTAssertEqual(out.notes, "Mine")
        XCTAssertEqual(out.source, "Betty Crocker")
        XCTAssertEqual(out.stars, 4.5)
        XCTAssertEqual(out.authorID, "me")
    }

    func testAllergyCheckReadsIngredientLinesAndMainIngredient() {
        let dish = Recipe(name: "Stir fry", mainIngredient: "shrimp", ingredients: ["1/2 green pepper, cut in strips", "2 Tbsp peanut oil"])
        let guest = Guest(name: "G", dislikes: ["green peppers"], allergies: ["peanuts", "shrimp"])
        XCTAssertEqual(dishConflicts(guest, dish).map(\.term).sorted(), ["green peppers", "peanuts", "shrimp"])
    }

    func testSearchByStyleSourceMainIngredient() {
        let s = DinnerState(recipes: [Recipe(id: "p", name: "Sweet & Sour Pork", mainIngredient: "pork loin", cuisine: "Asian", source: "Betty Crocker")])
        for q in ["asian", "betty", "loin"] { XCTAssertEqual(search(s, q).recipes.map(\.id), ["p"]) }
    }
}
