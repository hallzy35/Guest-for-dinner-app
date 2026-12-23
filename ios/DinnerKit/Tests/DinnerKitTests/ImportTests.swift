import XCTest
@testable import DinnerKit

/// Loading a file: the same rules from either import screen, for every kind of file the app takes.
final class ImportTests: XCTestCase {
    let T1 = "2026-10-01T10:00:00.000Z", T2 = "2026-10-02T10:00:00.000Z", T3 = "2026-10-03T10:00:00.000Z"

    func plan(_ json: String, into state: DinnerState = DinnerState(), canEdit: @escaping (Recipe) -> Bool = { _ in true }) throws -> ImportPlan {
        try planImport(Data(json.utf8), into: state, canEdit: canEdit)
    }

    func outcomes(_ plan: ImportPlan) -> [String] { plan.recipes.map { "\($0.name): \($0.outcome)" } }

    /// Importing the same file again must change nothing.
    func assertRepeatable(_ json: String, into state: DinnerState = DinnerState(), line: UInt = #line) throws {
        let once = try plan(json, into: state)
        XCTAssertTrue(once.hasChanges, line: line)
        let twice = try plan(json, into: once.state)
        XCTAssertFalse(twice.hasChanges, line: line)
        XCTAssertEqual(twice.state, once.state, line: line)
        XCTAssertTrue(twice.recipes.allSatisfy { $0.outcome == .alreadyHere }, "\(outcomes(twice))", line: line)
    }

    // MARK: every kind of file loads

    let soup = #"{"id":"s","name":"Pea Soup","stars":4,"ingredients":["peas"],"updatedAt":"2026-10-01T10:00:00.000Z"}"#
    let tart = #"{"id":"t","name":"Lemon Tart","course":"Dessert"}"#

    func testRecipesLoadFromEveryKindOfFile() throws {
        for json in [
            #"{"app":"done-like-dinner","guests":[],"dishes":[\#(soup),\#(tart)],"events":[],"deleted":[]}"#,
            #"{"dishes":[\#(soup),\#(tart)]}"#,
            #"{"recipes":[\#(soup),\#(tart)]}"#,
            #"[\#(soup),\#(tart)]"#,
            #"{"dishes":[\#(soup),\#(tart)],"recipes":[\#(soup),\#(tart)]}"#,
            #"{"dishes":[\#(soup)],"recipes":[\#(tart)]}"#,
            #"{"dishes":[\#(soup),{"name":"Lemon Tart","course":"Dessert"}]}"#,
        ] {
            let p = try plan(json)
            XCTAssertEqual(outcomes(p), ["Pea Soup: added", "Lemon Tart: added"], json)
            XCTAssertEqual(p.recipeCounts, MergeCounts(added: 2), json)
            XCTAssertEqual(p.state.recipes.map(\.name), ["Pea Soup", "Lemon Tart"], json)
            XCTAssertEqual(p.state.recipes[0].ingredients, ["peas"], json)
            XCTAssertEqual(p.state.recipes[1].course, "Dessert", json)
            try assertRepeatable(json)
        }
    }

    func testGuestsAndDinnersInARecipeFileLoadToo() throws {
        let json = #"{"guests":[{"id":"g","name":"Jane"}],"events":[{"id":"e","date":"2026-09-01","guestIds":["g"],"dishes":[{"dishId":"s"}]}],"dishes":[\#(soup)],"recipes":[\#(tart)]}"#
        let p = try plan(json)
        XCTAssertEqual(p.guests, MergeCounts(added: 1))
        XCTAssertEqual(p.events, MergeCounts(added: 1))
        XCTAssertEqual(p.recipeCounts, MergeCounts(added: 2))
        XCTAssertEqual(p.state.event("e")?.dishes.map(\.dishId), ["s"])
        try assertRepeatable(json)
    }

    func testABackupFromThisAppLoadsAndChangesNothing() throws {
        let s = DinnerState(guests: [Guest(id: "g", name: "Jane", updatedAt: T1)],
                            recipes: [Recipe(id: "a", name: "Pie", updatedAt: T1, authorID: "me", authorName: "Joan"),
                                      Recipe(id: "b", name: "Old", updatedAt: T1, archived: true)],
                            events: [DinnerEvent(id: "e", date: "2026-09-01", guestIds: ["g"], dishes: [MenuEntry(dishId: "a")], updatedAt: T1)])
        let file = try writeBackup(s)
        XCTAssertFalse(try planImport(file, into: s, canEdit: { _ in true }).hasChanges)
        let fresh = try planImport(file, into: DinnerState(), canEdit: { _ in true })
        XCTAssertEqual(fresh.state, s)
        XCTAssertEqual(outcomes(fresh), ["Pie: added", "Old: removedEarlier"])
    }

