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

    private func launch(link: String? = nil, dark: Bool = false) {
        app.terminate()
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
