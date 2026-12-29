import XCTest

final class Screens: XCTestCase {
    let app = XCUIApplication()
    override func setUp() {
        continueAfterFailure = false
        app.launchArguments = ["-ui", "-noPrice", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 15))
    }
    func capture(_ name: String) {
        Thread.sleep(forTimeInterval: 0.65)
        let file = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        file.name = name
        file.lifetime = .keepAlways
        add(file)
    }
    func tap(_ id: String) {
        let element = app.descendants(matching: .any).matching(identifier: id).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 8), id)
        element.tap()
    }
    func testEmptyLibraryRestore() {
        app.terminate()
        app.launchArguments.append("-empty")
        app.launch()
        XCTAssertTrue(app.buttons["restoreZip"].waitForExistence(timeout: 8))
    }
    func testMapEditAndShare() {
        capture("en-light")
        app.terminate()
        app.launchArguments.append("-night")
        app.launch()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 10))
        capture("en-dark")
        app.terminate()
        app.launchArguments.removeAll { $0 == "-night" }
        app.launch()
        tap("Edit")
        XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout: 5))
        app.sliders.firstMatch.adjust(toNormalizedSliderPosition: 0.18)
        capture("editor")
        tap("Profile")
        // Relaunch into the half detent so the rail remains reachable on compact phones.
        app.terminate(); app.launch()
        tap("card")
        XCTAssertTrue(app.descendants(matching: .any)["preview"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.switches["hide"].value as? String, "1")
        capture("share")
        app.switches["hide"].switches.firstMatch.exists
            ? app.switches["hide"].switches.firstMatch.tap() : app.switches["hide"].tap()
        XCTAssertEqual(app.switches["hide"].value as? String, "0")
    }
    func testSettingsAndRetry() {
        tap("settings")
        capture("settings")
        for id in ["privacy", "terms", "manageSubscription"] {
            XCTAssertTrue(app.descendants(matching: .any)[id].waitForExistence(timeout: 5), id)
        }
        tap("units")
        tap("Imperial mi/ft")
        tap("unlock")
        XCTAssertTrue(app.buttons["retry"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["TrackFolio Pro Annual"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "24 hours")).firstMatch.exists)
        for id in ["privacy", "terms"] {
            XCTAssertTrue(app.descendants(matching: .any)[id].firstMatch.isHittable, id)
        }
        capture("paywall")
        tap("retry")
    }
    func testInstantLanguageSwitch() {
        for (language, code, title) in [
            ("繁體中文", "zh-Hant", "剖面"), ("日本語", "ja", "断面図"), ("Deutsch", "de", "Profil"),
        ] {
            tap("settings")
            tap("language")
            tap(language)
            tap("done")
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5))
            capture(code)
        }
    }
}
