import PDFKit
import StoreKitTest
import UIKit
import XCTest

@testable import FormDock

final class IntegrationTests: XCTestCase {
    func testPDF01RotatedCropVectorTextAndSource() throws {
        let root = try Checks.temp()
        defer { try? FileManager.default.removeItem(at: root) }
        let demo = PDFDocument(data: Demo.pdf())!
        XCTAssertEqual(demo.pageCount, 4)
        for index in 0..<4 {
            let page = try XCTUnwrap(demo.page(at: index))
            page.setBounds(CGRect(x: 15, y: 17, width: 566, height: 770), for: .cropBox)
            page.rotation = index * 90
        }
        let data = try XCTUnwrap(demo.dataRepresentation())
        var draft = try PDFEngine.inspect(data, name: Demo.name)
        let source = root.appendingPathComponent("original.pdf")
        let copy = root.appendingPathComponent("copy.pdf")
        try Disk.protect(data, at: source)
        for index in 0..<4 {
            draft.fields += [
                Field(
                    page: index, kind: .text, value: "München 東京 中文 José \(index)", xNorm: 0.1, yNorm: 0.22,
                    wNorm: 0.7),
                Field(page: index, kind: .check, xNorm: 0.9, yNorm: 0.7, wNorm: 0.04),
                Field(page: index, kind: .date, value: "12/26/2026"),
                Field(page: index, kind: .initials, autograph: Checks.signature, yNorm: 0.8),
            ]
        }
        try PDFEngine.flatten(draft, source: source, to: copy)
        XCTAssertEqual(try Data(contentsOf: source), data)
        XCTAssertEqual(Disk.digest(try Data(contentsOf: source)), draft.sha256)
        XCTAssertGreaterThan(try Data(contentsOf: copy).count, 2048)
        let pdf = try XCTUnwrap(PDFDocument(url: copy))
        XCTAssertEqual(pdf.pageCount, 4)
        for index in 0..<4 {
            let page = try XCTUnwrap(pdf.page(at: index))
            let bounds = page.bounds(for: .mediaBox)
            XCTAssertEqual(bounds.width, index % 2 == 0 ? 566 : 770, accuracy: 0.5)
            XCTAssertEqual(bounds.height, index % 2 == 0 ? 770 : 566, accuracy: 0.5)
            XCTAssertTrue(page.annotations.isEmpty)
            let contents = try XCTUnwrap(page.string)
            XCTAssertTrue(contents.contains("München"))
            XCTAssertTrue(contents.contains("東京"))
            XCTAssertTrue(contents.contains("José"))
            XCTAssertFalse(contents.contains("FormDock"))
            let match = try XCTUnwrap(pdf.findString("München", withOptions: []).first { $0.pages.contains(page) })
            let box = match.bounds(for: page)
            XCTAssertEqual(box.minX / bounds.width, 0.1175, accuracy: 0.03)
            XCTAssertEqual(box.midY / bounds.height, 0.75, accuracy: 0.04)
        }
        XCTAssertThrowsError(try PDFEngine.flatten(draft, source: source, to: source))
        XCTAssertThrowsError(try PDFEngine.verify(copy, count: 5))
    }

    func testPDF02() throws {
        var source = Demo.pdf()
        XCTAssertFalse(try PDFEngine.inspect(source, name: Demo.name).hasDigitalSignature)
        source.append(Data("\n% << /Type /Sig /ByteRange [0 50 60 100] >>\n".utf8))
        XCTAssertTrue(try PDFEngine.inspect(source, name: Demo.name).hasDigitalSignature)
        XCTAssertThrowsError(try PDFEngine.inspect(Data(), name: "empty.pdf"))
    }

    @MainActor func testDAT01AndIAP01RealExportsAndRelaunch() async throws {
        let root = try Checks.temp()
        defer { try? FileManager.default.removeItem(at: root) }
        var workspace = Workspace(directory: root)
        var lease = try XCTUnwrap(workspace.drafts.first)
        XCTAssertEqual(lease.inspection.blankPages, [4])
        lease.fields.append(Field(page: 3, kind: .initials, autograph: Checks.signature))
        XCTAssertTrue(workspace.commit(lease))
        workspace = Workspace(directory: root)
        let restored = try XCTUnwrap(workspace.drafts.first)
        XCTAssertEqual(restored.fields, lease.fields)
        XCTAssertTrue(restored.inspection.ready)
        for _ in 0..<2 {
            let output = try await workspace.export(try XCTUnwrap(workspace.draft(lease.id)), pro: false)
            try PDFEngine.verify(output, count: 4)
            try FileManager.default.removeItem(at: output)
        }
        XCTAssertEqual(workspace.ledger.remaining, 1)
        let second = try workspace.add(Demo.pdf(), name: "second.pdf")
        let output = try await workspace.export(second, pro: false)
        try FileManager.default.removeItem(at: output)
        workspace.remove(second)
        workspace = Workspace(directory: root)
        let third = try workspace.add(Demo.pdf(), name: "third.pdf")
        do {
            _ = try await workspace.export(third, pro: false)
            XCTFail("Missing gate")
        } catch Failure.limit {}
        XCTAssertEqual(workspace.ledger.remaining, 0)
        XCTAssertTrue(workspace.ledger.allowed(lease.id, pro: false))
    }

    @MainActor func testIAP02StoreKitPurchaseAndEntitlementRestore() async throws {
        let session = try SKTestSession(configurationFileNamed: "FormDock")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }
        let store = Store()
        await store.load()
        XCTAssertNotNil(store.product)
        await store.purchase()
        XCTAssertTrue(store.pro)
        let relaunched = Store()
        await relaunched.refresh()
        XCTAssertTrue(relaunched.pro)
        let reinstalled = Store()
        await reinstalled.restore()
        XCTAssertTrue(reinstalled.pro)
        let ledger = Ledger(exports: [UUID(), UUID()])
        XCTAssertTrue(ledger.allowed(UUID(), pro: reinstalled.pro))
    }

    @MainActor func testSHR01AndL10N01() throws {
        var draft = Checks.draft
        draft.name = "Private.pdf"
        draft.fields = [Field(page: 0, kind: .text, value: "Personal", reused: true)]
        let hidden = CardStats([draft], hidden: true)
        XCTAssertTrue(hidden.names.isEmpty)
        XCTAssertEqual(hidden.rate, 20)
        XCTAssertEqual(hidden.reused, 1)
        XCTAssertEqual(CardStats([draft], hidden: false).names, [draft.name])
        let image = try XCTUnwrap(SummaryCard(stats: hidden).render()?.cgImage)
        XCTAssertEqual(image.width, 1080)
        XCTAssertEqual(image.height, 1350)
        XCTAssertEqual(Languages.bundles.count, 10)
        for bundle in Languages.bundles.values {
            XCTAssertNotEqual(bundle.localizedString(forKey: "continue", value: nil, table: nil), "continue")
        }
        XCTAssertNotNil(UIFont(name: "BricolageGrotesque-SemiBold", size: 24))
    }
}
