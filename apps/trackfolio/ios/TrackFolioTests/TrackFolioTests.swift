import XCTest
import StoreKit
import StoreKitTest
import UIKit
import Photos
@testable import TrackFolio

final class TrackFolioTests: XCTestCase {
    func fixture(_ file: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: file, withExtension: nil)))
    }
    func testGPX01AndEDT01() throws { try Checks.samplesCheck(fixture) }
    func testGPX01AndUNT01() throws { try Checks.formats() }
    func testGPX02() throws { try Checks.benchmark(limit: 1.5) }
    func testREV01AndIAP01() throws { try Checks.quota() }
    func testDAT01() throws {
        try Checks.persistence(URL.cachesDirectory.appendingPathComponent(UUID().uuidString))
    }
    @MainActor func testPhotoAccess() {
        XCTAssertFalse(ShareCard.canSave(.denied))
        XCTAssertFalse(ShareCard.canSave(.restricted))
        XCTAssertTrue(ShareCard.canSave(.authorized))
    }
    func testSHR01() async throws {
        for name in ["paper", "night", "summit", "printmap"] {
            XCTAssertNotNil(bundleJPG(name), "Missing or unreadable \(name).jpg")
        }
        let a = Analysis(try RouteReader.parse(fixture(samples[0])))
        let labels = ["Distance", "Ascent", "Grade", "Made with TrackFolio"]
        let data = try await Task.detached {
            try [true, false].map { hide in
                let url = try CardArt(a: a, units: Units(imperial: false), hide: hide, captions: labels)
                    .render()
                return try Data(contentsOf: url)
            }
        }.value
        XCTAssertNotEqual(data[0], data[1])
        XCTAssertEqual(UIImage(data: data[0])?.size, CGSize(width: 1080, height: 1350))
    }
    func testExpiredSubscriptionDoesNotGrantPro() throws { try Checks.subscription() }
    @MainActor func testIAP01() async throws {
        let session = try SKTestSession(configurationFileNamed: "TrackFolio")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions(); session.resetToDefaultState() }
        let store = Store()
        await store.load()
        XCTAssertEqual(Store.productID, "com.qunsheng.trackfolio.pro_yearly")
        XCTAssertEqual(store.product?.id, Store.productID)
        XCTAssertEqual(store.product?.type, .autoRenewable)
        XCTAssertEqual(store.product?.subscription?.subscriptionPeriod.unit, .year)
        XCTAssertEqual(store.product?.subscription?.subscriptionPeriod.value, 1)
        XCTAssertFalse(store.product?.displayPrice.isEmpty ?? true)
        session.askToBuyEnabled = true
        await store.transact(restore: false)
        XCTAssertFalse(store.pro)
        XCTAssertEqual(store.status, "pending")
        session.askToBuyEnabled = false
        session.clearTransactions()
        await store.transact(restore: false)
        XCTAssertTrue(store.pro)
        let restored = Store()
        await restored.transact(restore: true)
        XCTAssertTrue(restored.pro)
        XCTAssertEqual(restored.status, "owned")
        XCTAssertFalse(restored.processing)
    }
    @MainActor func testL10N01AndISO01() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "com.qunsheng.trackfolio")
        XCTAssertEqual(policy.absoluteString, "https://bigpump.cc/privacy/")
        XCTAssertEqual(terms.absoluteString, "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")
        for lang in languages {
            XCTAssertNotNil(
                Bundle.main.path(
                    forResource: "InfoPlist", ofType: "strings", inDirectory: nil, forLocalization: lang))
        }
    }
}
