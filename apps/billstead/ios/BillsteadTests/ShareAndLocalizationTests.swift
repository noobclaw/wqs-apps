import XCTest
import UIKit
@testable import Billstead

final class ShareAndLocalizationTests: XCTestCase {
    func testTC_SHR_01_realPNGAndMask() throws {
        var d = DocumentStore.example()
        try d.record(PaymentRecord(amount:d.totals.total,date:d.due))
        let masked = ShareSummary([d],profile:BusinessProfile())
        XCTAssertTrue(masked.details.isEmpty)
        XCTAssertEqual(masked.paid,1)
        XCTAssertEqual(masked.punctual,"100%")
        let image = ShareCardRenderer.image(masked)
        let png = try XCTUnwrap(image.pngData())
        let decoded = try XCTUnwrap(UIImage(data:png)?.cgImage)
        XCTAssertEqual(decoded.width,1080)
        XCTAssertEqual(decoded.height,1350)
        let visible = ShareSummary([d],profile:BusinessProfile(),masked:false)
        let details = try XCTUnwrap(visible.details.first)
        XCTAssertTrue(details.contains(d.client.name))
        XCTAssertTrue(details.contains(Decimal(1485).money("USD")))
        XCTAssertNotEqual(ShareCardRenderer.image(visible).pngData(),png)
        d.client.name = "Other"
        XCTAssertEqual(ShareCardRenderer.image(ShareSummary([d],profile:BusinessProfile())).pngData(),png)
    }
    func testTC_L10N_01_nativeBundles() throws {
        func strings(_ code:String,_ name:String) throws -> [String:String] {
            let bundle = try XCTUnwrap(LanguageManager.bundle(code),code)
            let url = try XCTUnwrap(bundle.url(forResource:name,withExtension:"strings"))
            let data = try Data(contentsOf:url)
            let table = try XCTUnwrap(PropertyListSerialization.propertyList(from:data,format:nil) as? [String:String])
            XCTAssertFalse(table.values.contains(where:\.blank))
            return table
        }
        let english = try strings("en","Localizable")
        XCTAssertGreaterThan(english.count,120)
        XCTAssertEqual(LanguageManager.codes.count,10)
        for language in LanguageManager.codes {
            let labels = try strings(language,"Localizable")
            XCTAssertEqual(Set(labels.keys),Set(english.keys))
            XCTAssertNotNil(try strings(language,"InfoPlist")["NSPhotoLibraryAddUsageDescription"])
            if language != "en" { XCTAssertNotEqual(labels["Language"],english["Language"]) }
        }
    }
    func testTC_SET_01_identityAndPermissions() throws {
        let info = try XCTUnwrap(Bundle.main.infoDictionary)
        XCTAssertEqual(info["AppStoreID"] as? String,"6852371927")
        XCTAssertEqual(Bundle.main.bundleIdentifier,"com.qunsheng.billstead")
        XCTAssertEqual(AppConfig.privacyPolicyURL.absoluteString,"https://bigpump.cc/privacy/")
        XCTAssertEqual(AppConfig.supportEmail,"lineascription@gmail.com")
        XCTAssertEqual(info["UIDeviceFamily"] as? [Int],[1])
        XCTAssertEqual(info["UISupportedInterfaceOrientations"] as? [String],["UIInterfaceOrientationPortrait"])
        XCTAssertEqual(info["ITSAppUsesNonExemptEncryption"] as? Bool,false)
        XCTAssertNil(info["NSPhotoLibraryUsageDescription"])
        XCTAssertNotNil(UIFont(name:"SourceSerif4-Semibold",size:26))
        XCTAssertNotNil(Bundle.main.url(forResource:"OFL-SourceSerif4",withExtension:"txt"))
    }
}
