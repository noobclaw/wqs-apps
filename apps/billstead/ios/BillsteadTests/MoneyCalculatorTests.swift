import XCTest
import SwiftUI
@testable import Billstead

func testStore(_ owner: XCTestCase) -> DocumentStore {
    let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    owner.addTeardownBlock { try? FileManager.default.removeItem(at:url) }
    return DocumentStore(root:url)
}
final class MoneyCalculatorTests: XCTestCase {
    @MainActor func testFocusedItemBindingFollowsIDAndIgnoresLateWritesAfterDeletion() throws {
        var document = DocumentStore.example()
        let last = try XCTUnwrap(document.items.last)
        let binding = Binding(get:{ document }, set:{ document = $0 }).itemBinding(for:last)
        document.items.removeFirst()
        binding.name.wrappedValue = "Moved"
        XCTAssertEqual(document.items.first?.name,"Moved")
        document.items.removeAll()
        XCTAssertEqual(binding.wrappedValue.id,last.id)
        binding.rate.wrappedValue = 999
        XCTAssertTrue(document.items.isEmpty)
        let replacement = LineItem(name:"New")
        document.items.append(replacement)
        binding.name.wrappedValue = "Late input"
        XCTAssertEqual(document.items,[replacement])
    }

    func testIssueAndAmountEditingGuards() throws {
        var d = DocumentStore.example()
        XCTAssertTrue(d.canIssue)
        XCTAssertTrue(d.canEditAmounts)
        d.convertedTo = UUID()
        XCTAssertFalse(d.canEditAmounts)
        d.convertedTo = nil
        d.kind = .receipt
        XCTAssertFalse(d.canEditAmounts)
        d.kind = .invoice
        try d.record(PaymentRecord(amount:1))
        XCTAssertFalse(d.canEditAmounts)
        XCTAssertFalse(d.canIssue)
        XCTAssertFalse(InvoiceDocument(number:"INV-1").canIssue)
    }

    func testTC_FIN_01_roundingAndTax() throws {
        var d = DocumentStore.example()
        d.items = try [("33.33",3),("19.99",2),("0.10",7)].map {
            LineItem(name:"Service",quantity:Decimal($0.1),rate:try XCTUnwrap(Decimal(string:$0.0)))
        }
        d.taxRate = try XCTUnwrap(Decimal(string:"8.25"))
        d.discount = 5
        XCTAssertEqual(d.totals.subtotal.digits,"140.67")
        XCTAssertEqual(d.totals.discount.digits,"7.03")
        XCTAssertEqual(d.totals.tax.digits,"11.03")
        XCTAssertEqual(d.totals.total.digits,"144.67")
        XCTAssertEqual(MoneyCalculator.round(Decimal(1005)/1000),Decimal(101)/100)
        d.items = [LineItem(name:"Work",rate:120)]
        d.discountKind = .fixed
        d.discount = 10
        d.taxMode = .inclusive
        d.taxRate = 10
        XCTAssertEqual(d.totals.total,110)
        XCTAssertEqual(d.totals.tax,10)
        XCTAssertEqual(MoneyCalculator.parse("19,99"),Decimal(1999)/100)
        XCTAssertNil(MoneyCalculator.parse("10.005"))
        XCTAssertNil(MoneyCalculator.parse("23USD"))
    }
    func testTC_FIN_02_partialAndOverpayment() throws {
        var d = InvoiceDocument(number:"INV-001",client:ClientRecord(name:"Oak"),items:[LineItem(name:"Work",rate:1200)])
        try d.record(PaymentRecord(amount:400))
        XCTAssertEqual(d.totals.balanceDue,800)
        XCTAssertEqual(d.status,.partial)
        XCTAssertThrowsError(try d.record(PaymentRecord(amount:801))) { XCTAssertEqual($0 as? LedgerError,.payment) }
        XCTAssertThrowsError(try d.record(PaymentRecord(amount:0)))
        try d.record(PaymentRecord(amount:800))
        XCTAssertEqual(d.totals.balanceDue,0)
        XCTAssertEqual(d.status,.paid)
        XCTAssertEqual(d.payments.count,2)
    }
    func testTC_FIN_03_conversionAndReceipt() throws {
        let repo = testStore(self)
        var original = try XCTUnwrap(repo.create(.estimate))
        original.items = DocumentStore.example().items
        original.client = ClientRecord(name:"Oak")
        original.taxRate = 10
        original.discount = 5
        XCTAssertTrue(repo.save(original))
        var invoice = try repo.convert(original)
        XCTAssertEqual(invoice.number,"INV-001")
        XCTAssertEqual(invoice.source,"EST-001")
        XCTAssertEqual(invoice.originalTotal,original.totals.total)
        XCTAssertEqual(invoice.client,original.client)
        XCTAssertEqual(invoice.items,original.items)
        XCTAssertEqual(invoice.taxRate,original.taxRate)
        XCTAssertEqual(invoice.discount,original.discount)
        XCTAssertEqual(invoice.totals,original.totals)
        XCTAssertEqual(repo.data.documents.last?.status,.converted)
        XCTAssertThrowsError(try repo.convert(original))
        try invoice.record(PaymentRecord(amount:invoice.totals.total))
        XCTAssertTrue(repo.save(invoice))
        let receipt = try repo.convert(invoice)
        XCTAssertEqual(receipt.kind,.receipt)
        XCTAssertEqual(receipt.totals.balanceDue,0)
        XCTAssertEqual(receipt.source,invoice.number)
        XCTAssertEqual(MoneyCalculator.ledgerBreakdown(repo.data.documents,currency:"USD").total,invoice.totals.total)
    }
    func testTC_FIN_04_statusAndLedger() throws {
        let repo = testStore(self)
        repo.seed()
        var d = DocumentStore.example()
        d.due = Date().addingTimeInterval(-86400)
        XCTAssertEqual(d.status,.draft)
        try d.record(PaymentRecord(amount:400))
        XCTAssertEqual(d.status,.overdue)
        var foreign = d
        foreign.currency = "EUR"
        let bar = MoneyCalculator.ledgerBreakdown(repo.data.documents+[d,foreign],currency:"USD")
        XCTAssertEqual(bar.paid,12800)
        XCTAssertEqual(bar.pending,3450)
        XCTAssertEqual(bar.overdue,2485)
        XCTAssertEqual(bar.total,18735)
        try d.record(PaymentRecord(amount:1085))
        XCTAssertEqual(d.status,.paid)
    }
}
