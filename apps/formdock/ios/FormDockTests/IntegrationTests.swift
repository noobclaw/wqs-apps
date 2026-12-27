import PDFKit
import StoreKitTest
import SwiftUI
import UIKit
import XCTest

@testable import FormDock

final class IntegrationTests: XCTestCase {
    func testSignedScanWithOnlyInkAndCheckmark() throws {
        let root = try Checks.temp()
        defer { try? FileManager.default.removeItem(at: root) }
        let bounds = CGRect(x: 0, y: 0, width: 612, height: 792)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scan = UIGraphicsImageRenderer(bounds: bounds, format: format).image { image in
            UIColor.white.setFill()
            image.fill(bounds)
            UIColor.lightGray.setFill()
            for row in 1...18 {
                image.fill(CGRect(x: 42, y: row * 24, width: 500 - row * 9, height: 3))
            }
        }
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { output in
            output.beginPage()
            scan.draw(in: bounds)
        }
        let original = try XCTUnwrap(PDFDocument(data: data))
        let page = try XCTUnwrap(original.page(at: 0))
        XCTAssertTrue((page.string ?? "").trimmed.isEmpty)
        let source = root.appendingPathComponent("scan.pdf")
        let copy = root.appendingPathComponent("signed.pdf")
        try Disk.protect(data, at: source)
        var draft = try PDFEngine.inspect(data, name: "scan.pdf")
        var ink = Checks.signature
        ink.kind = .signature
        draft.fields = [
            Field(page: 0, kind: .signature, autograph: ink, yNorm: 0.72, hNorm: 0.12),
            Field(page: 0, kind: .check, xNorm: 0.8, yNorm: 0.65, wNorm: 0.06),
        ]
        try PDFEngine.flatten(draft, source: source, to: copy)
        try PDFEngine.verify(copy, count: 1, requiresText: false)
        XCTAssertThrowsError(try PDFEngine.verify(copy, count: 1, requiresText: true))
        XCTAssertEqual(try Disk.source(source, draft), data)
        XCTAssertGreaterThan(try Data(contentsOf: copy).count, 2048)
        let pdf = try XCTUnwrap(PDFDocument(url: copy))
        XCTAssertEqual(pdf.pageCount, 1)
        let signed = try XCTUnwrap(pdf.page(at: 0))
        XCTAssertTrue((signed.string ?? "").trimmed.isEmpty)
        XCTAssertEqual(PDFEngine.size(try XCTUnwrap(signed.pageRef)), bounds.size)
        XCTAssertTrue(signed.annotations.isEmpty)

        // The lower part of the scan is entirely white. Both marks must survive flattening.
        let pixels = try XCTUnwrap(CGContext(data: nil, width: 612, height: 792, bitsPerComponent: 8,
            bytesPerRow: 612, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        pixels.setFillColor(gray: 1, alpha: 1)
        pixels.fill(bounds)
        pixels.drawPDFPage(try XCTUnwrap(signed.pageRef))
        let bytes = Data(bytes: try XCTUnwrap(pixels.data), count: 612 * 792)
        for field in draft.fields {
            let r = field.rect(in: bounds.size).integral
            XCTAssertTrue((Int(r.minY)..<Int(r.maxY)).contains { y in
                (Int(r.minX)..<Int(r.maxX)).contains { x in bytes[y * 612 + x] < 128 }
            })
        }
    }

    func testExistingAnnotationFollowsRotatedCropExactlyOnce() throws {
        let doc = try XCTUnwrap(PDFDocument(data: Demo.pdf()))
        let mark = CGRect(x: 100, y: 120, width: 80, height: 60)
        for index in 0..<4 {
            let page = try XCTUnwrap(doc.page(at: index))
            page.setBounds(CGRect(x: 15, y: 17, width: 566, height: 770), for: .cropBox)
            page.rotation = index * 90
            let annotation = PDFAnnotation(bounds: mark, forType: .square, withProperties: nil)
            annotation.interiorColor = .red
            annotation.color = .red
            page.addAnnotation(annotation)
        }
        let root = try Checks.temp()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("annotated.pdf")
        let copy = root.appendingPathComponent("flat.pdf")
        let data = try XCTUnwrap(doc.dataRepresentation())
        try Disk.protect(data, at: source)
        try PDFEngine.flatten(PDFEngine.inspect(data, name: Demo.name), source: source, to: copy)
        let original = try XCTUnwrap(PDFDocument(data: data))
        let flattened = try XCTUnwrap(PDFDocument(url: copy))
        for index in 0..<4 {
            let ref = try XCTUnwrap(original.page(at: index)?.pageRef)
            let bounds = CGRect(origin: .zero, size: PDFEngine.size(ref))
            let expected = mark.applying(ref.getDrawingTransform(.cropBox, rect: bounds, rotate: 0,
                preserveAspectRatio: true))
            let page = try XCTUnwrap(flattened.page(at: index))
            XCTAssertTrue(page.annotations.isEmpty)
            let pixel = try XCTUnwrap(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            pixel.translateBy(x: -expected.midX, y: -expected.midY)
            pixel.drawPDFPage(try XCTUnwrap(page.pageRef))
            let rgb = Data(bytes: try XCTUnwrap(pixel.data), count: 4)
            XCTAssertGreaterThan(rgb[0], 200)
            XCTAssertLessThan(rgb[1], 80)
            XCTAssertLessThan(rgb[2], 80)
        }
    }

    @MainActor func testHeightChangeKeepsZoom() throws {
        let doc = try XCTUnwrap(PDFDocument(data: Demo.pdf()))
        let view = ScrollPage(page: try XCTUnwrap(doc.page(at: 0)))
        view.frame = CGRect(x: 0, y: 0, width: 360, height: 560)
        view.layoutIfNeeded()
        view.zoomScale = 2.5
        view.frame.size.height -= 48
        view.layoutIfNeeded()
        XCTAssertEqual(view.zoomScale, 2.5, accuracy: 0.001)
    }

    @MainActor func testSettingsOpensAppStoreWriteReview() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "APP_STORE_ID") as? String, "6852371761")
        var opened: [URL] = []
        SettingsView.rate(using: OpenURLAction { url in
            opened.append(url)
            return .handled
        })
        XCTAssertEqual(opened.map(\.absoluteString), ["https://apps.apple.com/app/id6852371761?action=write-review"])
    }

    @MainActor func testVaultShareIsASnapshot() throws {
        let root = try Checks.temp()
        defer { try? FileManager.default.removeItem(at: root) }
        let workspace = Workspace(directory: root)
        let before = workspace.vault
        let copy = try workspace.backupCopy()
        defer { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }
        XCTAssertEqual(copy.lastPathComponent, "FormDock-Vault.json")
        try workspace.save(Vault(profiles: Checks.profiles))
        XCTAssertEqual(try Disk.load(Vault.self, copy), before)
        XCTAssertNotEqual(workspace.vault, before)
    }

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
