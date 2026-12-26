import XCTest

final class Captures: XCTestCase {
    @MainActor func testStudio() {
        continueAfterFailure = false
        let app = XCUIApplication()
        func capture(_ name: String) {
            Thread.sleep(forTimeInterval:0.55)
            let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        func wait(_ id: String) {
            XCTAssertTrue(app.descendants(matching:.any)[id].firstMatch.waitForExistence(timeout:60),id)
        }
        func tap(_ id: String) {
            wait(id)
            let target = app.descendants(matching:.any)[id].firstMatch
            let available = XCTNSPredicateExpectation(predicate:NSPredicate(format:"hittable == YES AND enabled == YES"),object:target)
            XCTAssertEqual(XCTWaiter.wait(for:[available],timeout:10),.completed,id)
            target.tap()
        }
        func launch(_ locale: String = "en", dark: Bool = false) {
            app.terminate()
            app.launchArguments = ["-consoleTest","-locale",locale,dark ? "-dark":"-light"]
            app.launch()
            wait("share")
        }
        launch()
        capture("en-01-workbench-light")
        tap("roster")
        wait("glossary")
        capture("en-03-speakers-glossary")
        tap("back")
        tap("settings")
        wait("language")
        wait("privacy")
        let rows = app.descendants(matching:.any)
        XCTAssertLessThan(rows["language"].frame.minY,rows["privacy"].frame.minY)
        capture("en-05-settings")
        tap("pro")
        wait("unlock")
        wait("restore")
        capture("en-04-paywall")
        tap("back")
        tap("back")
        tap("share")
        wait("hide")
        wait("send")
        capture("en-06-share-card")
        launch(dark:true)
        capture("en-02-workbench-dark")
        for tag in ["zh-Hant","ja","de"] {
            launch(tag)
            capture(tag+"-workbench")
        }
    }
}
