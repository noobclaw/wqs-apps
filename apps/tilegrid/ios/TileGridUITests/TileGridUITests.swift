import XCTest

final class TileGridUITests:XCTestCase {
    let app=XCUIApplication()
    override func setUpWithError() throws {
        continueAfterFailure=false
        app.launchArguments=["-fresh","-AppleLanguages","(en)","-AppleLocale","en_US","-offline-test"]
        app.launch()
    }
    func button(_ key:String) {
        let item=app.buttons[key]
        for _ in 0..<4 where !item.exists || !item.isHittable {
            if item.waitForExistence(timeout:1.5), item.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(item.waitForExistence(timeout:6),key)
        XCTAssertTrue(item.isHittable,key)
        item.tap()
    }
    func shot(_ name:String) {
        Thread.sleep(forTimeInterval:0.65)
        let a=XCTAttachment(screenshot:app.screenshot())
        a.name=name; a.lifetime = .keepAlways; add(a)
    }
    func testScreens() {
        XCTAssertTrue(app.buttons["dimensions"].waitForExistence(timeout:8))
        shot("layout-light")
        app.terminate()
        app.launchArguments+=["-dark-test"]
        app.launch(); shot("layout-dark")
        app.terminate(); app.launchArguments.removeLast(); app.launch()
        button("share")
        let toggle=app.switches["hide"]
        XCTAssertTrue(toggle.waitForExistence(timeout:5))
        XCTAssertEqual(toggle.value as? String,"1")
        shot("share")
        toggle.coordinate(withNormalizedOffset:CGVector(dx:0.92,dy:0.5)).tap()
        XCTAssertEqual(toggle.value as? String,"0")
        button("Done")
        app.tabBars.buttons["Materials"].tap(); shot("materials")
        button("pdf")
        XCTAssertTrue(app.buttons["retry"].waitForExistence(timeout:8))
        XCTAssertTrue(app.staticTexts["TileGrid Pro Annual"].exists)
        XCTAssertTrue(app.buttons["privacy"].exists)
        XCTAssertTrue(app.buttons["terms"].exists)
        shot("paywall"); button("close")
        app.tabBars.buttons["Projects"].tap(); shot("projects")
        app.tabBars.buttons["Layout"].tap()
        button("settings"); shot("settings")
        for key in ["privacy","terms","manage"] { XCTAssertTrue(app.buttons[key].exists,key) }
        for lang in ["zh-Hant","ja","de"] {
            button("language"); button(lang)
            shot("settings-"+lang)
            button("dismiss")
            shot("layout-"+lang)
            button("settings")
        }
        app.terminate()
        app.launchArguments+=["-large-test"]
        app.launch(); shot("layout-de-large-text")
    }
    func testOriginAndDimensions() {
        let offset=app.staticTexts["offset"]
        XCTAssertTrue(offset.waitForExistence(timeout:5))
        let initial=offset.label
        button("right")
        let shifted=offset.label
        XCTAssertNotEqual(initial,shifted)
        Thread.sleep(forTimeInterval:0.5)
        app.terminate()
        app.launchArguments.removeFirst()
        app.launch()
        XCTAssertTrue(offset.waitForExistence(timeout:6))
        XCTAssertEqual(offset.label,shifted)
        button("dimensions"); shot("dimensions")
        XCTAssertTrue(app.buttons["Done"].exists)
    }
    func testDeniedPhotos() {
        app.terminate()
        app.launchArguments+=["-denied-test"]
        app.launch()
        button("share")
        let photos=app.buttons["photos"]
        XCTAssertTrue(photos.waitForExistence(timeout:5))
        let enabled=XCTNSPredicateExpectation(predicate:NSPredicate(format:"enabled == true"),object:photos)
        wait(for:[enabled],timeout:8)
        button("photos")
        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout:4))
        button("Cancel")
    }
    func testRoomLimit() {
        app.tabBars.buttons["Projects"].tap(); button("add")
        app.tabBars.buttons["Projects"].tap(); button("add")
        XCTAssertTrue(app.buttons["retry"].waitForExistence(timeout:6))
    }
}
