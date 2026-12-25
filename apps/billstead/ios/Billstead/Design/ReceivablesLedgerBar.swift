import SwiftUI

extension LedgerBreakdown {
    var fractions: [CGFloat] {
        // Convert only dimensionless layout ratios at the drawing boundary.
        segments.map { total == 0 ? 0 : CGFloat(NSDecimalNumber(decimal: $0 / total).doubleValue) }
    }
}

enum LedgerFilter: String, CaseIterable {
    case all = "All", unpaid = "Unpaid", overdue = "Overdue", paid = "Paid", estimates = "Estimates", pending = "Pending"
    func includes(_ d: InvoiceDocument) -> Bool {
        switch self {
        case .all: true
        case .unpaid: [.partial,.pending,.overdue].contains(d.status)
        case .overdue: d.status == .overdue
        case .paid: d.status == .paid
        case .estimates: d.kind == .estimate
        case .pending: [.partial,.pending].contains(d.status)
        }
    }
}
struct ReceivablesLedgerBar: View {
    let totals: LedgerBreakdown
    let currency: String
    @Binding var filter: LedgerFilter
    let filters: [LedgerFilter] = [.paid,.pending,.overdue]
    @Environment(\.dynamicTypeSize) var type
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(totals.outstanding.money(currency)).font(Theme.display(46, latin: true)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.4).accessibilityIdentifier("outstanding")
            GeometryReader { proxy in
                let widths = totals.fractions
                let gap = CGFloat(max(0, widths.filter { $0 > 0 }.count - 1)) * 2
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { i in
                        if widths[i] > 0 {
                            Theme.signals[i].frame(width: (proxy.size.width - gap) * widths[i])
                                .onTapGesture { filter = filters[i] }
                        }
                    }
                }
                .frame(width: proxy.size.width, height: 12, alignment: .leading)
                .background(totals.total == 0 ? Theme.subtle : Color.white)
                .clipShape(RoundedRectangle(cornerRadius: Theme.badge))
            }.frame(height: 12).accessibilityHidden(true)
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                ForEach(0..<3, id: \.self) { i in
                    Button { filter = filters[i] } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Circle().fill(Theme.signals[i]).frame(width: 8, height: 8)
                                Text(tr(filters[i].rawValue)).font(.footnote).foregroundStyle(Theme.secondary)
                            }
                            Text(totals.segments[i].money(currency, compact: true))
                                .font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}
