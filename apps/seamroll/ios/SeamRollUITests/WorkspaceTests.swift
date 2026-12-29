import XCTest

final class WorkspaceTests: XCTestCase {
    let app = XCUIApplication()
    override func setUpWithError() throws {
        continueAfterFailure = false
        app.launchEnvironment["SR_THEME"] = "light"
        app.launchArguments = ["-nilPrice","-denyPhotos","-language","en"]
        app.launch()
        XCTAssertTrue(app.buttons["frame0"].waitForExistence(timeout:30))
    }
    func tap(_ id: String) {
        let item = app.descendants(matching:.any)[id].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout:10),id)
        item.tap()
    }
    func shot(_ name: String) {
        Thread.sleep(forTimeInterval:0.7)
        let capture = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        capture.name = name
        capture.lifetime = .keepAlways
        add(capture)
    }
    func testStageAndLoupe() {
        shot("en-01-stage-light")
        app.terminate()
        app.launchEnvironment["SR_THEME"] = "dark"
        app.launch()
        XCTAssertTrue(app.buttons["frame0"].waitForExistence(timeout:30))
        shot("en-02-stage-dark")
        let seam = app.buttons["seam0"]
        if !seam.isHittable { app.swipeUp(velocity:.slow) }
        tap("seam0")
        let label = app.staticTexts["overlap"]
        XCTAssertTrue(label.waitForExistence(timeout:10))
        let value = label.label
        tap("nudge1")
        XCTAssertNotEqual(label.label,value)
        tap("nudge-1")
        XCTAssertEqual(label.label,value)
        shot("en-03-loupe")
        tap("done")
    }
    func testSettingsPaywallAndLanguages() {
        tap("settings")
        XCTAssertTrue(app.buttons["Manage Subscription"].waitForExistence(timeout:10))
        XCTAssertTrue(app.buttons["Privacy Policy"].exists)
        XCTAssertTrue(app.descendants(matching:.any)["Terms of Use"].exists)
        shot("en-05-settings")
        tap("unlock")
        XCTAssertTrue(app.buttons["retry"].waitForExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["SeamRoll Pro Annual"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@", "24 hours")).firstMatch.exists)
        XCTAssertTrue(app.buttons["Privacy Policy"].exists)
        XCTAssertTrue(app.descendants(matching:.any)["Terms of Use"].exists)
        XCTAssertFalse(app.buttons["Subscribe"].exists)
        shot("en-04-paywall")
        tap("retry")
        tap("done")
        for (tag,name) in [("zh-Hant","繁體中文"),("ja","日本語"),("de","Deutsch")] {
            tap("settings")
            tap("language")
            tap(name)
            tap("done")
            shot(tag+"-stage")
        }
        app.terminate()
        app.launchArguments = ["-language","de","-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityL"]
        app.launch()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout:15))
        shot("de-large-text")
    }
    func testFreeCard() {
        tap("card")
        let toggle = app.switches["obscure"].firstMatch
        let save = app.buttons["save"].firstMatch
        func waitForCard() {
            let ready = NSPredicate(format:"exists == true AND enabled == true")
            wait(for:[XCTNSPredicateExpectation(predicate:ready,object:save)],timeout:20)
        }
        XCTAssertTrue(toggle.waitForExistence(timeout:15))
        XCTAssertEqual(toggle.value as? String,"1")
        waitForCard()
        shot("en-06-share-card")
        let nested = toggle.switches.firstMatch
        let control = nested.exists && nested.isHittable ? nested : toggle
        control.tap()

        func switchedOff() -> XCTNSPredicateExpectation {
            XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: toggle)
        }
        // Allow the accessibility value to settle before retrying a missed tap.
        if XCTWaiter.wait(for: [switchedOff()], timeout: 1) == .timedOut {
            if toggle.value as? String == "1" {
                // The accessibility frame can cover either the switch or its entire row.
                let inset = min(control.frame.width / 2, 25)
                control.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
                    .withOffset(CGVector(dx: -inset, dy: 0)).tap()
            }
            wait(for: [switchedOff()], timeout: 4)
        }
        XCTAssertEqual(toggle.value as? String,"0")
        waitForCard()
        save.tap()
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout:15))
    }
}
