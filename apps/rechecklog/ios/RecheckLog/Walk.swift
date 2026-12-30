import SwiftUI

struct Walk: View {
    let job: Job
    @Binding var modal: Surface?
    @Binding var editing: Issue?
    @EnvironmentObject var store: Journal
    @EnvironmentObject var prefs: Preferences
    @State var room = ""
    @State var adding = false
    @State var name = ""
    @State var expanded = false
    var t: Catalog { prefs.t }
    var visible: [Issue] { job.items.filter { room.isEmpty || $0.room == room } }
    var closed: [Issue] { visible.filter { $0.state == .verified } }
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Button { modal = .jobs } label: {
                    HStack {
                        Text(job.name).font(.headline).lineLimit(2)
                        Image(systemName:"chevron.down").font(.caption.bold())
                    }.padding(.horizontal,16).frame(minHeight:40).background(Color.surface,in:Capsule())
                }.accessibilityIdentifier("jobs")
                Spacer(minLength:0)
                Button { modal = .card } label: { Image(systemName:"square.and.arrow.up").frame(width:44,height:44) }
                    .accessibilityIdentifier("sharecard").accessibilityLabel(t("card"))
                Button { modal = .settings } label: { Image(systemName:"gearshape").frame(width:44,height:44) }
                    .accessibilityIdentifier("settings").accessibilityLabel(t("settings"))
            }.font(.title3).padding(.horizontal,16).padding(.vertical,6).buttonStyle(.plain)
            List {
                Section {
                    GaugePanel(job:job).padding(.horizontal,16).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }.listRowSeparator(.hidden)
                Section {
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack(spacing:7) {
                            ForEach([""]+job.rooms,id:\.self) { value in
                                Button { room = value } label: { Text(value.isEmpty ? t("all") : t.field(value)).chip(room == value) }
                            }
                            if !job.archived {
                                Button { name = ""; adding = true } label: { Text("+ "+t("room")).chip(false) }
                            }
                        }
                    }.contentMargins(.horizontal,16,for:.scrollContent)
                        .listRowSeparator(.hidden)
                        .buttonStyle(.plain).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                Section { rows(visible.filter { $0.state != .verified }) }
                if expanded { Section { rows(closed) } }
                if visible.isEmpty {
                    Text(t("empty")).foregroundStyle(Color.slate).listRowBackground(Color.clear)
                }
            }.listStyle(.plain).listSectionSpacing(6).scrollContentBackground(.hidden)
                .contentMargins(.top,3,for:.scrollContent).contentMargins(.horizontal,0,for:.scrollContent)
            Divider()
            HStack {
                Button { withAnimation { expanded.toggle() } } label: {
                    HStack(spacing:6) {
                        Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.seal)
                        Text("\(closed.count) "+t("verified"))
                        Image(systemName:"chevron.down").rotationEffect(.degrees(expanded ? 180 : 0))
                    }.font(.subheadline).frame(minHeight:44)
                }.disabled(closed.isEmpty && !expanded)
                Spacer(minLength:6)
                if job.archived {
                    Button(t("archived")) { modal = .jobs }
                } else {
                    Button {
                        var draft: Issue?
                        if store.run({ try store.edit(job.id) {
                            if !room.isEmpty { $0.lastRoom = room }
                            draft = $0.begin()
                        } }) { editing = draft }
                    } label: {
                        Label(t("log"),systemImage:"plus").font(.headline).foregroundStyle(Color.blackInk)
                            .padding(.horizontal,18).frame(minHeight:54).background(Color.safety,in:Capsule())
                            .shadow(color:.black.opacity(0.11),radius:6,y:4)
                    }.accessibilityIdentifier("log")
                }
            }.padding(.horizontal,16).padding(.vertical,10).lineLimit(1).minimumScaleFactor(0.8)
                .background(Color.surface.opacity(0.48))
        }
        .alert(t("room"),isPresented:$adding) {
            TextField(t("room"),text:$name)
            Button(t("save")) {
                let value = name.trimmingCharacters(in:.whitespacesAndNewlines)
                guard !value.isEmpty else { return }
                if store.run({ try store.edit(job.id) {
                    if !$0.rooms.contains(value) { $0.rooms.append(value) }
                    $0.lastRoom = value
                } }) { room = value }
            }
            Button(t("cancel"),role:.cancel) {}
        }
    }
    func rows(_ items: [Issue]) -> some View {
        ForEach(items) { item in
            Button { editing = item } label: {
                HStack(spacing:12) {
                    ZStack(alignment:.bottomLeading) {
                        if let photo = item.first.photos.first {
                            Evidence(url:store.disk.url(job.id,photo),marks:photo.marks,aspectFill:true)
                        } else { Color.rule.overlay(Image(systemName:"camera").foregroundStyle(Color.steel)) }
                        Text(item.tag).font(.mono(11)).padding(4).foregroundStyle(.white)
                            .background(Color.blackInk,in:RoundedRectangle(cornerRadius:5)).padding(2)
                    }.frame(width:70,height:70).clipShape(RoundedRectangle(cornerRadius:11))
                    VStack(alignment:.leading,spacing:4) {
                        Text(item.title.isEmpty ? t("draft") : t.field(item.title)).font(.headline).lineLimit(2)
                        HStack {
                            Text(t.field(item.trade)).foregroundStyle(Color.steel).padding(.horizontal,7).padding(.vertical,2)
                                .background(Color.steel.opacity(0.09),in:RoundedRectangle(cornerRadius:5))
                            Text(t.field(item.room)).foregroundStyle(Color.slate)
                        }.font(.caption.weight(.medium))
                        HStack(spacing:6) {
                            Circle().fill(item.state.color).frame(width:8,height:8)
                            Text("V\(item.latest.visit)").font(.mono(12)).foregroundStyle(Color.slate)
                            Text(t(item.draft ? "draft" : item.state.rawValue)).font(.caption.bold())
                                .foregroundStyle(item.state == .open ? Color.ink : item.state.color)
                        }
                    }
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(Color.slate)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            .listRowInsets(EdgeInsets(top:10,leading:27,bottom:10,trailing:28))
            .listRowSeparator(.hidden)
            .listRowBackground(
                UnevenRoundedRectangle(topLeadingRadius:item.id == items.first?.id ? 17 : 0,
                                       bottomLeadingRadius:item.id == items.last?.id ? 17 : 0,
                                       bottomTrailingRadius:item.id == items.last?.id ? 17 : 0,
                                       topTrailingRadius:item.id == items.first?.id ? 17 : 0)
                    .fill(Color.surface).padding(.horizontal,16)
                    .overlay(alignment:.bottom) {
                        if item.id != items.last?.id { Divider().padding(.horizontal,27) }
                    }
            )
            .swipeActions {
                if !job.archived {
                    Button {
                        store.run { try store.resolve(item.id,job:job.id,state:item.state == .verified ? .reopened : .verified,recheck:false,pro:false) }
                    } label: { Text(t(item.state == .verified ? "reopen" : "verify")) }.tint(item.state == .verified ? Color.failed : .verifyFill)
                }
            }
        }
    }
}
struct GaugePanel: View {
    let job: Job
    @EnvironmentObject var prefs: Preferences
    var body: some View {
        let t = prefs.t, c = Counts(job.items)
        VStack(spacing:9) {
            HStack {
                Text(t("closure").uppercased()).foregroundStyle(Color.slate)
                Spacer()
                Text(t("visit").uppercased()+String(format:" %02d",job.visit)).foregroundStyle(Color.steel)
            }.font(.mono(11))
            HStack(alignment:.center) {
                HStack(alignment:.firstTextBaseline,spacing:3) {
                    Text(String(c.verified)).font(.system(size:40,weight:.bold,design:.monospaced))
                    Text("/\(c.total)").font(.mono(24)).foregroundStyle(Color.slate)
                    Text("● "+t("verified")).foregroundStyle(Color.seal).font(.caption.bold())
                }
                Spacer(minLength:3)
                VStack(alignment:.leading,spacing:6) {
                    ForEach([StateCode.reopened,.open],id:\.self) { s in
                        HStack(spacing:6) {
                            Circle().fill(s.color).frame(width:8,height:8)
                            Text("\(s == .open ? c.open : c.reopened) "+t(s.rawValue)).font(.footnote.weight(.medium))
                        }
                    }
                }
            }.lineLimit(1).minimumScaleFactor(0.75)
            Ribbon(counts:c,ticks:true)
        }.panel(16)
    }
}
struct Jobs: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var tab: Int
    @Binding var editing: Issue?
    @EnvironmentObject var store: Journal
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var billing: Billing
    @Environment(\.dismiss) var dismiss
    @State var name = ""
    @State var client = ""
    @State var address = ""
    @State var plans = false
    @State var delete = false
    var t: Catalog { prefs.t }
    func select(_ id: UUID, item: Issue? = nil) {
        if store.run({ try store.change { $0.selected = id } }) {
            tab = 0
            dismiss()
            if let item { DispatchQueue.main.asyncAfter(deadline:.now()+0.45) { editing = item } }
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section(t("newJob")) {
                    TextField(t("job"),text:$name).onChange(of:name) { _,s in name = Job.singleLine(s,limit:56) }
                    TextField(t("client"),text:$client).onChange(of:client) { _,s in client = Job.singleLine(s,limit:60) }
                    TextField(t("address"),text:$address).onChange(of:address) { _,s in address = Job.singleLine(s,limit:120) }
                    Button(t("create")) {
                        guard billing.isPro || store.data.slotAvailable else { plans = true; return }
                        var job = Job(name:name,client:client,address:address)
                        if billing.isPro {
                            job.rooms += store.data.rooms.filter { !defaultRooms.contains($0) }
                            job.trades += store.data.trades.filter { !defaultTrades.contains($0) }
                        }
                        if store.run({ try store.change { try $0.add(job,pro:billing.isPro) } }) { tab = 0; dismiss() }
                    }.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                Section(t("jobs")) {
                    ForEach(store.data.jobs) { job in
                        HStack {
                            Button { select(job.id) } label: {
                                VStack(alignment:.leading) {
                                    Text(job.name).bold()
                                    Text(t(job.sample ? "sample" : job.archived ? "archived" : "active")+" · \(job.items.count)").font(.caption)
                                }
                            }
                            Spacer()
                            Button(t(job.sample ? "delete" : job.archived ? "activate" : "archive")) {
                                if job.sample { delete = true; return }
                                if job.archived && !billing.isPro && !store.data.slotAvailable { plans = true; return }
                                store.run { try store.edit(job.id) { $0.archived.toggle() } }
                            }.font(.subheadline)
                        }.buttonStyle(.borderless)
                    }
                    if !store.data.jobs.contains(where:\.sample) {
                        Button(t("sample")) { store.run { try store.addSample() } }
                    }
                }
                Section {
                    if billing.isPro {
                        ForEach(store.data.jobs.filter { !$0.archived }) { job in
                            ForEach(job.queue) { item in
                                Button(job.name+" · "+item.tag+" "+t.field(item.title)) { select(job.id,item:item) }
                            }
                        }
                    } else { Button(t("cross")+" · Pro") { plans = true } }
                } header: { Text(t("cross")) }
            }.navigationTitle(t("jobs")).toolbar { Button(t("done")) { dismiss() } }
            .fullScreenCover(isPresented:$plans) { Plans(scheme:scheme) }
            .diskNotice(store,t,active:!plans)
            .confirmationDialog(t("delete"),isPresented:$delete) {
                Button(t("delete"),role:.destructive) {
                    guard let sample = store.data.jobs.first(where:\.sample) else { return }
                    if store.run({ try store.change { $0.jobs.removeAll(where:\.sample) } }) {
                        try? FileManager.default.removeItem(at:store.disk.media(sample.id))
                    }
                }
            }
        }
    }
}
