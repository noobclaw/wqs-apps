import XCTest
import PDFKit
@testable import TileGrid

final class TileGridTests:XCTestCase {
    @MainActor func testExpiredSubscriptionDoesNotGrantPro() {
        XCTAssertEqual(Store.productID,"com.qunsheng.tilegrid.pro_yearly")
        let now=Date()
        XCTAssertFalse(SubscriptionTerm.isActive(revocationDate:nil,expirationDate:now.addingTimeInterval(-60),now:now))
        Checks.subscription()
    }
    func testLayout() { Checks.geometry() }
    func testUnitsSliversAndBOM() { Checks.quantities() }
    func testPerformanceOffMain() async { await Task.detached { Checks.performance() }.value }
    func testStorageQuotaReview() throws {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at:url)
            try? FileManager.default.removeItem(at:url.appendingPathExtension("bak"))
        }
        try Checks.persistence(url)
    }
    @MainActor func testLockedPDFWhileCalculating() async {
        let studio=Studio()
        studio.plans=[:]
        studio.export(true,false)
        XCTAssertEqual(studio.panel,.unlock)
        XCTAssertFalse(studio.exporting)
    }
    func testPDFAndPrivacy() async throws {
        let p=Geometry.compute(Room.demos[0]), words=Words("en")
        let data=await Task.detached {
            XCTAssertFalse(Thread.isMainThread)
            return Drawing.pdf(p,words,0)
        }.value
        XCTAssertTrue(data.starts(with:Data("%PDF".utf8)))
        let pdf=try XCTUnwrap(PDFDocument(data:data))
        XCTAssertEqual(pdf.pageCount,3)
        XCTAssertTrue(pdf.string?.contains("C-52") == true)
        XCTAssertTrue(pdf.string?.contains("TileGrid") == true)
        await Task.detached {
            let hidden=Drawing.card(p,words,0)
            XCTAssertEqual(hidden.size,CGSize(width:1080,height:1350))
            XCTAssertNotEqual(hidden.pngData(),Drawing.card(p,words,0,false).pngData())
            var renamed=p.room; renamed.name="Private"; renamed.isSample=false
            XCTAssertEqual(hidden.pngData(),Drawing.card(Geometry.compute(renamed),words,0).pngData())
        }.value
    }
    func testLanguages() {
        for lang in languages {
            let words=Words(lang)
            XCTAssertTrue(words("unlock").contains("TileGrid Pro"))
            XCTAssertTrue(words("renewal").contains("24"))
            for key in ["settings","subscribe","per_year","manage","privacy","terms"] {
                XCTAssertNotEqual(words(key),key)
            }
        }
    }
}
