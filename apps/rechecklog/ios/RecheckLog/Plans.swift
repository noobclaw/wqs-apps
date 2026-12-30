import SwiftUI
import StoreKit

struct ComparisonTable: View {
    let compact: Bool
    let rowHeight: CGFloat
    @EnvironmentObject var prefs: Preferences
    let benefits = ["jobs","unlimited","fullPDF","card","compare","delta","presets","cross","zip"]
    var body: some View {
        let t = prefs.t
        VStack(spacing:0) {
            HStack {
                Text(t("comparePlans")).font(compact ? .subheadline.bold() : .headline)
                Spacer()
                Text(t("free")).frame(width:56)
                Text("Pro").frame(width:68)
            }.font(.subheadline.bold()).padding(.vertical,compact ? 4 : 7)
            ForEach(Array(benefits.enumerated()),id:\.offset) { i,key in
                Divider()
                HStack(spacing:4) {
                    Text(t(key)).font(compact ? .footnote : .subheadline).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength:0)
                    if i == 0 {
                        Text("1").frame(width:56)
                        Text(t("many")).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.8).frame(width:68)
                    } else {
                        Image(systemName:i <= 3 ? "checkmark" : "minus")
                            .foregroundStyle(i <= 3 ? Color.seal : .slate).frame(width:56)
                        Image(systemName:"checkmark").foregroundStyle(Color.seal).frame(width:68)
                    }
                }.frame(minHeight:rowHeight)
            }
        }.background(alignment:.trailing) {
            RoundedRectangle(cornerRadius:11).fill(Color.safety.opacity(0.13)).frame(width:68)
        }.panel(compact ? 6 : 10)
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
        } else {
            Button { Task { await billing.load() } } label: {
                HStack(spacing:8) {
                    if billing.busy { ProgressView().tint(.blackInk) }
                    Text(t("unavailable")+" · "+t("retry"))
                }.action()
            }.buttonStyle(.plain).disabled(billing.busy)
        }
    }
}
struct Plans: View {
    let scheme: ColorScheme
    @EnvironmentObject var billing: Billing
    @EnvironmentObject var prefs: Preferences
    @Environment(\.dismiss) var dismiss
    var t: Catalog { prefs.t }
    var body: some View {
        GeometryReader { viewport in
            let compact = viewport.size.height < 710
            let tall = viewport.size.height > 805
            let dial: CGFloat = compact ? 96 : tall ? 135 : 118
            let gap: CGFloat = compact ? 5 : tall ? 10 : 7
            ScrollView {
                VStack(spacing:gap) {
                    hero(dial:dial, compact:compact)
                    VStack(spacing:gap) {
                        ComparisonTable(compact:compact,rowHeight:compact ? 25 : tall ? 33 : 30)
                        Text(t("slot")).font(compact ? .caption : .footnote).foregroundStyle(Color.slate)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Price()
                        Text(t("renew")).font(compact ? .caption : .footnote)
                            .foregroundStyle(Color.slate).multilineTextAlignment(.center)
                            .fixedSize(horizontal:false,vertical:true)
                        legalLinks(compact:compact)
                    }.padding(.horizontal,16)
                }.padding(.bottom,compact ? 4 : 8)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.concrete,ignoresSafeAreaEdges:.bottom)
        .background(Color.rgb(0x152131),ignoresSafeAreaEdges:.top)
        .tint(.steel).foregroundStyle(Color.ink)
        // The status bar sits over navy, while the plan details follow the presenting screen.
        .environment(\.colorScheme,scheme)
        .preferredColorScheme(.dark)
        .onChange(of:billing.isPro && !billing.busy && billing.message.isEmpty) { _,ready in
            if ready { dismiss() }
        }
        .billingNotice(billing,t)
    }

    private func hero(dial: CGFloat, compact: Bool) -> some View {
        HStack(spacing:10) {
            VStack(alignment:.leading,spacing:compact ? 6 : 10) {
                Text((t("annual")+" · "+t("year")).uppercased(with:t.locale))
                    .font(.mono(12)).foregroundStyle(Color.safety).lineLimit(1).minimumScaleFactor(0.8)
                HStack(spacing:5) {
                    Text("RecheckLog")
                    Text("Pro").foregroundStyle(Color.safety)
                }.font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.85)
                Text(t("pitch")).font(compact ? .footnote : .subheadline).fixedSize(horizontal:false,vertical:true)
            }.foregroundStyle(.white)
            Spacer(minLength:0)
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
                Image("Badge").resizable().frame(width:dial*0.62,height:dial*0.62).clipShape(RoundedRectangle(cornerRadius:dial*0.14)).shadow(radius:7)
            }.frame(width:dial,height:dial).padding(.trailing,14)
        }.padding(.horizontal,18).padding(.vertical,compact ? 7 : 12)
        .frame(maxWidth:.infinity).background(Color.rgb(0x152131))
        .overlay(alignment:.topTrailing) {
            Button { dismiss() } label: {
                Image(systemName:"xmark").font(.system(size:14,weight:.semibold))
                    .foregroundStyle(.white).frame(width:30,height:30)
                    .background(Color.white.opacity(0.16),in:Circle()).frame(width:44,height:44)
            }.accessibilityLabel(t("done")).padding(.trailing,4)
        }
    }

    private func legalLinks(compact: Bool) -> some View {
        Grid(horizontalSpacing:12,verticalSpacing:0) {
            GridRow {
                Button(t("restore")) { Task { await billing.restore() } }.disabled(billing.busy).frame(minHeight:44)
                Button(t("manage")) { Task { await billing.manage() } }.frame(minHeight:44)
            }
            GridRow {
                Link(t("privacy"),destination:privacyURL).frame(minHeight:44)
                Link(t("terms"),destination:termsURL).frame(minHeight:44).accessibilityIdentifier("legalTerms")
            }
        }.buttonStyle(.plain).font(compact ? .footnote.weight(.semibold) : .subheadline.weight(.medium))
            .foregroundStyle(Color.steel).lineLimit(1).minimumScaleFactor(0.76)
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
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject var store: Journal
    @EnvironmentObject var billing: Billing
    @EnvironmentObject var prefs: Preferences
    @Environment(\.dismiss) var dismiss
    @Environment(\.requestReview) var review
    @State var plans = false
    @State var presets = false
    var t: Catalog { prefs.t }
    func row(_ key: String,_ icon: String,_ color: Color = .steel, accessory: String? = nil) -> some View {
        HStack {
            Image(systemName:icon).foregroundStyle(.white).frame(width:28,height:28)
                .background(color,in:RoundedRectangle(cornerRadius:7))
            Text(t(key)).foregroundStyle(Color.ink)
            if let accessory {
                Spacer(minLength:4)
                Image(systemName:accessory).font(.footnote.weight(.semibold)).foregroundStyle(Color.slate)
            }
        }
    }

    private var banner: some View {
        Button { plans = true } label: {
            HStack(spacing:10) {
                Image("Badge").resizable().frame(width:48,height:48).clipShape(RoundedRectangle(cornerRadius:12))
                VStack(alignment:.leading,spacing:4) {
                    HStack {
                        Text("RecheckLog Pro").font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength:2)
                        Text(t(billing.isPro ? "active" : "free")).font(.caption.bold())
                            .padding(.horizontal,9).padding(.vertical,4)
                            .background(billing.isPro ? Color.verifyFill : Color.white.opacity(0.16),in:Capsule())
                    }
                    Text(t("year")+" · "+(billing.product?.displayPrice ?? t("unavailable")))
                        .font(.caption).lineLimit(1).minimumScaleFactor(0.78)
                        .padding(.trailing,billing.unavailable ? 56 : 0)
                }
                Image(systemName:"chevron.right").font(.footnote.bold())
            }.foregroundStyle(.white).contentShape(Rectangle())
        }.accessibilityIdentifier("plans")
        .overlay(alignment:.bottomTrailing) {
            if billing.unavailable {
                Button(t("retry")) { Task { await billing.load() } }
                    .font(.caption.bold()).foregroundStyle(Color.safety)
                    .frame(width:62).lineLimit(1).minimumScaleFactor(0.75).padding(.trailing,16)
            }
        }.buttonStyle(.plain)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { viewport in
                settingsList(compact:viewport.size.height < 640)
            }
            .navigationTitle(t("settings")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button(t("done")) { dismiss() } } }
            .navigationDestination(isPresented:$presets) { Presets() }
            .fullScreenCover(isPresented:$plans) { Plans(scheme:scheme) }
            .billingNotice(billing,t,active:!plans)
            .diskNotice(store,t,active:!plans && !presets)
        }.tint(.steel)
    }

    private func settingsList(compact: Bool) -> some View {
        let insets = EdgeInsets(top:compact ? 6 : 10,leading:14,bottom:compact ? 6 : 10,trailing:14)
        return List {
            Section {
                banner.listRowInsets(EdgeInsets(top:10,leading:14,bottom:10,trailing:14))
            }.listRowBackground(Color.rgb(0x162233))
            Section {
                Picker(selection:$prefs.language) {
                    ForEach(languages,id:\.self) { value in
                        Text(Locale(identifier:value).localizedString(forIdentifier:value) ?? value).tag(value)
                    }
                } label: { row("language","globe") }.pickerStyle(.navigationLink).listRowInsets(insets)
                Link(destination:privacyURL) {
                    HStack(spacing:6) {
                        row("privacy","hand.raised.fill",.verifyFill)
                        Spacer(minLength:2)
                        Text("bigpump.cc/privacy").font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                        Image(systemName:"arrow.up.right").font(.footnote.bold())
                    }.foregroundStyle(Color.slate)
                }.listRowInsets(insets)
            }
            Section {
                Button { if billing.isPro { presets = true } else { plans = true } } label: {
                    HStack { row("presets","square.grid.2x2.fill"); Spacer(); Text("Pro").font(.caption.bold()); Image(systemName:"chevron.right").font(.footnote) }
                }.listRowInsets(insets)
                Picker(selection:$prefs.paper) {
                    ForEach(Paper.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                } label: { row("paper","doc.fill",.slate) }.listRowInsets(insets)
            } header: { if !compact { Text(t("defaults")) } }
            Section {
                Button { Task { await billing.manage() } } label: { row("manage","creditcard.fill",accessory:"chevron.right") }.listRowInsets(insets)
                Button { Task { await billing.restore() } } label: { row("restore","arrow.clockwise",.slate,accessory:"chevron.right") }.listRowInsets(insets).disabled(billing.busy)
                Link(destination:termsURL) { row("terms","doc.text.fill",.slate,accessory:"arrow.up.right") }.listRowInsets(insets)
            } header: { if !compact { Text(t("subscription")) } } footer: { Text(t("renew")).font(compact ? .caption : .footnote).fixedSize(horizontal:false,vertical:true) }
            Section {
                Button { review() } label: { row("rate","star.fill",.signal,accessory:"chevron.right") }
                    .listRowInsets(insets)
            } footer: {
                Label(t("local"),systemImage:"lock.fill").font(.footnote)
                    .frame(maxWidth:.infinity).padding(.top,compact ? 2 : 8)
            }
        }.listStyle(.insetGrouped).listSectionSpacing(compact ? 8 : 14)
            .contentMargins(.top,compact ? 5 : 10,for:.scrollContent)
            .environment(\.defaultMinListRowHeight,44)
            .scrollContentBackground(.hidden).background(Color.concrete)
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
