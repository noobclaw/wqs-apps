import SwiftUI

struct PaywallView: View {
    @Environment(StoreManager.self) private var store
    @Environment(ReviewPromptManager.self) private var reviews
    @Environment(\.dismiss) private var dismiss
    @State private var policy = false
    @State private var error: LedgerError?
    private let benefits = [
        ("doc.text","Unlimited documents","Create invoices, estimates and receipts."),
        ("printer","Print and share PDFs","Export clean copies without a watermark."),
        ("person.2","Unlimited clients and items","Import your contacts and prices by CSV."),
        ("archivebox","Full ZIP and CSV backups","Restore your ledger on a new device.")
    ]
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Text("Billstead").font(Theme.display(28,latin:true))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName:"xmark").padding(9).background(Theme.subtle,in:Circle()).frame(width:44,height:44)
                }.buttonStyle(.plain).accessibilityLabel(tr("Close")).accessibilityIdentifier("paywall.close")
            }.padding(.top,8)
            Hairline().padding(.vertical,6)
            ScrollView {
                VStack(alignment:.leading,spacing:10) {
                    Text("\(store.used)/3  " + tr("Free watermark-free documents used"))
                        .foregroundStyle(Theme.accent).font(.subheadline.weight(.medium))
                    Text(tr("Pay once.") + "\n" + tr("Own forever.")).font(Theme.display(34)).lineSpacing(-3)
                        .accessibilityIdentifier("paywall.title")
                    VStack(spacing:0) {
                        ForEach(benefits.indices,id:\.self) { i in
                            let b = benefits[i]
                            HStack(spacing:14) {
                                Image(systemName:b.0).font(.title2).foregroundStyle(Theme.accent).frame(width:32)
                                VStack(alignment:.leading,spacing:4) {
                                    Text(tr(b.1)).font(.headline)
                                    Text(tr(b.2)).font(.footnote).foregroundStyle(Theme.secondary)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }.padding(.vertical,8)
                            if i < 3 { Hairline().padding(.leading,46) }
                        }
                    }
                    HStack(alignment:.bottom) {
                        VStack(alignment:.leading,spacing:4) {
                            Text("Billstead Pro").font(.headline)
                            Text(store.price).font(Theme.display(34,latin:true)).monospacedDigit().accessibilityIdentifier("price")
                        }
                        Text(tr("One-time")).font(.subheadline).foregroundStyle(Theme.secondary).padding(.bottom,6)
                        Spacer()
                    }.padding(14).background {
                        Canvas { context,size in
                            for i in 0..<32 {
                                var c = context
                                c.translateBy(x:size.width-48,y:size.height/2)
                                c.rotate(by:.degrees(Double(i)*5.625))
                                c.stroke(Path(ellipseIn:CGRect(x:-74,y:-25,width:148,height:50)),with:.color(Theme.accent.opacity(0.45)),lineWidth:0.5)
                            }
                        }.mask(LinearGradient(colors:[.clear,.black],startPoint:UnitPoint(x:0.61,y:0),endPoint:.trailing))
                    }.background(Theme.surface).clipShape(RoundedRectangle(cornerRadius:Theme.control))
                    Text(tr("No subscription.") + " " + tr("Your existing documents and backups remain yours.")).font(.footnote)
                        .foregroundStyle(Theme.secondary).multilineTextAlignment(.center).frame(maxWidth:.infinity)
                        .padding(.top,2)
                }.padding(.bottom,6)
            }.scrollIndicators(.hidden)
            Button(tr("Unlock Billstead forever")) { perform(restore:false) }.buttonStyle(LedgerButton())
                .accessibilityIdentifier("unlock").disabled(store.busy).padding(.top,8)
            HStack(spacing:16) {
                Button(tr("Restore purchases")) { perform(restore:true) }.disabled(store.busy).accessibilityIdentifier("restore")
                Text("·")
                Button(tr("Privacy policy")) { policy = true }.accessibilityIdentifier("paywall.privacy")
            }.font(.subheadline).frame(minHeight:54)
        }.padding(.horizontal,24).background(Theme.canvas)
            .sheet(isPresented:$policy) { PolicyView() }.report($error)
            .onAppear { reviews.suppress() }.onDisappear { reviews.suppress() }
            .task { await store.load() }
            .onChange(of:store.unlocked) { _, active in if active { dismiss() } }
    }
    private func perform(restore: Bool) {
        Task {
            do { if restore { try await store.restore() } else { try await store.purchase() } }
            catch { self.error = error as? LedgerError ?? .unavailable }
        }
    }
}
