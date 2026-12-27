import SwiftUI
import PDFKit

private enum EditorSheet: Identifiable, Equatable {
    case client, dates, item(UUID), adjustments, payment, signature, preview, paywall
    var id: String { String(describing: self) }
}
struct DocumentEditorView: View {
    let id: UUID
    @Environment(DocumentStore.self) private var repo
    @Environment(StoreManager.self) private var store
    @Environment(ReviewPromptManager.self) private var review
    @State private var sheet: EditorSheet?
    @State private var thumbnail: UIImage?
    @State private var resumeExport = false
    private var current: InvoiceDocument? { repo.data.documents.first { $0.id == id } }
    var body: some View {
        if let d = current {
            let binding = Binding(get: { current ?? d }, set: { repo.save($0) })
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Picker(tr("Document"), selection: binding.kind) {
                        ForEach(DocumentKind.allCases,id:\.self) { Text(tr($0.rawValue)).tag($0) }
                    }.pickerStyle(.segmented).disabled(!d.draft || d.editingIssued || d.source != nil)
                    VStack(spacing:0) {
                        Button { sheet = .client } label: {
                            HStack {
                                Text(tr("Client")).foregroundStyle(Theme.secondary)
                                Spacer()
                                Text(d.client.name.blank ? tr("Add client") : d.client.name).fontWeight(.medium)
                                Image(systemName:"chevron.right").font(.caption).foregroundStyle(Theme.secondary)
                            }.frame(minHeight:44).contentShape(Rectangle())
                        }.accessibilityIdentifier("edit.client")
                        Hairline()
                        Button { sheet = .dates } label: {
                            HStack {
                                Text(tr("Issued")).foregroundStyle(Theme.secondary)
                                Text(d.issued.stamp())
                                Spacer()
                                if d.kind != .receipt {
                                    Text(tr("Due")).foregroundStyle(Theme.secondary)
                                    Text(d.due.stamp(year:true))
                                }
                            }.font(.subheadline).frame(minHeight:44).contentShape(Rectangle())
                        }
                    }.buttonStyle(.plain).panel()
                    HStack {
                        Text(tr("Line items")).font(.headline)
                        Spacer()
                        Button {
                            var copy = d
                            let item = LineItem()
                            copy.items.append(item)
                            if repo.save(copy) { sheet = .item(item.id) }
                        } label: { Label(tr("Add item"),systemImage:"plus") }
                    }.frame(minHeight:32).disabled(!d.canEditAmounts)
                    VStack(spacing:0) {
                        ForEach(d.items) { item in
                            Button { sheet = .item(item.id) } label: {
                                HStack {
                                    Text(item.name.blank ? tr("Description") : item.name).frame(maxWidth:.infinity,alignment:.leading)
                                    Text("\(item.quantity.digits) × \(item.rate.money(d.currency))").font(.caption).foregroundStyle(Theme.secondary)
                                    Text(item.amount.money(d.currency)).monospacedDigit().frame(minWidth:88,alignment:.trailing)
                                }.frame(minHeight:44).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("edit.item")
                            Hairline()
                        }
                        Button { sheet = .adjustments } label: {
                            VStack(spacing:6) {
                                HStack {
                                    Text(tr("Discount") + (d.discount == 0 ? "  +" : "  −" + d.totals.discount.money(d.currency)))
                                    Spacer()
                                    Text(tr("Subtotal")).foregroundStyle(Theme.secondary)
                                    Text(d.totals.subtotal.money(d.currency)).foregroundStyle(Theme.ink)
                                }
                                HStack {
                                    Spacer()
                                    Text("\(tr("Tax")) (\(d.taxRate.digits)%)")
                                    Text(d.totals.tax.money(d.currency)).foregroundStyle(Theme.ink)
                                }
                                HStack {
                                    Text(tr("Total")).font(.headline)
                                    Spacer()
                                    Text(d.totals.total.money(d.currency)).font(Theme.display(23,latin:true)).accessibilityIdentifier("editor.total")
                                }.foregroundStyle(Theme.ink)
                            }.monospacedDigit().font(.subheadline).padding(.vertical,10).contentShape(Rectangle())
                        }.accessibilityValue(d.totals.total.money(d.currency)).accessibilityIdentifier("edit.tax")
                    }.panel().disabled(!d.canEditAmounts)
                    Button { openPreview(d, gated:false) } label: {
                        VStack(spacing:8) {
                            HStack {
                                Text(tr("Preview PDF")).fontWeight(.semibold)
                                Spacer()
                                Text(tr(d.paper.rawValue)).foregroundStyle(Theme.secondary)
                                Image(systemName:"arrow.up.right.and.arrow.down.left").foregroundStyle(Theme.accent)
                            }.font(.subheadline)
                            if let thumbnail {
                                Image(uiImage:thumbnail).resizable().scaledToFit().frame(height:210)
                                    .shadow(color:Theme.ink.opacity(0.17),radius:7,y:3).accessibilityIdentifier("pdf.thumbnail")
                            } else {
                                Text(tr("Add a client, item description, quantity and currency.")).font(.callout).padding()
                            }
                        }.padding(14).background(Theme.subtle,in:RoundedRectangle(cornerRadius:Theme.sheet))
                    }.buttonStyle(.plain).accessibilityValue(thumbnail == nil ? "" : d.number).accessibilityIdentifier("preview")
                    if let source = d.source {
                        Text(source + "  ·  " + (d.originalTotal ?? 0).money(d.currency)).foregroundStyle(Theme.secondary)
                    }
                    if d.kind == .invoice {
                        HStack {
                            Text(tr("Balance due"))
                            Spacer()
                            Text(d.totals.balanceDue.money(d.currency)).monospacedDigit().bold()
                        }
                        ForEach(d.payments) { p in
                            LabeledContent(p.date.stamp(year:true) + " " + p.note, value:p.amount.money(d.currency))
                        }
                        if d.totals.balanceDue > 0 {
                            Button(tr("Record payment")) { sheet = .payment }.frame(minHeight:44)
                        }
                    }
                    ConversionButton(document:d)
                    if let linked = d.convertedTo, repo.data.documents.contains(where:{ $0.id == linked }) {
                        NavigationLink(value:Route.editor(linked)) {
                            Label(tr(d.kind == .estimate ? "Invoice" : "Receipt"),systemImage:"doc.text")
                        }.frame(minHeight:44)
                    }
                    Button { sheet = .signature } label: { Label(tr("Signature"),systemImage:"signature") }.frame(minHeight:44)
                    TextField(tr("Notes"),text:binding.notes,axis:.vertical).padding(.vertical,12).panel()
                    TextField(tr("Terms"),text:binding.terms,axis:.vertical).padding(.vertical,12).panel()
                }.padding(.horizontal,20).padding(.vertical,8)
            }
            .scrollDismissesKeyboard(.interactively).background(Theme.canvas).navigationTitle(d.number)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if d.canIssue {
                    Button(tr("Issue")) {
                        var issued = d
                        issued.draft = false
                        repo.save(issued)
                    }.accessibilityIdentifier("edit.issue")
                }
                Button { openPreview(d,gated:true) } label: { Image(systemName:"square.and.arrow.up") }.accessibilityLabel(tr("Share"))
            }
            .safeAreaInset(edge:.bottom) {
                Button { openPreview(d,gated:true) } label: { Label(tr("Export & print PDF"),systemImage:"printer") }
                    .buttonStyle(LedgerButton()).padding(.horizontal,20).padding(.vertical,6)
                    .background(Theme.canvas).accessibilityIdentifier("export")
            }
            .task(id:d) {
                if !AppConfig.testing { try? await Task.sleep(for:.milliseconds(160)) }
                guard !Task.isCancelled else { return }
                let profile = repo.data.profile
                let image = try? await Artwork.render {
                    let data = try PDFInvoiceRenderer.render(d,profile:profile)
                    return PDFDocument(data:data)?.page(at:0)?.thumbnail(of:d.paper.size,for:.mediaBox)
                }
                if !Task.isCancelled { thumbnail = image }
            }
            .sheet(item:$sheet,onDismiss:{
                if resumeExport && store.unlocked { sheet = .preview }
                resumeExport = false
                review.presentQueued()
            }) { selection in
                switch selection {
                case .preview: PDFPreviewSheet(document:binding)
                case .paywall: PaywallView()
                case .payment: PaymentView(document:binding)
                case .signature: SignaturePadView(strokes:binding.signature)
                default: EditorForm(document:binding, selection:selection)
                }
            }
        }
    }
    private func openPreview(_ d: InvoiceDocument, gated: Bool) {
        do {
            try d.validate()
            if gated && !store.allows(d.id) { resumeExport = true; sheet = .paywall }
            else { sheet = .preview }
        } catch { repo.problem = error as? LedgerError ?? .invalid }
    }
}

