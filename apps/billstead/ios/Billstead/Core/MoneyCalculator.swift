import Foundation

struct Totals: Equatable {
    let subtotal, discount, tax, total, amountPaid: Decimal
    var balanceDue: Decimal { total - amountPaid }
}
struct LedgerBreakdown: Equatable {
    var paid: Decimal = 0
    var pending: Decimal = 0
    var overdue: Decimal = 0
    var outstanding: Decimal { pending + overdue }
    var total: Decimal { paid + outstanding }
    var segments: [Decimal] { [paid, pending, overdue] }
}

enum MoneyCalculator {
    static func round(_ amount: Decimal) -> Decimal {
        var input = amount, result = Decimal()
        NSDecimalRound(&result, &input, 2, .plain)
        return result
    }
    static func calculate(_ d: InvoiceDocument) -> Totals {
        let subtotal = d.items.reduce(Decimal.zero) { $0 + $1.amount }
        let discount = round(d.discountKind == .percent ? subtotal * d.discount / 100 : d.discount)
        let net = subtotal - discount
        let inclusive = d.taxMode == .inclusive
        let tax = round(net * d.taxRate / (inclusive ? 100 + d.taxRate : 100))
        let total = inclusive ? net : net + tax
        let paid = d.payments.reduce(Decimal.zero) { $0 + $1.amount }
        return Totals(subtotal: subtotal, discount: discount, tax: tax, total: total,
                      amountPaid: d.kind == .receipt ? total : paid)
    }
    static func status(_ d: InvoiceDocument, today: Date = Date()) -> DocumentStatus {
        if d.draft { return .draft }
        if d.kind == .estimate { return d.convertedTo == nil ? .estimate : .converted }
        if d.kind == .receipt { return .receipt }
        let t = d.totals
        if t.balanceDue == 0 { return .paid }
        if Calendar.current.compare(d.due, to: today, toGranularity: .day) == .orderedAscending { return .overdue }
        return t.amountPaid > 0 ? .partial : .pending
    }
    static func ledgerBreakdown(_ documents: [InvoiceDocument], currency: String, today: Date = Date()) -> LedgerBreakdown {
        documents.reduce(into: LedgerBreakdown()) { bar, d in
            guard !d.draft, d.kind == .invoice, d.currency == currency else { return }
            let t = d.totals
            bar.paid += t.amountPaid
            if status(d, today: today) == .overdue { bar.overdue += t.balanceDue }
            else { bar.pending += t.balanceDue }
        }
    }
    static func parse(_ input: String, scale: Int = 2) -> Decimal? {
        let value = input.replacingOccurrences(of: ",", with: ".")
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard !value.isEmpty, value != ".", parts.count <= 2, parts[0].count <= 10,
              parts.count == 1 || parts[1].count <= scale,
              value.allSatisfy({ "0123456789.".contains($0) }) else { return nil }
        return Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))
    }
}
extension Decimal {
    var digits: String { NSDecimalNumber(decimal: self).stringValue }
    func money(_ currency: String, compact: Bool = false) -> String {
        let f = NumberFormatter()
        f.locale = LanguageManager.shared.locale
        f.numberStyle = .currency
        f.currencyCode = currency
        f.maximumFractionDigits = 2
        f.minimumFractionDigits = compact && self == Decimal(NSDecimalNumber(decimal: self).int64Value) ? 0 : 2
        return f.string(from: NSDecimalNumber(decimal: self)) ?? "\(currency) \(digits)"
    }
}
