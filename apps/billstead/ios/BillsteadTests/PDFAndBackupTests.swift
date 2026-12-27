import XCTest
import PDFKit
import UIKit
@testable import Billstead

final class PDFAndBackupTests: XCTestCase {
    func testMultilineBlocksFlowAcrossPagesWithItemHeadersOnly() throws {
        var d = DocumentStore.example()
        d.client.address = "Client Street\nClient Suite"
        let profile = BusinessProfile(name:"Studio",address:"Business Road\nBusiness Floor")
        d.items = [LineItem(name:String(repeating:"Installation and assembly\n",count:100) + "LastItemLine",rate:85)]
        d.notes = String(repeating:"Payment instructions and delivery details\n",count:120) + "LastNoteLine"
        d.terms = "TermsStart\nTermsEnd"
        for paper in PaperSize.allCases {
            d.paper = paper
            let data = try PDFInvoiceRenderer.render(d,profile:profile)
            let pdf = try XCTUnwrap(PDFDocument(data:data))
            XCTAssertGreaterThan(pdf.pageCount,4)
            let text = try XCTUnwrap(pdf.string)
            for marker in ["Client Street","Client Suite","Business Road","Business Floor",
                           "LastItemLine","LastNoteLine","TermsStart","TermsEnd"] {
                XCTAssertTrue(text.contains(marker),marker)
            }
            XCTAssertEqual(text.components(separatedBy:"Installation and assembly").count-1,100)
            XCTAssertEqual(text.components(separatedBy:"Payment instructions and delivery details").count-1,120)
            let last = try XCTUnwrap(pdf.page(at:pdf.pageCount-1)?.string)
            XCTAssertFalse(last.contains(tr("Description")))
        }
    }

    @MainActor func testBackgroundBackupRestoreRollbackAndSharedFileCleanup() async throws {
        let source = testStore(self), target = testStore(self)
        source.seed()
        let file = try await source.backupFile()
        defer { file.remove() }
        try await target.restore(from:file.url)
        XCTAssertEqual(target.data,source.data)
        XCTAssertFalse(target.transferring)
        try Data([1,2,3]).write(to:file.url)
        do {
            try await target.restore(from:file.url)
            XCTFail("Corrupt ZIP accepted")
        } catch { XCTAssertEqual(error as? LedgerError,.damaged) }
        XCTAssertFalse(target.transferring)
        XCTAssertEqual(target.data,source.data)
        let directory = file.url.deletingLastPathComponent()
        file.remove()
        XCTAssertFalse(FileManager.default.fileExists(atPath:directory.path))
        let stale = try SharedFile(Data(),name:"old.csv")
        defer { stale.remove() }
        try FileManager.default.setAttributes([.modificationDate:Date().addingTimeInterval(-172800)],
                                              ofItemAtPath:stale.url.deletingLastPathComponent().path)
        SharedFile.pruneStale()
        XCTAssertFalse(FileManager.default.fileExists(atPath:stale.url.path))
    }

    func testLogoFitPreservesBothOrientationsAndSmallImages() {
        XCTAssertEqual(logoSize(CGSize(width:1440,height:360)),CGSize(width:720,height:180))
        XCTAssertEqual(logoSize(CGSize(width:500,height:1000)),CGSize(width:360,height:720))
        XCTAssertEqual(logoSize(CGSize(width:170,height:54)),CGSize(width:170,height:54))
    }

