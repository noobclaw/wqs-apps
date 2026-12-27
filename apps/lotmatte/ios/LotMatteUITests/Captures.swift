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
            app.launchArguments = ["-studioTest","-locale",locale,dark ? "-dark":"-light"]
            app.launch()
            wait("samplesReady")
        }
        launch()
        XCTAssertTrue(app.buttons["share"].isHittable)
        capture("en-01-workbench-light")
        tap("settings")
        wait("pro")
        wait("privacy")
        let rows = app.descendants(matching:.any)
        XCTAssertTrue(rows["privacy"].isHittable && rows["language"].isHittable)
        XCTAssertLessThan(rows["language"].frame.minY,rows["privacy"].frame.minY)
        wait("proof")
        capture("en-04-settings")
        tap("pro")
        wait("unlock")
        XCTAssertTrue(rows["restore"].isHittable && rows["privacy"].isHittable)
        capture("en-03-paywall")
        tap("close_action")
        tap("back")
        tap("share")
        wait("send")
        wait("hide")
        wait("proof")
        capture("en-05-share-card")
        launch(dark:true)
        capture("en-06-workbench-dark")
        tap("refine")
        wait("erase")
        tap("dark")
        tap("zoom")
        Thread.sleep(forTimeInterval:1.6)
        capture("en-02-refine-dark")
        for lang in ["zh-Hant","ja","de"] {
            launch(lang)
            capture(lang+"-workbench")
        }
    }
}
