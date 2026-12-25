import SwiftUI

struct LedgerView: View {
    @Environment(DocumentStore.self) private var repo
    @Environment(ReviewPromptManager.self) private var review
    @Environment(\.dynamicTypeSize) private var type
    @Binding var path: [Route]
    @State private var share = false
    @State private var month = false
    @State private var selected: String?
    @State private var filter = LedgerFilter.all
    @State private var removing: InvoiceDocument?
    private var currency: String { selected ?? repo.data.profile.currency }
    private var currencies: [String] { Set(repo.data.documents.map(\.currency) + [repo.data.profile.currency]).sorted() }
    private var documents: [InvoiceDocument] {
        repo.data.documents.filter {
            $0.currency == currency && (!month || Calendar.current.isDate($0.issued, equalTo: Date(), toGranularity: .month))
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("Billstead").font(Theme.display(34, latin: true)).minimumScaleFactor(0.6).lineLimit(1)
                Spacer()
                Button { share = true } label: { Image(systemName: "square.and.arrow.up").frame(width: 46,height: 48) }
                    .accessibilityLabel(tr("Share")).accessibilityIdentifier("home.share")
                Button { path.append(.settings) } label: { Image(systemName: "gearshape").frame(width: 44,height: 48) }
                    .accessibilityLabel(tr("Settings")).accessibilityIdentifier("home.settings")
            }.font(.title2).buttonStyle(.plain).padding(.leading,20).padding(.trailing,12).padding(.bottom, 6)
            Hairline().padding(.horizontal,20)
            List {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(tr("Outstanding")).foregroundStyle(Theme.secondary)
                        Spacer()
                        if currencies.count > 1 {
                            Menu(currency) { ForEach(currencies,id:\.self) { c in Button(c) { selected = c } } }
                        }
                        Menu {
                            Button(tr("All time")) { month = false }
                            Button(tr("This month")) { month = true }
                        } label: {
                            HStack(spacing: 4) {
                                Text(tr(month ? "This month" : "All time"))
                                Image(systemName:"chevron.down").font(.caption)
                            }
                        }.frame(minHeight: 36)
                    }.font(.subheadline.weight(.medium))
                    ReceivablesLedgerBar(totals: MoneyCalculator.ledgerBreakdown(documents, currency: currency),
                                         currency: currency, filter: $filter)
                    ScrollView(.horizontal) {
                        HStack(spacing: 5) {
                            ForEach(LedgerFilter.allCases.filter { $0 != .pending || filter == .pending }, id: \.self) { f in
                                Button { filter = f } label: {
                                    Text("\(tr(f.rawValue)) \(documents.filter(f.includes).count)")
                                        .font(.caption.weight(.semibold)).padding(.horizontal, 9).padding(.vertical, 8)
                                        .foregroundStyle(filter == f ? Theme.inverse : Theme.ink)
                                        .background(filter == f ? Theme.accent : Theme.subtle, in: RoundedRectangle(cornerRadius: Theme.control))
                                        .frame(minHeight:44)
                                }.buttonStyle(.plain).accessibilityIdentifier("filter." + f.rawValue)
                            }
                        }
                    }.scrollIndicators(.hidden).padding(.top, 10)
                }
                .padding(.horizontal, 20).padding(.vertical, 8)
                .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Theme.canvas)
                ForEach(documents.filter(filter.includes)) { d in
                    Button { path.append(.editor(d.id)) } label: { row(d) }
                        .buttonStyle(.plain).accessibilityIdentifier("document." + d.number)
                        .listRowInsets(EdgeInsets()).listRowBackground(Theme.surface).listRowSeparator(.hidden)
                        .swipeActions(allowsFullSwipe: false) {
                            Button(tr("Delete"), role: .destructive) { removing = d }
                            if d.kind == .estimate && d.convertedTo == nil {
                                Button(tr("Convert to invoice")) {
                                    do { path.append(.editor(try repo.convert(d).id)) }
                                    catch { repo.problem = error as? LedgerError ?? .invalid }
                                }.tint(Theme.accent)
                            } else if d.kind == .invoice && d.totals.balanceDue > 0 {
                                Button(tr("Mark paid")) {
                                    var copy = d
                                    do {
                                        try copy.record(PaymentRecord(amount: d.totals.balanceDue))
                                        if repo.save(copy) { review.achieved(.paid) }
                                    } catch { repo.problem = error as? LedgerError ?? .payment }
                                }.tint(Theme.paid)
                            }
                        }
                }
                VStack(spacing: 8) {
                    if repo.data.documents.isEmpty {
                        Button(tr("Try a sample invoice")) {
                            if var d = repo.create(.invoice) {
                                let sample = DocumentStore.example()
                                d.client = sample.client; d.items = sample.items; d.taxRate = sample.taxRate
                                if repo.save(d) { path.append(.editor(d.id)) }
                            }
                        }.frame(minHeight:44)
                    }
                    Button { path.append(.directory) } label: { Label(tr("Clients & items"), systemImage:"person.2").frame(minHeight:44) }
                }.buttonStyle(.borderless).frame(maxWidth:.infinity).listRowBackground(Theme.canvas).listRowSeparator(.hidden)
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            Hairline()
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button { create(.invoice) } label: { Label(tr("New invoice"), systemImage:"plus") }
                    .buttonStyle(LedgerButton()).accessibilityIdentifier("new.invoice")
                Button { create(.estimate) } label: { Label(tr("Estimate"), systemImage:"plus") }
                    .buttonStyle(LedgerButton(secondary:true))
                    .frame(maxWidth:type.isAccessibilitySize ? .infinity : 146)
            }.padding(.horizontal,20).padding(.top,16).padding(.bottom,4)
        }
        .foregroundStyle(Theme.ink).background(Theme.canvas).toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented:$share) { ShareCardSheet(documents: documents, currency: currency) }
        .confirmationDialog(tr("Delete"), isPresented: Binding(get: { removing != nil },set: { if !$0 { removing = nil } }),
                            presenting: removing) { d in Button(tr("Delete"),role:.destructive) { repo.remove(d.id) } }
        .onAppear { if !currencies.contains(currency) { selected = nil } }
    }
    private func create(_ kind: DocumentKind) {
        if let d = repo.create(kind) {
            filter = .all; selected = nil; month = false
            path.append(.editor(d.id))
        }
    }
    private func row(_ d: InvoiceDocument) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading)) : AnyLayout(HStackLayout())
        return VStack(spacing:0) {
            layout {
                VStack(alignment:.leading,spacing:4) {
                    Text(d.client.name.blank ? tr(d.kind.rawValue) : d.client.name).font(.body.weight(.medium))
                    Text(d.number + "  ·  " + (d.kind == .invoice && d.totals.balanceDue > 0 ? tr("Due") + " " + d.due.stamp() : d.issued.stamp()))
                        .font(.caption).foregroundStyle(Theme.secondary)
                }.frame(maxWidth:.infinity,alignment:.leading)
                VStack(alignment:.trailing,spacing:3) {
                    Text(d.totals.total.money(d.currency)).font(.headline).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                    StatusBadge(status:d.status)
                }.layoutPriority(1)
            }.padding(.vertical,6).frame(minHeight:64)
            Hairline()
        }.padding(.horizontal,20).contentShape(Rectangle())
    }
}
