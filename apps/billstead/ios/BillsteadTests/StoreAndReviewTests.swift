import XCTest
import StoreKit
import StoreKitTest
@testable import Billstead

final class StoreAndReviewTests: XCTestCase {
    private func isolatedDefaults() -> UserDefaults {
        let name = UUID().uuidString
        let defaults = UserDefaults(suiteName:name)!
        addTeardownBlock { defaults.removePersistentDomain(forName:name) }
        return defaults
    }
    @MainActor func testTC_IAP_01_successOnlyAndUnique() async throws {
        let defaults = isolatedDefaults()
        let store = StoreManager(defaults:defaults)
        let documents = (0..<4).map { _ in DocumentStore.example() }
        let first = documents[0].id
        XCTAssertFalse(store.finishExport(first,success:false))
        XCTAssertEqual(store.used,0)
        var invalid = documents[0]
        invalid.items.removeAll()
        XCTAssertThrowsError(try PDFInvoiceRenderer.render(invalid,profile:BusinessProfile()))
        XCTAssertEqual(store.used,0)
        for (i,d) in documents.prefix(3).enumerated() {
            XCTAssertTrue(store.allows(d.id))
            let pdf = try PDFInvoiceRenderer.render(d,profile:BusinessProfile())
            XCTAssertTrue(store.finishExport(d.id,success:pdf.count > 2048))
            XCTAssertFalse(store.finishExport(d.id,success:true))
            XCTAssertEqual(store.used,i+1)
        }
        let relaunch = StoreManager(defaults:defaults)
        XCTAssertTrue(relaunch.allows(first))
        XCTAssertFalse(relaunch.allows(documents[3].id))
        XCTAssertFalse(relaunch.finishExport(documents[3].id,success:true))
        XCTAssertFalse(relaunch.unlocked)
    }
    @MainActor func testNoFallbackPriceAndRetryAfterFailedLookup() async throws {
        let session = try SKTestSession(configurationFileNamed:"Billstead")
        session.resetToDefaultState()
        var attempts = 0
        let store = StoreManager(defaults:isolatedDefaults(), fetchProduct: {
            attempts += 1
            if attempts == 1 { return nil }
            return try await Product.products(for:[AppConfig.productID]).first
        })
        XCTAssertNil(store.price)
        await store.load()
        XCTAssertNil(store.price)
        XCTAssertTrue(store.failed)
        XCTAssertFalse(store.loading)
        await store.load()
        XCTAssertEqual(store.price,try XCTUnwrap(store.product).displayPrice)
        XCTAssertFalse(store.failed)
        XCTAssertFalse(store.loading)
        await store.load()
        XCTAssertEqual(attempts,2)
    }

    @MainActor func testCancelledRestoreIsSilentAndCachedEntitlementIsReconciled() async throws {
        let session = try SKTestSession(configurationFileNamed:"Billstead")
        session.clearTransactions()
        let defaults = isolatedDefaults()
        defaults.set(true,forKey:"unlocked")
        let store = StoreManager(defaults:defaults, sync:{ throw StoreKitError.userCancelled })
        XCTAssertTrue(store.unlocked)
        let restored = try await store.restore()
        XCTAssertFalse(restored)
        XCTAssertFalse(store.busy)
        await store.refresh()
        XCTAssertFalse(store.unlocked)
        XCTAssertFalse(StoreManager(defaults:defaults).unlocked)
    }

    @MainActor func testTC_IAP_02_purchaseRestartRestore() async throws {
        let session = try SKTestSession(configurationFileNamed:"Billstead")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }
        let defaults = isolatedDefaults()
        let store = StoreManager(defaults:defaults)
        let fourth = UUID()
        for _ in 1...3 { store.finishExport(UUID(),success:true) }
        XCTAssertFalse(store.allows(fourth))
        await store.load()
        let product = try XCTUnwrap(store.product)
        XCTAssertEqual(product.id,AppConfig.productID)
        XCTAssertEqual(product.displayPrice,store.price)
        try await store.purchase()
        XCTAssertTrue(store.unlocked)
        XCTAssertTrue(store.allows(fourth))
        XCTAssertTrue(StoreManager(defaults:defaults).unlocked)
        let restarted = StoreManager(defaults:isolatedDefaults())
        await restarted.refresh()
        XCTAssertTrue(restarted.unlocked)
        let reinstalled = StoreManager(defaults:isolatedDefaults())
        XCTAssertFalse(reinstalled.unlocked)
        try await reinstalled.restore()
        XCTAssertTrue(reinstalled.unlocked)
    }
    func testTC_REV_01_achievementsAndBoundaries() {
        var now = Date(timeIntervalSince1970:1700000000)
        func fresh() -> ReviewPromptManager { ReviewPromptManager(defaults:isolatedDefaults(),now:{now}) }
        let early = fresh()
        early.achieved(.exported)
        now.addTimeInterval(299)
        early.achieved(.exported)
        XCTAssertFalse(early.showing)
        let blocked = fresh()
        now.addTimeInterval(3600)
        blocked.suppress()
        blocked.achieved(.exported)
        now.addTimeInterval(299)
        blocked.achieved(.exported)
        XCTAssertFalse(blocked.showing)
        let eligible = fresh()
        now.addTimeInterval(300)
        eligible.achieved(.exported)
        XCTAssertFalse(eligible.showing)
        eligible.achieved(.exported)
        XCTAssertTrue(eligible.showing)
        eligible.showing = false
        now.addTimeInterval(29*86400)
        eligible.achieved(.paid)
        XCTAssertFalse(eligible.showing)
        let repeatable = fresh()
        now.addTimeInterval(3*86400)
        repeatable.achieved(.paid)
        XCTAssertTrue(repeatable.showing)
        repeatable.showing = false
        now.addTimeInterval(30*86400)
        repeatable.achieved(.exported)
        repeatable.achieved(.exported)
        XCTAssertTrue(repeatable.showing)
    }
}