    // MARK: files with nothing to load say so

    func testFilesWithNothingUsable() {
        for (json, error) in [
            ("not json", BackupError.notOurs), (#"{"colour":"blue"}"#, .notOurs), (#""text""#, .notOurs),
            ("[]", .nothingInside), (#"{"recipes":[]}"#, .nothingInside), (#"{"guests":[],"dishes":[],"events":[]}"#, .nothingInside),
            (#"{"recipes":"soup"}"#, .unreadable("recipes")), (#"{"dishes":{}}"#, .unreadable("dishes")),
            (#"[{"stars":3}]"#, .recipeWithoutName), (#"["Soup"]"#, .recipeWithoutName), (#"{"guests":[{"name":"Jane"}]}"#, .noId("guests")),
            (#"{"guests":[],"dishes":[],"events":[],"credits":[{"name":"Joan","recipeIds":["gone"]}]}"#, .creditsForMissingRecipes),
        ] {
            XCTAssertThrowsError(try plan(json), json) { XCTAssertEqual($0 as? BackupError, error, json) }
        }
    }

    // MARK: recipe cards

    func testCardsAreMatchedByName() throws {
        let local = DinnerState(recipes: [Recipe(id: "a", name: "Sweet & Sour Pork", course: "Main", updatedAt: T3, authorID: "me", authorName: "Joan")])
        let p = try plan(#"{"recipes":[{"name":"sweet & sour pork","stars":4.5},{"name":"Pavlova","id":"keep-me-not","authorID":"them"}]}"#, into: local)
        XCTAssertEqual(outcomes(p), ["sweet & sour pork: updated", "Pavlova: added"])
        XCTAssertEqual(p.state.recipes.count, 2)
        XCTAssertEqual(p.state.recipes[0].id, "a")
        XCTAssertEqual(p.state.recipes[0].stars, 4.5)
        XCTAssertEqual(p.state.recipes[0].course, "Main")
        XCTAssertEqual(p.state.recipes[0].credit, "Joan")
        XCTAssertGreaterThan(p.state.recipes[0].updatedAt!, T3)
        XCTAssertNotEqual(p.state.recipes[1].id, "keep-me-not")
        XCTAssertNil(p.state.recipes[1].authorID)
    }

    func testCardsThatShareANameAreNotLost() throws {
        let json = #"[{"name":"Chili","instructions":"Beef"},{"name":"chili","instructions":"Beans"},{"name":"Chili","instructions":"Beef","stars":4},{"name":"Chili","instructions":"Beans"}]"#
        let p = try plan(json)
        XCTAssertEqual(p.state.recipes.map { "\($0.name)|\($0.instructions)|\($0.stars)" }, ["Chili|Beef|4.0", "chili 2|Beans|0.0"])
        try assertRepeatable(json)
    }

    func testNamesWithNoLatinLettersDoNotDoubleUp() throws {
        try assertRepeatable(#"[{"name":"饺子"},{"name":"面条"}]"#)
    }

    func testDishesThatShareANameAreNotLost() throws {
        let local = DinnerState(recipes: [Recipe(id: "mine", name: "Chili", updatedAt: T1)])
        let json = #"{"dishes":[{"id":"x","name":"Chili","notes":"beef","updatedAt":"\#(T2)"},{"id":"y","name":"Chili","notes":"beans","updatedAt":"\#(T2)"}]}"#
        let p = try plan(json, into: local)
        XCTAssertEqual(p.state.recipes.map { "\($0.id):\($0.notes)" }, ["mine:beef", "y:beans"])
        XCTAssertEqual(p.recipeCounts, MergeCounts(added: 1, updated: 1))
        try assertRepeatable(json, into: local)
    }

    // MARK: anything not loaded is listed with the reason

    func testRecipesThatStayAsTheyAreSayWhy() throws {
        let local = DinnerState(recipes: [
            Recipe(id: "newer", name: "Newer", stars: 5, updatedAt: T3),
            Recipe(id: "joans", name: "Joan’s", updatedAt: T1, authorID: "joan"),
            Recipe(id: "joans2", name: "Joan’s card", updatedAt: T1, authorID: "joan"),
            Recipe(id: "gone", name: "Gone", updatedAt: T3, archived: true),
            Recipe(id: "same", name: "Same", stars: 3, updatedAt: T1, authorID: "me", authorName: "Zoe"),
        ])
        let json = #"""
        {"dishes":[{"id":"newer","name":"Newer","stars":1,"updatedAt":"\#(T1)"},{"id":"joans","name":"Joan’s","stars":1,"updatedAt":"\#(T2)"},
                   {"id":"gone","name":"Gone","updatedAt":"\#(T1)"},{"id":"same","name":"Same","stars":3,"updatedAt":"\#(T1)"}],
         "recipes":[{"name":"Joan’s card","stars":2}]}
        """#
        let p = try plan(json, into: local, canEdit: { $0.authorID != "joan" })
        XCTAssertEqual(p.recipes.map(\.outcome), [.newerHere, .someoneElses, .removedEarlier, .alreadyHere, .someoneElses])
        XCTAssertEqual(p.recipeCounts, MergeCounts(skipped: 4))
        XCTAssertFalse(p.hasChanges)
        XCTAssertEqual(p.state.recipes, local.recipes)
    }

    func testARecipeRemovedFromTheBookCanBeLoadedAsNew() throws {
        let local = DinnerState(recipes: [Recipe(id: "old", name: "Pea Soup", updatedAt: T3, archived: true)])
        for json in [#"{"dishes":[\#(soup)]}"#, #"{"recipes":[\#(soup)]}"#] {
            let p = try plan(json, into: local)
            XCTAssertEqual(p.recipeCounts, MergeCounts(added: 1))
            XCTAssertEqual(p.state.recipes.filter { !$0.archived }.count, 1)
            try assertRepeatable(json, into: local)
        }
    }

    func testSkippedGuestsAndDinnersAreCounted() throws {
        let local = DinnerState(guests: [Guest(id: "g", name: "Jane", notes: "new", updatedAt: T3)], deleted: [Tombstone(id: "e", store: "events", deletedAt: T3)])
        let p = try plan(#"{"guests":[{"id":"g","name":"Jane","notes":"old"}],"events":[{"id":"e","date":"2026-09-01"}]}"#, into: local)
        XCTAssertEqual(p.guests, MergeCounts(skipped: 1))
        XCTAssertEqual(p.events, MergeCounts(skipped: 1))
        XCTAssertFalse(p.hasChanges)
    }

    func testABackupNeverTakesRecipesOutOfTheBook() throws {
        let local = DinnerState(recipes: [Recipe(id: "a", name: "Pie", updatedAt: T1), Recipe(id: "b", name: "Soup", updatedAt: T1)])
        let p = try plan(#"{"dishes":[],"deleted":[{"id":"a","store":"dishes","deletedAt":"\#(T2)"}]}"#, into: local)
        XCTAssertEqual(p.state.recipes, local.recipes)
        XCTAssertFalse(p.hasChanges)
    }

    // MARK: who recipes came from

    func testCreditsOnlyFile() throws {
        let local = DinnerState(recipes: [
            Recipe(id: "a", name: "A", updatedAt: T1, authorID: "me", authorName: "Zoe"), Recipe(id: "b", name: "B", updatedAt: T1, authorID: "me", authorName: "Joan"),
            Recipe(id: "c", name: "C", updatedAt: T1, authorID: "them", authorName: "Zoe"), Recipe(id: "d", name: "D", updatedAt: T1, authorID: "me", authorName: "Zoe"),
        ])
        let json = #"{"app":"done-like-dinner","guests":[],"dishes":[],"events":[],"credits":[{"name":"Joan","recipeIds":["a","b","c","gone"]}]}"#
        let p = try plan(json, into: local, canEdit: { $0.authorID == "me" })
        XCTAssertEqual(p.recipeCounts, MergeCounts(updated: 1, skipped: 1))
        XCTAssertEqual(outcomes(p), [#"A: credited("Joan")"#, "C: someoneElses", "B: alreadyHere"])
        XCTAssertEqual(p.creditsNotHere, 1)
        XCTAssertEqual(p.state.recipes.map(\.credit), ["Joan", "Joan", "Zoe", "Zoe"])
        XCTAssertEqual(p.state.recipes.map(\.updatedAt), [T1, T1, T1, T1])
        let again = try plan(json, into: p.state, canEdit: { $0.authorID == "me" })
        XCTAssertFalse(again.hasChanges)
    }

    func testCreditsFollowARecipeMatchedByName() throws {
        let local = DinnerState(recipes: [Recipe(id: "here", name: "Pea soup", updatedAt: T3)])
        let p = try plan(#"{"dishes":[\#(soup),\#(tart)],"credits":[{"name":"Joan","recipeIds":["s","t"]}]}"#, into: local)
        XCTAssertEqual(p.state.recipes.map(\.credit), ["Joan", "Joan"])
        XCTAssertEqual(p.recipeCounts, MergeCounts(added: 1, updated: 1))
        XCTAssertEqual(p.creditsNotHere, 0)
    }
}
