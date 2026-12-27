import Foundation
import CoreGraphics

enum DocumentKind: String, Codable, CaseIterable {
    case estimate = "Estimate", invoice = "Invoice", receipt = "Receipt"
    var prefix: String { switch self { case .estimate: "EST"; case .invoice: "INV"; case .receipt: "RCT" } }
}
enum DocumentStatus: String {
    case draft = "Draft", estimate = "Estimate", converted = "Converted", paid = "Paid"
    case pending = "Pending", overdue = "Overdue", partial = "Partial", receipt = "Receipt"
}
enum TaxMode: String, Codable, CaseIterable { case exclusive = "Exclusive", inclusive = "Inclusive" }
enum DiscountKind: String, Codable, CaseIterable { case percent = "%", fixed = "Fixed" }
enum PaperSize: String, Codable, CaseIterable {
    case a4 = "A4", letter = "US Letter"
    var size: CGSize { self == .a4 ? CGSize(width: 595, height: 842) : CGSize(width: 612, height: 792) }
}
struct LineItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var quantity: Decimal = 1
    var rate: Decimal = 0
    var unit = ""
    var amount: Decimal { MoneyCalculator.round(quantity * rate) }
}
struct PaymentRecord: Identifiable, Codable, Equatable {
    var id = UUID()
    var amount: Decimal
    var date = Date()
    var note = ""
}
struct ClientRecord: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var email = ""
    var address = ""
}
struct CatalogItem: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var rate: Decimal = 0
    var unit = ""
}
struct BusinessProfile: Codable, Equatable {
    var name = ""
    var address = ""
    var logo: Data?
    var currency = "USD"
    var taxRate: Decimal = 0
    var taxMode = TaxMode.exclusive
    var prefix = "INV"
    var paper = PaperSize.a4
}
struct InvoiceDocument: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind = DocumentKind.invoice
    var number: String
    var client = ClientRecord()
    var issued = Date()
    var due = Calendar.current.date(byAdding: .day, value: 14, to: Date())!
    var items = [LineItem()]
    var currency = "USD"
    var discount: Decimal = 0
    var discountKind = DiscountKind.percent
    var taxRate: Decimal = 0
    var taxMode = TaxMode.exclusive
    var notes = ""
    var terms = ""
    var signature: [[CGPoint]] = []
    var payments: [PaymentRecord] = []
    var draft = true
    var editingIssued = false
    var source: String?
    var originalTotal: Decimal?
    var convertedTo: UUID?
    var paper = PaperSize.a4
    var totals: Totals { MoneyCalculator.calculate(self) }
    var status: DocumentStatus { MoneyCalculator.status(self) }

    var canEditAmounts: Bool { payments.isEmpty && kind != .receipt && convertedTo == nil }
    var canIssue: Bool { draft && (try? validate()) != nil }

    func validate() throws {
        guard !client.name.blank, !number.blank, !items.isEmpty, items.allSatisfy({
            !$0.name.blank && $0.quantity > 0 && $0.rate >= 0
        }), currency.count == 3 else { throw LedgerError.incomplete }
        guard totals.total > 0, discount >= 0, totals.discount < totals.subtotal,
              taxRate >= 0, taxRate <= 100 else { throw LedgerError.invalid }
        guard totals.amountPaid <= totals.total else { throw LedgerError.payment }
    }
    mutating func record(_ payment: PaymentRecord) throws {
        try validate()
        guard kind == .invoice, payment.amount > 0, payment.amount == MoneyCalculator.round(payment.amount),
              payment.amount <= totals.balanceDue else { throw LedgerError.payment }
        payments.append(payment)
        draft = false
    }
}
struct LedgerData: Codable, Equatable {
    var documents: [InvoiceDocument] = []
    var clients: [ClientRecord] = []
    var catalog: [CatalogItem] = []
    var profile = BusinessProfile()
    var counters: [String: Int] = [:]
    // Immutable PDF blobs are committed before their references become visible.
    var exports: [String: UUID] = [:]
}
enum LedgerError: String, LocalizedError {
    case payment = "Enter a positive payment within the outstanding balance."
    case incomplete = "Add a client, item description, quantity and currency."
    case invalid = "Check the amounts, tax and discount."
    case pdf = "PDF verification failed. Please try again."
    case damaged = "Invalid or damaged file. No data was replaced."
    case storage = "Could not save changes. Check available storage."
    case unavailable = "The App Store is unavailable. Try again later."
    case pending = "Your purchase is awaiting approval."
    case missing = "No purchase was found for this account."
    case photos = "Allow photo access in Settings to save your card."
    case image = "Could not process the image."
    var errorDescription: String? { tr(rawValue) }
}
extension String {
    var blank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
