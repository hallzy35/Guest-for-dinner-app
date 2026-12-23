import XCTest
@testable import DinnerKit

/// Who a recipe came from: the "Added by" filter, and keeping the credit through edits and imports.
final class CreditTests: XCTestCase {
    func by(_ name: String?, _ id: String, course: String = "", updatedAt: String? = nil) -> Recipe {
        Recipe(id: id, name: id, course: course, updatedAt: updatedAt, authorID: "me", authorName: name)
    }

    // MARK: the filter

    func testContributorsAreListedOnceWithCounts() {
        let list = contributors([by("Zoe", "a"), by("Joan Smith", "b"), by(" joan smith", "c"), by(nil, "d"), by("  ", "e"), by("李", "f")])
        XCTAssertEqual(list.first, RecipeContributor(name: "Joan Smith", count: 2))
        XCTAssertEqual(list.last, RecipeContributor(name: "", count: 2), "recipes with no name come last")
        XCTAssertEqual(Set(list.map(\.name)), ["Joan Smith", "Zoe", "李", ""])
    }

    func testFilterByContributor() {
        let all = [by("Joan", "a", course: "Main"), by("joan ", "b", course: "Dessert"), by("Zoe", "c"), by(nil, "d"), by("", "e"), by("李", "f")]
        let ids = { (f: DishFilters) in filterDishes(all, f).map(\.id) }
        XCTAssertEqual(ids(DishFilters()), ["a", "b", "c", "d", "e", "f"])
        XCTAssertEqual(ids(DishFilters(addedBy: "Joan")), ["a", "b"])
        XCTAssertEqual(ids(DishFilters(course: "Main", addedBy: "Joan")), ["a"], "combines with the other filters")
        XCTAssertEqual(ids(DishFilters(addedBy: "")), ["d", "e"])
        XCTAssertEqual(ids(DishFilters(addedBy: "李")), ["f"])
        XCTAssertEqual(ids(DishFilters(addedBy: "Nobody")), [])
        for c in contributors(all) { XCTAssertEqual(ids(DishFilters(addedBy: c.name)).count, c.count) }
    }

    func testFilterCountsAndClears() {
        XCTAssertEqual(DishFilters(addedBy: "Joan").activeCount, 1)
        XCTAssertEqual(DishFilters(addedBy: "").activeCount, 1)
        XCTAssertNil(DishFilters(q: "pie", addedBy: "Joan").cleared().addedBy)
    }

    // MARK: keeping the credit

    func testEditingKeepsTheCredit() {
        let original = by("Joan", "a")
        XCTAssertEqual(original.credited(replacing: original, savedBy: "Zoe").authorName, "Joan")
        XCTAssertEqual(by(nil, "a").credited(replacing: original, savedBy: "Zoe").authorName, "Joan")
        XCTAssertEqual(by("", "new").credited(replacing: nil, savedBy: " Zoe ").authorName, "Zoe")
        XCTAssertNil(by(nil, "new").credited(replacing: nil, savedBy: " ").authorName)
    }

    func testChangingYourNameCarriesOver() {
        let mine = [by(nil, "blank"), by("Zoe", "old"), by("Zoe B", "current"), by("Joan", "joans")]
        let changed = recredit(mine, from: "zoe", to: "Zoe B")
        XCTAssertEqual(changed.map(\.id), ["blank", "old"])
        XCTAssertEqual(Set(changed.map(\.credit)), ["Zoe B"])
        XCTAssertEqual(recredit(mine, from: "", to: "Zoe B").map(\.id), ["blank"])
        XCTAssertEqual(recredit(mine, from: "Zoe", to: "  "), [])
    }

    func testWebAppBackupDoesNotEraseTheCredit() {
        let local = DinnerState(recipes: [by("Joan", "a", updatedAt: "2026-10-01T10:00:00.000Z")])
        var newer = Recipe(id: "a", name: "a", stars: 5, updatedAt: "2026-10-02T10:00:00.000Z")
        XCTAssertEqual(mergeBackup(local: local, incoming: DinnerState(recipes: [newer])).state.recipes[0].credit, "Joan")
        newer.authorName = "Zoe"
        XCTAssertEqual(mergeBackup(local: local, incoming: DinnerState(recipes: [newer])).state.recipes[0].credit, "Zoe")
    }

    // MARK: the credits list in a backup file

    func testCreditsFileChangesOnlyTheName() throws {
        let file = Data(#"{"app":"done-like-dinner","guests":[],"dishes":[],"events":[],"credits":[{"name":" Joan ","recipeIds":["a","b","gone"]}]}"#.utf8)
        var edited = by("Zoe", "a", updatedAt: "2026-12-20T10:00:00.000Z")
        edited.stars = 4.5
        edited.notes = "Less salt"
        let local = DinnerState(recipes: [edited, by("Joan", "b"), by("Zoe", "c")])
        var merged = mergeBackup(local: local, incoming: try readBackup(file)).state
        XCTAssertEqual(merged.recipes, local.recipes)
        XCTAssertEqual(applyCredits(&merged.recipes, readCredits(file)), ["a"], "b already has the name; gone isn't here")
        edited.authorName = "Joan"
        XCTAssertEqual(merged.recipes, [edited, local.recipes[1], local.recipes[2]])
        XCTAssertEqual(applyCredits(&merged.recipes, readCredits(file)), [], "loading it twice changes nothing")
    }

    func testCreditsAreOptional() {
        XCTAssertEqual(readCredits(Data(#"{"guests":[],"dishes":[],"events":[]}"#.utf8)), [])
        XCTAssertEqual(readCredits(Data(#"{"credits":"odd"}"#.utf8)), [])
        XCTAssertEqual(readCredits(Data("junk".utf8)), [])
    }

    func testCreditSurvivesABackup() throws {
        let s = DinnerState(recipes: [by("Joan", "a")])
        XCTAssertEqual(try readBackup(try writeBackup(s)).recipes[0].credit, "Joan")
    }
}