    func testTC_PDF_01_vectorPagesAndText() throws {
        let logo = UIGraphicsImageRenderer(size:CGSize(width:96,height:96)).image { ctx in
            UIColor.systemTeal.setFill()
            ctx.fill(CGRect(x:0,y:0,width:96,height:96))
        }
        let profile = BusinessProfile(name:"Werkstatt",logo:try XCTUnwrap(logo.pngData()))
        var d = DocumentStore.example()
        d.items = (1...25).map { LineItem(name:"家具設計 · Innenausstattungsarbeiten \($0)",rate:100) }
        d.signature = [[.zero,CGPoint(x:0.3,y:0.7),CGPoint(x:0.95,y:0.2)]]
        let data = try PDFInvoiceRenderer.render(d,profile:profile)
        let file = try SharedFile(data,name:"Test.pdf")
        defer { try? FileManager.default.removeItem(at:file.url.deletingLastPathComponent()) }
        XCTAssertGreaterThan(try Data(contentsOf:file.url).count,2048)
        let pdf = try XCTUnwrap(PDFDocument(url:file.url))
        XCTAssertGreaterThanOrEqual(pdf.pageCount,2)
        let text = try XCTUnwrap(pdf.string)
        XCTAssertTrue(text.contains(d.number))
        XCTAssertTrue(text.contains(Decimal(2750).money("USD")))
        XCTAssertFalse(text.lowercased().contains("watermark"))
        for i in 0..<2 {
            let page = try XCTUnwrap(pdf.page(at:i)?.string)
            XCTAssertTrue(page.contains(tr("Description")))
            XCTAssertTrue(page.contains("Innenausstattungsarbeiten"))
        }
        XCTAssertFalse(PDFInvoiceRenderer.verify(data,number:d.number,total:"999999999"))
        XCTAssertFalse(PDFInvoiceRenderer.verify(Data(data.prefix(1024)),number:d.number,total:"1"))
        d.signature = []
        let plain = try PDFInvoiceRenderer.render(d,profile:BusinessProfile(name:"Werkstatt"))
        XCTAssertGreaterThan(data.count,plain.count)
    }
    @MainActor func testTC_PDF_02_paperAndPrinting() async throws {
        for (paper,width,height) in [(PaperSize.a4,595,842),(.letter,612,792)] {
            var d = DocumentStore.example()
            d.paper = paper
            let data = try PDFInvoiceRenderer.render(d,profile:BusinessProfile())
            let page = try XCTUnwrap(PDFDocument(data:data)?.page(at:0))
            XCTAssertEqual(page.bounds(for:.mediaBox).width,CGFloat(width),accuracy:1)
            XCTAssertEqual(page.bounds(for:.mediaBox).height,CGFloat(height),accuracy:1)
            XCTAssertTrue(UIPrintInteractionController.canPrint(data))
        }
    }
    func testTC_DAT_01_reopenAfterEachEdit() throws {
        let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:url) }
        let store = DocumentStore(root:url)
        var d = try XCTUnwrap(store.create(.invoice))
        d.client = ClientRecord(name:"東京工房",email:"test@example.org",address:"新宿")
        XCTAssertTrue(store.save(d))
        XCTAssertEqual(DocumentStore(root:url).data.documents,[d])
        d.notes = "In progress…"
        d.items.append(LineItem(name:"Wood",quantity:3,rate:Decimal(3333)/100))
        XCTAssertTrue(store.save(d))
        XCTAssertEqual(DocumentStore(root:url).data.documents,[d])
    }
    func testTC_DAT_01_issuedEditIsRecoverable() throws {
        let db = testStore(self)
        db.seed()
        var issued = try XCTUnwrap(db.data.documents.first)
        let originalTotal = issued.totals.total
        issued.items.append(LineItem())
        XCTAssertTrue(db.save(issued))
        var recovered = try XCTUnwrap(db.data.documents.first)
        XCTAssertEqual(recovered.status,.draft)
        recovered.items[2].name = "Delivery"
        recovered.items[2].rate = 100
        XCTAssertTrue(db.save(recovered))
        XCTAssertEqual(db.data.documents.first?.status,.pending)
        XCTAssertEqual(db.data.documents.first?.totals.total, originalTotal + 110)
    }
    func testTC_DAT_02_portableAndTransactional() throws {
        let source = testStore(self)
        let client = ClientRecord(name:"A, \"B\"",address:"First\nSecond")
        XCTAssertTrue(source.update {
            $0.clients = [client]
            $0.catalog = [CatalogItem(name:"Oak",rate:Decimal(1999)/100,unit:"m")]
        })
        for n in 1...50 {
            var d = try XCTUnwrap(source.create(.invoice))
            d.client = client
            d.items = [LineItem(name:"Oak",quantity:Decimal(n),rate:Decimal(1999)/100)]
            try d.record(PaymentRecord(amount:Decimal(n)))
            XCTAssertTrue(source.save(d))
            if n == 1 {
                try source.completed(d,pdf:PDFInvoiceRenderer.render(d,profile:source.data.profile))
            }
        }
        let archive = try source.backup()
        XCTAssertEqual(StoredZIP.crc32(Data("123456789".utf8)),0xcbf43926)
        let files = try StoredZIP.unpack(archive)
        for name in ["manifest.json","backup.json","documents.csv","payments.csv","clients.csv","catalog.csv"] {
            XCTAssertNotNil(files[name])
        }
        XCTAssertEqual(try CSV.decode(XCTUnwrap(files["documents.csv"])).count,51)
        XCTAssertEqual(try CSV.decode(XCTUnwrap(files["payments.csv"])).count,51)
        var imported = LedgerData()
        try CSV.merge(XCTUnwrap(files["clients.csv"]),clients:true,into:&imported)
        try CSV.merge(XCTUnwrap(files["catalog.csv"]),clients:false,into:&imported)
        XCTAssertEqual(imported.clients.first?.name,client.name)
        XCTAssertEqual(imported.clients.first?.address,client.address)
        XCTAssertEqual(imported.catalog.first?.rate,Decimal(1999)/100)
        let target = testStore(self)
        try target.restore(archive)
        XCTAssertEqual(target.data.documents.count,50)
        XCTAssertEqual(target.data.documents,source.data.documents)
        XCTAssertEqual(target.data.documents.map(\.totals),source.data.documents.map(\.totals))
        XCTAssertEqual(target.data.documents.map(\.status),source.data.documents.map(\.status))
        XCTAssertEqual(target.data.clients,source.data.clients)
        XCTAssertEqual(target.data.catalog,source.data.catalog)
        let restored = try StoredZIP.unpack(target.backup())
        let pdfKey = try XCTUnwrap(files.keys.first { $0.hasSuffix(".pdf") })
        XCTAssertEqual(restored[pdfKey],files[pdfKey])
        var corrupt = archive
        corrupt[77] ^= 1
        let before = target.data
        XCTAssertThrowsError(try target.restore(corrupt))
        XCTAssertThrowsError(try target.restore(Data(archive.dropLast())))
        XCTAssertEqual(target.data,before)
    }
}
