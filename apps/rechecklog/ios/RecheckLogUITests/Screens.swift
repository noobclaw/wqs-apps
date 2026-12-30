import XCTest

final class Screens: XCTestCase {
    @MainActor lazy var app = XCUIApplication()

    @MainActor func launch(_ language: String = "en", dark: Bool = false) {
        app.launchArguments = ["-sampleTest","-denyCamera","-language",language,"-AppleLanguages","(\(language))",
                               "-AppleLocale",language,"-ApplePersistenceIgnoreState","YES"]
        if dark { app.launchArguments.append("-darkTest") }
        app.launch()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout:25))
        XCTAssertTrue(app.staticTexts["Oakridge Unit 4B"].exists || app.buttons["jobs"].exists)
    }
    @MainActor func capture(_ name: String) {
        // Keep the original device pixels in xcresult for the CI exporter.
        Thread.sleep(forTimeInterval:0.65)
        let data = XCUIScreen.main.screenshot().pngRepresentation
        XCTAssertGreaterThan(data.count,10000)
        let shot = XCTAttachment(data:data,uniformTypeIdentifier:"public.png")
        shot.name = name+".png"
        shot.lifetime = .keepAlways
        add(shot)
    }
    @MainActor func tap(_ id: String) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout:10),id)
        button.tap()
    }
    @MainActor func test_TC_UI_01() {
        continueAfterFailure = false
        launch()
        capture("walk-light")
        tap("recheck")
        XCTAssertTrue(app.buttons["switchMode"].waitForExistence(timeout:8))
        capture("recheck")
        let note = app.staticTexts["inspectionNote"]
        XCTAssertTrue(note.exists)
        XCTAssertLessThanOrEqual(note.frame.maxY,app.buttons["reopen"].frame.minY)
        let curtain = app.descendants(matching:.any)["curtain"].firstMatch
        XCTAssertTrue(curtain.waitForExistence(timeout:5))
        curtain.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).press(forDuration:0.2,
            thenDragTo:curtain.coordinate(withNormalizedOffset:CGVector(dx:0.72,dy:0.5)))
        tap("switchMode")
        tap("handover")
        let share = app.buttons["sharePDF"]
        XCTAssertTrue(share.waitForExistence(timeout:10))
        let ready = XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:share)
        XCTAssertEqual(XCTWaiter.wait(for:[ready],timeout:30),.completed)
        capture("handover")
        let progress = app.buttons["progressCard"]
        XCTAssertTrue(progress.isHittable)
        XCTAssertLessThanOrEqual(progress.frame.maxY,app.buttons["walk"].frame.minY + 1)
        tap("walk")
        tap("settings")
        XCTAssertTrue(app.buttons["plans"].waitForExistence(timeout:10))
        capture("settings")
        tap("plans")
        XCTAssertTrue(app.staticTexts["Compare plans"].waitForExistence(timeout:10))
        capture("paywall")
        let terms = app.descendants(matching:.any)["legalTerms"].firstMatch
        XCTAssertTrue(terms.isHittable)
        XCTAssertLessThanOrEqual(terms.frame.maxY,app.windows.firstMatch.frame.maxY)
        app.terminate()
        launch()
        tap("sharecard")
        XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout:8))
        capture("sharecard")
        app.terminate()
        launch(dark:true)
        capture("walk-dark")
        app.terminate()
        for (code,title) in [("zh-Hant","巡檢"),("ja","巡回"),("de","Rundgang")] {
            launch(code)
            XCTAssertTrue(app.buttons["walk"].label.contains(title))
            capture("walk-"+code)
            app.terminate()
        }
    }
    @MainActor func test_TC_CAP_05() {
        launch()
        tap("log")
        tap("Camera")
        for label in ["Open Settings","Library","Files"] {
            XCTAssertTrue(app.buttons[label].waitForExistence(timeout:8),label)
        }
    }
}
