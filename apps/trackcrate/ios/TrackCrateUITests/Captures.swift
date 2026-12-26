import XCTest

final class Captures:XCTestCase {
    @MainActor func testTC_L10N_01() {
        continueAfterFailure=false
        let app=XCUIApplication()
        func launch(_ language:String="en",dark:Bool=false) {
            app.terminate()
            app.launchEnvironment=["TC_PAGE":"deck","TC_LANG":language,"TC_DARK":dark ? "1":"0"]
            app.launch()
            XCTAssertTrue(app.buttons["item-0"].waitForExistence(timeout:45))
        }
        func capture(_ name:String) {
            Thread.sleep(forTimeInterval:1)
            let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            shot.name=name
            shot.lifetime = .keepAlways
            add(shot)
        }
        func tap(_ id:String) {
            let button=app.buttons[id].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout:15),id)
            button.tap()
        }
        launch()
        capture("en-01-deck-light")
        tap("settings")
        XCTAssertTrue(app.buttons["pro"].waitForExistence(timeout:10))
        capture("en-05-settings")
        tap("pro")
        XCTAssertTrue(app.buttons["Restore Purchases"].waitForExistence(timeout:10))
        capture("en-04-paywall")
        tap("done")
        tap("done")
        tap("Extract Batch")
        XCTAssertTrue(app.staticTexts["Track Inspector"].waitForExistence(timeout:90))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS 'RMS'")).firstMatch.waitForExistence(timeout:10))
        capture("en-03-inspector")
        tap("done")
        tap("share")
        XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout:10))
        capture("en-06-share-card")
        launch(dark:true)
        capture("en-02-deck-dark")
        for lang in ["zh-Hant","ja","de"] {launch(lang);capture(lang+"-deck")}
    }
}
