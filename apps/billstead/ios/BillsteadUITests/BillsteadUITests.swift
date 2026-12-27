import XCTest

final class BillsteadUITests: XCTestCase {
    private let app = XCUIApplication()
    private func launch(dark: Bool = false, exhausted: Bool = false, seed: Bool = true) {
        continueAfterFailure = false
        app.launchArguments = ["-billstead-reset","-billstead-lang","en","-billstead-appearance",dark ? "dark" : "light",
                               "-AppleLanguages","(en)","-AppleLocale","en_US"]
        if seed { app.launchArguments.append("-billstead-seed-demo") }
        if exhausted { app.launchArguments.append("-billstead-exhaust-free") }
        app.launch()
        visible(app.buttons["home.settings"])
    }
    private func visible(_ element:XCUIElement,file:StaticString = #filePath,line:UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout:6),element.description,file:file,line:line)
        XCTAssertTrue(element.isHittable,element.description,file:file,line:line)
    }
    private func tap(_ id: String) {
        let button = app.buttons[id].firstMatch
        visible(button)
        button.tap()
    }
    private func tapPDFAction(_ id: String) {
        XCTAssertTrue(app.otherElements["pdf.document"].waitForExistence(timeout: 6))
        let button = app.buttons[id].firstMatch
        visible(button)
        let enabled = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: button)
        wait(for: [enabled], timeout: 6)
        button.tap()
    }
    private func capture(_ name:String) {
        let attachment = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    func testTC_SET_01_L10N_02_SHR_01_liveSwitchAndCard() {
        launch()
        XCTAssertEqual(app.staticTexts["outstanding"].label,"$4,850.00")
        capture("en-01-ledger-light")
        tap("home.share")
        let mask = app.switches["mask"].firstMatch
        visible(mask)
        XCTAssertEqual(mask.value as? String,"1")
        XCTAssertTrue(app.images["card"].waitForExistence(timeout: 6))
        capture("en-05-share-card")
        mask.coordinate(withNormalizedOffset:CGVector(dx:0.92,dy:0.5)).tap()
        XCTAssertEqual(mask.value as? String,"0")
        tap("card.done")
        for (language,title,heading) in [("zh-Hant","設定","未收餘額"),("ja","設定","未入金残高"),("de","Einstellungen","Offener Betrag")] {
            tap("home.settings")
            let first = app.buttons["settings.language"], second = app.buttons["settings.privacy"]
            visible(first)
            visible(second)
            XCTAssertLessThan(first.frame.midY,second.frame.midY)
            XCTAssertLessThan(second.frame.maxY,app.frame.maxY)
            XCTAssertLessThan(app.buttons["settings.pro"].frame.midY,first.frame.midY)
            if language == "zh-Hant" {
                XCTAssertTrue(first.label.contains("Language"))
                XCTAssertTrue(second.label.contains("Privacy Policy"))
                capture("en-04-settings")
            }
            first.tap()
            tap("language." + language)
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout:5))
            app.navigationBars[title].buttons.firstMatch.tap()
            visible(app.staticTexts[heading])
            capture(language + "-ledger")
        }
    }
    func testTC_IAP_01_fourthExportOpensPaywallFirst() {
        launch(exhausted:true)
        tap("document.INV-1048")
        visible(app.buttons["preview"])
        XCTAssertTrue((app.buttons["edit.tax"].value as? String ?? "").contains("1,485.00"))
        let ready = expectation(for:NSPredicate(format:"value == %@", "INV-1048"), evaluatedWith:app.buttons["preview"])
        wait(for:[ready],timeout:5)
        capture("en-02-editor-pdf")
        tap("export")
        for id in ["unlock","restore","paywall.privacy","paywall.close"] { visible(app.buttons[id]) }
        XCTAssertTrue(app.staticTexts["price"].waitForExistence(timeout:4))
        XCTAssertFalse(app.staticTexts["price"].label.isEmpty)
        XCTAssertTrue(app.staticTexts["Unlimited documents"].exists)
        XCTAssertTrue(app.staticTexts["Full ZIP and CSV backups"].exists)
        capture("en-03-paywall")
        tap("paywall.close")
        visible(app.buttons["export"])
    }
    func testTC_UI_01_darkAndFilter() {
        launch(dark:true)
        visible(app.buttons["document.INV-1048"])
        capture("en-06-ledger-dark")
        tap("filter.Overdue")
        visible(app.buttons["document.INV-1047"])
        XCTAssertFalse(app.buttons["document.INV-1048"].exists)
    }
    func testDeleteFocusedLastItemAndContinueEditing() {
        launch(seed:false)
        tap("new.invoice")
        tap("edit.item")
        let name = app.textFields["item.name"]
        name.tap()
        name.typeText("Temporary")
        tap("item.delete")
        visible(app.buttons["export"])
        XCTAssertFalse(app.buttons["edit.item"].exists)
        tap("edit.client")
        visible(app.textFields["client.name"])
    }

    func testTC_OFF_01_createCalculateAndPreview() {
        launch(seed:false)
        tap("new.invoice")
        tap("edit.client")
        let client = app.textFields["client.name"]
        client.tap()
        client.typeText("West Studio")
        tap("form.done")
        tap("edit.item")
        let name = app.textFields["item.name"]
        name.tap()
        name.typeText("Repair")
        let rate = app.textFields["Rate"].firstMatch
        rate.tap()
        rate.typeText("250")
        tap("form.done")
        tap("edit.tax")
        let tax = app.textFields["Tax"].firstMatch
        tax.tap()
        tax.typeText("10")
        tap("form.done")
        XCTAssertTrue((app.buttons["edit.tax"].value as? String ?? "").contains("275.00"))
        tap("export")
        visible(app.buttons["pdf.share"])
        visible(app.buttons["pdf.print"])
        XCTAssertFalse(app.buttons["unlock"].exists)
        tap("pdf.done")
        visible(app.buttons["export"])
    }
    func testTC_PDF_02_shareSheet() {
        launch()
        tap("document.INV-1048")
        tap("export")
        tapPDFAction("pdf.share")
        let actions = app.descendants(matching:.any).matching(NSPredicate(format:"label IN %@",["Copy","Save to Files","AirDrop","Print"]))
        XCTAssertTrue(actions.firstMatch.waitForExistence(timeout:8))
    }
    func testTC_PDF_02_printSheet() {
        launch()
        tap("document.INV-1048")
        tap("export")
        tapPDFAction("pdf.print")
        let options = app.descendants(matching:.any).matching(NSPredicate(format:"label IN %@",["Printer","Select Printer","Print Options","No Printer Selected"]))
        XCTAssertTrue(options.firstMatch.waitForExistence(timeout:8))
    }
}
