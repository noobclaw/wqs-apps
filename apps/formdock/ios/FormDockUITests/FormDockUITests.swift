import XCTest

final class FormDockUITests: XCTestCase {
    let app = XCUIApplication()
    override func setUpWithError() throws { continueAfterFailure = false }

    private func start(_ options: [String] = ["-reset"]) {
        app.launchArguments = ["-uitest"] + options
        app.launch()
        XCTAssertTrue(app.buttons["continue"].waitForExistence(timeout: 12))
    }

    @discardableResult
    private func tap(_ id: String) -> XCUIElement {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), id)
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == YES AND enabled == YES"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 6), .completed, id)
        button.tap()
        return button
    }

    private func capture(_ name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testDockSettingsLanguagesAndShare() {
        start()
        capture("en-01-dock-light")
        tap("share")
        let toggle = app.switches["hide"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "1")
        capture("en-05-share-card")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "0")
        tap("done")
        for (code, expected) in [("zh-Hant", "繼續簽署"), ("ja", "署名を続ける"), ("de", "Weiter signieren")] {
            tap("settings")
            let language = app.buttons["language"]
            let privacy = app.buttons["privacy"]
            XCTAssertTrue(privacy.waitForExistence(timeout: 5))
            XCTAssertTrue(privacy.isHittable && language.isHittable)
            XCTAssertLessThan(language.frame.minY, privacy.frame.minY)
            if code == "zh-Hant" { capture("en-04-settings") }
            tap("language")
            tap("lang-" + code)
            XCTAssertTrue(app.buttons["privacy"].waitForExistence(timeout: 5))
            tap("done")
            let action = app.buttons["continue"]
            XCTAssertTrue(action.waitForExistence(timeout: 5))
            XCTAssertTrue(action.label.contains(expected), action.label)
            capture(code + "-dock")
        }
        app.terminate()
        start(["-reset", "-dark"])
        capture("en-06-dock-dark")
    }

    func testCanvasSignatureAndRecovery() {
        start()
        tap("page-4")
        tap("text")
        let input = app.textFields["input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("Maya Park")
        tap("save")
        tap("date")
        tap("check")
        tap("sign")
        tap("newSign")
        let pad = app.descendants(matching: .any)["pad"].firstMatch
        XCTAssertTrue(pad.waitForExistence(timeout: 5))
        func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            pad.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
        }
        point(0.12, 0.75).press(forDuration: 0.12, thenDragTo: point(0.35, 0.15))
        point(0.35, 0.15).press(forDuration: 0.12, thenDragTo: point(0.45, 0.76))
        point(0.45, 0.76).press(forDuration: 0.12, thenDragTo: point(0.8, 0.35))
        tap("saveSignature")
        XCTAssertTrue(app.buttons["duplicate"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["sign"].isHittable)
        capture("en-02-canvas-sign")
        tap("duplicate")
        app.terminate()
        start([])
        tap("page-4")
        tap("export")
        XCTAssertTrue(app.buttons["confirm"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Blank page"].exists)
        tap("confirm")
        XCTAssertTrue(app.descendants(matching: .any)["verified"].firstMatch.waitForExistence(timeout: 20))
    }

    func testFreeGateAndPaywall() {
        start()
        for n in 1...3 {
            if n > 1 {
                let row = app.buttons["documentRow"].firstMatch
                XCTAssertTrue(row.waitForExistence(timeout: 6))
                row.press(forDuration: 1.1)
                tap("New draft from original")
            }
            tap("continue")
            tap("export")
            if n < 3 {
                tap("confirm")
                XCTAssertTrue(app.descendants(matching: .any)["verified"].firstMatch.waitForExistence(timeout: 20))
                tap("done")
                tap("back")
            }
        }
        let unlock = app.buttons["unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 8))
        let promise = app.staticTexts["promise"]
        XCTAssertEqual(promise.label, "No subscription. Your original PDFs stay untouched and always accessible.")
        XCTAssertTrue(unlock.isHittable && promise.isHittable)
        XCTAssertLessThanOrEqual(promise.frame.maxY, unlock.frame.minY)
        XCTAssertTrue(app.buttons["restore"].isHittable && app.buttons["privacy"].isHittable)
        XCTAssertTrue(app.staticTexts["price"].exists)
        capture("en-03-paywall")
        tap("closePro")
    }

    func testVaultFieldReuse() {
        start()
        tap("vault")
        tap("editProfile")
        let field = app.textFields["fullName"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Maya Park")
        tap("save")
        tap("done")
        tap("continue")
        tap("shortVault")
        tap("chip-fullName")
        tap("edit")
        let value = app.textFields["input"]
        XCTAssertTrue(value.waitForExistence(timeout: 5))
        XCTAssertEqual(value.value as? String, "Maya Park")
    }

    func testAccessibilitySize() {
        start(["-reset", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        XCTAssertTrue(app.buttons["share"].isHittable)
        XCTAssertTrue(app.buttons["import"].isHittable)
        XCTAssertTrue(app.buttons["settings"].isHittable)
    }
}
