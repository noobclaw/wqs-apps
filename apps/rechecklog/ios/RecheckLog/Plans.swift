import SwiftUI
import StoreKit

struct ComparisonTable: View {
    @EnvironmentObject var prefs: Preferences
    let benefits = ["jobs","unlimited","fullPDF","card","compare","delta","presets","cross","zip"]
    var body: some View {
        let t = prefs.t
        VStack(spacing:0) {
            HStack {
                Text(t("comparePlans")).font(.headline)
                Spacer()
                Text(t("free")).frame(width:56)
                Text("Pro").frame(width:68)
            }.font(.subheadline.bold()).padding(.vertical,8)
            ForEach(Array(benefits.enumerated()),id:\.offset) { i,key in
                Divider()
                HStack(spacing:4) {
                    Text(t(key)).font(.subheadline)
                    Spacer(minLength:0)
                    if i == 0 {
                        Text("1").frame(width:56)
                        Text(t("many")).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.8).frame(width:68)
                    } else {
                        Image(systemName:i <= 3 ? "checkmark" : "minus")
                            .foregroundStyle(i <= 3 ? Color.seal : .slate).frame(width:56)
                        Image(systemName:"checkmark").foregroundStyle(Color.seal).frame(width:68)
                    }
                }.frame(minHeight:33)
            }
        }.background(alignment:.trailing) {
            RoundedRectangle(cornerRadius:11).fill(Color.safety.opacity(0.13)).frame(width:68)
        }.panel(10)
    }
}
struct Price: View {
    @EnvironmentObject var billing: Billing
    @EnvironmentObject var prefs: Preferences
    var body: some View {
        let t = prefs.t
        if let product = billing.product {
            Button {
                Task { if billing.isPro { await billing.manage() } else { await billing.purchase() } }
            } label: {
                Text(t(billing.isPro ? "manage" : "subscribe")+" · "+product.displayPrice+" / "+t("year")).action()
            }.disabled(billing.busy).buttonStyle(.plain)
        } else if !billing.unavailable { ProgressView() }
        else {
            HStack {
                Text(t("unavailable")+" · "+t("year")).font(.footnote)
                Button(t("retry")) { Task { await billing.load() } }.font(.headline)
            }.frame(minHeight:44)
        }
    }
}
struct Plans: View {
    @EnvironmentObject var billing: Billing
    @EnvironmentObject var prefs: Preferences
    @Environment(\.dismiss) var dismiss
    var t: Catalog { prefs.t }
    var body: some View {
        ScrollView {
            HStack {
                VStack(alignment:.leading,spacing:12) {
                    Text(t("year").uppercased()).font(.mono(12)).foregroundStyle(Color.safety)
                    (Text("RecheckLog ")+Text("Pro").foregroundColor(.safety)).font(.title2.bold())
                    Text(t("pitch")).font(.subheadline)
                }.foregroundStyle(.white)
                Spacer()
                ZStack {
                    Canvas { c,s in
                        for d in stride(from:0.0,to:360.0,by:6) {
                            var path = Path()
                            path.move(to:CGPoint(x:s.width/2,y:2))
                            path.addLine(to:CGPoint(x:s.width/2,y:d.truncatingRemainder(dividingBy:30) == 0 ? 16 : 8))
                            var layer = c
                            layer.translateBy(x:s.width/2,y:s.height/2)
                            layer.rotate(by:.degrees(d))
                            layer.translateBy(x:-s.width/2,y:-s.height/2)
                            layer.stroke(path,with:.color(.white.opacity(0.35)))
                        }
                    }
                    Circle().stroke(.white.opacity(0.15))
                    Image("Badge").resizable().frame(width:84,height:84).clipShape(RoundedRectangle(cornerRadius:19)).shadow(radius:7)
                }.frame(width:135,height:135)
            }.padding(18).background(Color.rgb(0x162233)).overlay(alignment:.topTrailing) {
                Button { dismiss() } label: { Image(systemName:"xmark.circle.fill").font(.title2).foregroundStyle(.white).frame(width:44,height:44) }
            }
            VStack(spacing:10) {
                ComparisonTable()
                Text(t("slot")).font(.footnote).foregroundStyle(Color.slate)
                Price()
                Text(t("renew")).font(.footnote).foregroundStyle(Color.slate).multilineTextAlignment(.center)
                Grid(horizontalSpacing:20,verticalSpacing:12) {
                    GridRow {
                        Button(t("restore")) { Task { await billing.restore() } }.disabled(billing.busy)
                        Button(t("manage")) { Task { await billing.manage() } }
                    }
                    GridRow {
                        Link(t("privacy"),destination:privacyURL)
                        Link(t("terms"),destination:termsURL)
                    }
                }.font(.subheadline.weight(.medium)).padding(.bottom)
            }.padding(.horizontal,16)
        }.background(Color.concrete).tint(.steel).foregroundStyle(Color.ink)
            // A successful restore also presents an acknowledgement. Keep its
            // presenter alive until the user has dismissed that notice.
            .onChange(of:billing.isPro && !billing.busy && billing.message.isEmpty) { _,ready in
                if ready { dismiss() }
            }
            .billingNotice(billing,t)
    }
}
extension View {
    func billingNotice(_ billing: Billing,_ t: Catalog, active: Bool = true) -> some View {
        alert(t(billing.message),isPresented:billing.noticeBinding(active:active)) {
            Button(t("ok")) {}
        }
    }
}
struct SettingsView: View {
    @EnvironmentObject var store: Journal
    @EnvironmentObject var billing: Billing
    @EnvironmentObject var prefs: Preferences
    @Environment(\.dismiss) var dismiss
    @Environment(\.requestReview) var review
    @State var plans = false
    @State var presets = false
    var t: Catalog { prefs.t }
    func row(_ key: String,_ icon: String,_ color: Color = .steel) -> some View {
        HStack {
            Image(systemName:icon).foregroundStyle(.white).frame(width:28,height:28)
                .background(color,in:RoundedRectangle(cornerRadius:7))
            Text(t(key)).foregroundStyle(Color.ink)
        }
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { plans = true } label: {
                        HStack(spacing:12) {
                            Image("Badge").resizable().frame(width:54,height:54).clipShape(RoundedRectangle(cornerRadius:12))
                            VStack(alignment:.leading,spacing:5) {
                                HStack {
                                    Text("RecheckLog Pro").font(.headline)
                                    Spacer()
                                    Text(t(billing.isPro ? "active" : "free")).font(.caption.bold()).padding(5)
                                        .background(Color.verifyFill,in:Capsule())
                                }
                                Text(t("year")+" · "+(billing.product?.displayPrice ?? t("unavailable"))).font(.footnote)
                            }
                            Image(systemName:"chevron.right")
                        }.foregroundStyle(.white).padding(.vertical,5)
                    }.accessibilityIdentifier("plans")
                }.listRowBackground(Color.rgb(0x162233))
                Section {
                    Picker(selection:$prefs.language) {
                        ForEach(languages,id:\.self) { value in
                            Text(Locale(identifier:value).localizedString(forIdentifier:value) ?? value).tag(value)
                        }
                    } label: { row("language","globe") }.pickerStyle(.navigationLink)
                    Link(destination:privacyURL) {
                        HStack { row("privacy","hand.raised.fill",.verifyFill); Spacer(); Image(systemName:"arrow.up.right") }
                    }
                }
                Section(t("defaults")) {
                    Button { if billing.isPro { presets = true } else { plans = true } } label: {
                        HStack { row("presets","square.grid.2x2.fill"); Spacer(); Text("Pro").font(.caption.bold()) }
                    }
                    Picker(selection:$prefs.paper) {
                        ForEach(Paper.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    } label: { row("paper","doc.fill",.slate) }
                }
                Section {
                    Button { Task { await billing.manage() } } label: { row("manage","creditcard.fill") }
                    Button { Task { await billing.restore() } } label: { row("restore","arrow.clockwise",.slate) }.disabled(billing.busy)
                    Link(destination:termsURL) { row("terms","doc.text.fill",.slate) }
                } header: { Text(t("subscription")) } footer: { Text(t("renew")) }
                Button { review() } label: { row("rate","star.fill",.signal) }
                Section {
                    ComparisonTable().listRowInsets(EdgeInsets())
                    Text(t("slot")).font(.footnote)
                    Price()
                } footer: { Label(t("local"),systemImage:"lock.fill") }
            }.listStyle(.insetGrouped).scrollContentBackground(.hidden).background(Color.concrete)
                .navigationTitle(t("settings")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button(t("done")) { dismiss() } } }
                .navigationDestination(isPresented:$presets) { Presets() }
                .fullScreenCover(isPresented:$plans) { Plans() }
                .billingNotice(billing,t,active:!plans)
                .diskNotice(store,t,active:!plans && !presets)
        }.tint(.steel)
    }
}
struct Presets: View {
    @EnvironmentObject var store: Journal
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var billing: Billing
    @State var room = ""
    @State var trade = ""
    var body: some View {
        Form {
            values("room",$room,\.rooms)
            values("trade",$trade,\.trades)
        }.disabled(!billing.isPro)
            .diskNotice(store,prefs.t)
    }
    func values(_ key: String,_ value: Binding<String>,_ path: WritableKeyPath<Ledger,[String]>) -> some View {
        Section(prefs.t(key)) {
            ForEach(store.data[keyPath:path],id:\.self) { Text($0) }
                .onDelete { indices in store.run { try store.change { $0[keyPath:path].remove(atOffsets:indices) } } }
            TextField(prefs.t(key),text:value)
            Button(prefs.t("save")) {
                let new = value.wrappedValue.trimmingCharacters(in:.whitespacesAndNewlines)
                if !new.isEmpty && !store.data[keyPath:path].contains(new) {
                    store.run { try store.change { $0[keyPath:path].append(new) } }
                    value.wrappedValue = ""
                }
            }
        }
    }
}