extension Binding where Value == InvoiceDocument {
    // SwiftUI may read or write a focused field again while its sheet is dismissing.
    func itemBinding(for item: LineItem) -> Binding<LineItem> {
        Binding<LineItem>(get: {
            wrappedValue.items.first { $0.id == item.id } ?? item
        }, set: { value in
            var current = wrappedValue
            guard current.canEditAmounts, value.id == item.id,
                  let index = current.items.firstIndex(where: { $0.id == item.id }) else { return }
            current.items[index] = value
            wrappedValue = current
        })
    }
}

private struct EditorForm: View {
    @Binding var document: InvoiceDocument
    let selection: EditorSheet
    @Environment(DocumentStore.self) private var repo
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                switch selection {
                case .client:
                    TextField(tr("Client"),text:$document.client.name).accessibilityIdentifier("client.name")
                    TextField(tr("Email"),text:$document.client.email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                    TextField(tr("Address"),text:$document.client.address,axis:.vertical)
                    Section(tr("Clients")) {
                        ForEach(repo.data.clients) { c in Button(c.name) { document.client = c; dismiss() } }
                    }
                case .dates:
                    DatePicker(tr("Issued"),selection:$document.issued,displayedComponents:.date)
                    if document.kind != .receipt { DatePicker(tr("Due date"),selection:$document.due,displayedComponents:.date) }
                    CurrencyPicker(code:$document.currency).disabled(!document.canEditAmounts)
                case .item(let id):
                    if document.canEditAmounts, let item = document.items.first(where: { $0.id == id }) {
                        let value = $document.itemBinding(for:item)
                        TextField(tr("Description"),text:value.name).accessibilityIdentifier("item.name")
                        NumberField(title:"Quantity",value:value.quantity,scale:4)
                        NumberField(title:"Rate",value:value.rate)
                        TextField(tr("Unit"),text:value.unit)
                        Button(tr("Delete"),role:.destructive) {
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                            to:nil, from:nil, for:nil)
                            if document.canEditAmounts { document.items.removeAll { $0.id == id } }
                            dismiss()
                        }.accessibilityIdentifier("item.delete")
                        Section(tr("Items")) {
                            ForEach(repo.data.catalog) { c in
                                Button(c.name) {
                                    value.wrappedValue = LineItem(id:id,name:c.name,rate:c.rate,unit:c.unit)
                                    dismiss()
                                }
                            }
                        }
                    }
                case .adjustments where document.canEditAmounts:
                    Picker(tr("Discount"),selection:$document.discountKind) {
                        ForEach(DiscountKind.allCases,id:\.self) { Text(tr($0.rawValue)).tag($0) }
                    }
                    NumberField(title:"Discount",value:$document.discount)
                    TaxFields(rate:$document.taxRate,mode:$document.taxMode)
                default: EmptyView()
                }
            }.toolbar { Button(tr("Done")) { dismiss() }.accessibilityIdentifier("form.done") }
        }
    }
}
struct CurrencyPicker: View {
    @Binding var code: String
    var body: some View {
        Picker(tr("Currency"),selection:$code) {
            ForEach(Locale.Currency.isoCurrencies.map(\.identifier).sorted(),id:\.self) { Text($0).tag($0) }
        }
    }
}
struct TaxFields: View {
    @Binding var rate: Decimal
    @Binding var mode: TaxMode
    var body: some View {
        NumberField(title:"Tax",value:$rate)
        Picker(tr("Tax"),selection:$mode) {
            ForEach(TaxMode.allCases,id:\.self) { Text(tr($0.rawValue)).tag($0) }
        }
    }
}
struct PaymentView: View {
    @Binding var document: InvoiceDocument
    @Environment(ReviewPromptManager.self) private var review
    @Environment(\.dismiss) private var dismiss
    @State private var payment = PaymentRecord(amount:0)
    @State private var error: LedgerError?
    var body: some View {
        NavigationStack {
            Form {
                LabeledContent(tr("Balance due"),value:document.totals.balanceDue.money(document.currency))
                NumberField(title:"Amount",value:$payment.amount)
                DatePicker(tr("Date"),selection:$payment.date,in:...Date(),displayedComponents:.date)
                TextField(tr("Notes"),text:$payment.note)
                Button(tr("Record payment")) {
                    do {
                        try document.record(payment)
                        let paid = document.status == .paid
                        dismiss()
                        if paid { review.achieved(.paid, deferPresentation:true) }
                    } catch { self.error = error as? LedgerError ?? .payment; review.suppress() }
                }
            }.navigationTitle(tr("Record payment")).report($error)
        }.presentationDetents([.medium,.large])
    }
}
struct ConversionButton: View {
    let document: InvoiceDocument
    @Environment(DocumentStore.self) private var repo
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        if document.convertedTo == nil && (document.kind == .estimate || document.status == .paid) {
            Button(tr(document.kind == .estimate ? "Convert to invoice" : "Create receipt")) {
                do { _ = try repo.convert(document); dismiss() }
                catch { repo.problem = error as? LedgerError ?? .invalid }
            }.frame(minHeight:44)
        }
    }
}
