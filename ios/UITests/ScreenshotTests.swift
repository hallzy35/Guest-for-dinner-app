import XCTest
import UIKit

/// Walks the main screens with sample data (-demo) and saves a screenshot of each. CI runs this on an iPhone
/// and an iPad simulator; the PNGs become the App Store screenshots and let changes be checked without a Mac.
final class ScreenshotTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    private func launch(link: String? = nil, dark: Bool = false, importFile: String? = nil) {
        app.terminate()
        app.launchEnvironment["DEMO_IMPORT_FILE"] = importFile
        app.launchArguments = ["-demo", "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"]
        if let link { app.launchArguments += ["-link", link] }
        if dark { app.launchArguments += ["-dark"] }
        app.launch()
    }

    private func snap(_ name: String) {
        sleep(1)
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(device)-\(name).png")
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: url)
        }
    }

    private func tapTab(_ label: String) {
        let tab = app.tabBars.buttons[label]
        if tab.waitForExistence(timeout: 3) { tab.tap(); return }
        app.buttons[label].firstMatch.tap()
    }

    func testScreens() {
        launch()
        XCTAssertTrue(app.staticTexts["Margaret’s birthday"].waitForExistence(timeout: 10))
        snap("01-home")

        launch(link: "donelikedinner://event/upcoming")
        XCTAssertTrue(app.textFields["event.title"].waitForExistence(timeout: 10))
        snap("02-dinner")

        let find = app.buttons["Find dishes for these guests"]
        for _ in 0..<4 where !find.isHittable { app.swipeUp() }
        if find.isHittable {
            find.tap()
            sleep(1)
            snap("03-find-dishes")
        }

        launch()
        tapTab("Recipes")
        sleep(1)
        snap("04-recipes")

        launch(link: "donelikedinner://recipe/lamb")
        sleep(2)
        snap("05-recipe")

        launch(link: "donelikedinner://guest/david")
        sleep(2)
        snap("06-guest")

        launch(dark: true)
        sleep(1)
        snap("07-home-dark")
    }

    func testFilteringByWhoAddedARecipe() {
        launch()
        tapTab("Recipes")
        XCTAssertTrue(app.staticTexts["12 recipes"].waitForExistence(timeout: 5))
        let filters = app.buttons["Filters"]
        if !filters.waitForExistence(timeout: 2) { app.navigationBars.buttons["More"].firstMatch.tap() }
        XCTAssertTrue(filters.waitForExistence(timeout: 5))
        filters.tap()
        let addedBy = app.descendants(matching: .any)["filters.addedBy"].firstMatch
        XCTAssertTrue(addedBy.waitForExistence(timeout: 5))
        addedBy.tap()
        let joan = app.buttons["Joan (3)"]
        XCTAssertTrue(joan.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Ian (9)"].exists)
        snap("08-added-by")
        joan.tap()
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["3 recipes"].waitForExistence(timeout: 5))
        snap("09-added-by-joan")
    }

    private enum ImportScreen: String, CaseIterable { case recipeFile, backup }

    private func openImport(_ screen: ImportScreen) {
        tapTab("Settings")
        let target: XCUIElement
        switch screen {
        case .recipeFile:
            scrollTo(app.buttons["Add recipes"].firstMatch).tap()
            target = app.buttons["addRecipe.file"]
        case .backup:
            target = app.buttons["settings.import"]
        }
        scrollTo(target).tap()
    }

    private func scrollTo(_ element: XCUIElement) -> XCUIElement {
        _ = element.waitForExistence(timeout: 3)
        for _ in 0..<4 where !(element.exists && element.isHittable) { app.swipeUp() }
        XCTAssertTrue(element.exists && element.isHittable, "\(element) isn’t on screen")
        return element
    }

    /// Either import screen takes a backup, a recipe file or both in one, and a second import adds nothing.
    func testBothScreensImportTheSameFiles() {
        let soup = #"{"id":"test-soup","name":"Test Soup","ingredients":["peas"]}"#, tart = #"{"name":"Test Tart"}"#
        let pie = #"{"name":"Pecan Pie","notes":"From the file"}"#
        let files: [(name: String, json: String, recipes: String)] = [
            ("backup", #"{"guests":[{"id":"test-guest","name":"Test Guest"}],"dishes":[\#(soup)],"events":[]}"#, "1 new"),
            ("recipes", #"{"recipes":[\#(soup),\#(tart),\#(pie)]}"#, "2 new · 1 updated"),
            ("both", #"{"dishes":[\#(soup)],"recipes":[\#(soup),\#(tart)]}"#, "2 new"),
        ]
        for screen in ImportScreen.allCases {
            for file in files {
                launch(importFile: file.json)
                openImport(screen)
                let confirm = app.buttons["import.confirm"]
                XCTAssertTrue(confirm.waitForExistence(timeout: 5), "\(file.name) from \(screen)")
                XCTAssertTrue(shows(file.recipes), "\(file.name) from \(screen)")
                XCTAssertTrue(app.staticTexts["Test Soup"].exists)
                if file.name == "recipes" { snap("10-import-\(screen.rawValue)") }
                confirm.tap()
                XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
                sleep(3) // the message at the bottom of the screen goes away

                app.buttons[screen == .backup ? "settings.import" : "addRecipe.file"].tap()
                XCTAssertTrue(app.staticTexts["import.nothing"].waitForExistence(timeout: 5), "\(file.name) twice from \(screen)")
                XCTAssertFalse(confirm.isEnabled)
            }
        }
    }

    private func shows(_ text: String) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch.exists
    }

    func testAFileWithNothingInItSaysSo() {
        for screen in ImportScreen.allCases {
            launch(importFile: #"{"recipes":[]}"#)
            openImport(screen)
            XCTAssertTrue(app.alerts["Can’t import this file"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["There are no recipes, guests or dinners in this file. Nothing was imported."].exists)
            if screen == .recipeFile { snap("11-import-nothing") }
        }
    }

    func testPlanningANewDinner() {
        launch()
        tapTab("Dinners")
        let plan = app.buttons["dinners.plan"]
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        plan.tap()
        let title = app.textFields["event.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Test supper")
        XCTAssertTrue(app.buttons["event.addGuest"].exists)
    }
}
