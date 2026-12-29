import SwiftUI
import UniformTypeIdentifiers

struct Materials: View {
    @EnvironmentObject var s:Studio
    @EnvironmentObject var store:Store
    @State private var box=""
    @State private var byArea=false
    @FocusState private var focused:Bool
    var t:Words { s.words }
    var body:some View {
        NavigationStack {
            List {
                if let p=s.plan {
                    let b=p.bom(store.pro,s.unit==2)
                    HStack { RoomMenu(); Spacer(); Text(t.area(p,s.unit)).font(.caption.monospaced()) }
                    HStack(alignment:.top) {
                        stat("whole",String(p.whole),.blue)
                        stat("cuts",String(p.cuts),Color(red:0.77,green:0.34,blue:0.23))
                        Button { if !store.pro { s.panel = .unlock } } label:{
                            stat("reuse",store.pro ? String(p.reuse) : "Pro",.teal)
                        }.buttonStyle(.plain)
                    }.padding(.vertical,10)
                    Section {
                        LabeledContent(t("boxes")) { Text("\(b.boxes)").font(.largeTitle.bold()).foregroundStyle(.blue) }
                        LabeledContent(t("total"),value:String(b.total))
                        boxControls
                        LabeledContent(t("waste"),value:"\(s.r.waste)%")
                        Slider(value:Binding(get:{Double(s.r.waste)},set:{ v in s.change { $0.waste=Int(v) } }),in:0...50,step:1)
                    }
                    Section {
                        LabeledContent(t("mortar"),value:"\(b.mortar) × "+(s.unit==2 ? "20 kg" : "50 lb"))
                        Picker(t("trowel"),selection:Binding(get:{s.r.trowel},set:{ v in s.change { $0.trowel=v } })) {
                            ForEach(0..<3,id:\.self) { n in Text(s.dim(joints[n+3])).tag(n) }
                        }
                        LabeledContent(t("grout"),value:Measure.decimal(b.weight)+(s.unit==2 ? " kg" : " lb"))
                        LabeledContent(t("bags"),value:"\(b.bags) × "+(s.unit==2 ? "5 kg" : "10 lb"))
                    }
                    Section {
                        Button(t("cutlist")) { s.panel = s.r.pattern>=3 && !store.pro ? .unlock : .cutlist }
                        HStack {
                            MapView(p:p,t:t,unit:s.unit,margin:4).frame(width:64,height:90)
                            Button(t("pdf")) { s.export(true,store.pro) }.buttonStyle(.borderedProminent)
                                .disabled(s.exporting).accessibilityIdentifier("pdf")
                        }
                        Button { s.panel = .share } label:{ Label(t("share")+"  1080 × 1350",systemImage:"square.and.arrow.up") }
                    }
                } else { ProgressView() }
            }.navigationTitle(t("materials"))
                .toolbar { ToolbarItemGroup(placement:.keyboard) { Spacer(); Button(t("done")) { focused=false } } }
        }
    }
    var boxControls:some View {
        let factor=s.unit==2 ? 0.09290304 : 1
        return HStack {
            Picker("",selection:$byArea) {
                Text(t("perbox")).tag(false); Text(t("coverage")+(s.unit==2 ? " m²" : " ft²")).tag(true)
            }.labelsHidden()
            TextField(byArea ? Measure.decimal(s.r.coverage*factor) : String(s.r.perBox),text:$box)
                .keyboardType(.decimalPad).focused($focused).multilineTextAlignment(.trailing).monospaced()
                .onChange(of:box) { _,v in
                    if byArea,let n=Double(v.replacingOccurrences(of:",",with:".")),(0.01...10000).contains(n/factor) {
                        s.change { $0.coverage=n/factor }
                    } else if !byArea,let n=Int(v),(1...10000).contains(n) { s.change { $0.perBox=n; $0.coverage=0 } }
                }
        }.onChange(of:s.r.id,initial:true) { byArea=s.r.coverage>0; box="" }
            .onChange(of:byArea) { box=""; if !byArea { s.change { $0.coverage=0 } } }
    }
    func stat(_ key:String,_ value:String,_ color:Color)->some View {
        VStack {
            Image(systemName:key=="whole" ? "rectangle.fill" : "rectangle.split.2x1.fill").font(.title2).foregroundStyle(color)
            Text(value).font(.title.bold()).monospacedDigit()
            Text(t(key)).font(.caption).multilineTextAlignment(.center)
        }.frame(maxWidth:.infinity)
    }
}

struct SettingsRows:View {
    @EnvironmentObject var s:Studio
    @EnvironmentObject var store:Store
    var t:Words { s.words }
    var body:some View {
        Section(t("settings")) {
            row(.language,"globe",languageNames[languages.firstIndex(of:s.book.lang) ?? 0])
            row(.privacy,"lock")
            row(.terms,"doc.text")
            row(.units,"ruler",t(units[s.unit]))
            Link(destination:URL(string:"itms-apps://itunes.apple.com/app/id6853163887?action=write-review")!) {
                Label(t("rate"),systemImage:"star").foregroundStyle(.orange)
            }
            row(.unlock,"diamond",store.pro ? "✓" : "")
            Button { Task { await store.manageSubscriptions() } } label:{
                Label(t("manage"),systemImage:"creditcard")
            }.accessibilityIdentifier("manage")
            Text(t("renewal")).font(.footnote).foregroundStyle(.secondary)
        }
    }
    func row(_ panel:Panel,_ symbol:String,_ detail:String="")->some View {
        Button {
            s.panel=panel
        } label:{
            LabeledContent { Text(detail) } label:{ Label(t(panel.rawValue),systemImage:symbol) }
        }.accessibilityIdentifier(panel.rawValue)
    }
}
struct Projects: View {
    @EnvironmentObject var s:Studio
    @EnvironmentObject var store:Store
    @State private var deleting:Room?
    @State private var importing=false
    var t:Words { s.words }
    var body:some View {
        NavigationStack {
            List {
                Section {
                    if store.pro {
                        let plans=Array(s.plans.values)
                        let count=plans.map { $0.bom(true,s.unit==2) }
                        Text(t("combined")).bold()
                        Text(t.area(plans.reduce(0.0){$0+$1.area},s.unit))
                        Text("\(t("boxes")) \(count.reduce(0){$0+$1.boxes}) · \(t("mortar")) \(count.reduce(0){$0+$1.mortar})")
                    } else { Button(t("combined")+" · Pro") { s.panel = .unlock } }
                    ForEach(s.book.rooms) { room in roomRow(room) }
                    Button { s.submit(Room(),store.pro) } label:{ Label(t("add"),systemImage:"plus.circle.fill") }
                        .accessibilityIdentifier("add")
                }
                Button { s.panel = .share } label:{
                    HStack {
                        if let p=s.plan { MapView(p:p,t:t,unit:s.unit,margin:3,hero:true).frame(width:52,height:65) }
                        Text(t("share")+" · 1080 × 1350")
                    }
                }
                SettingsRows()
                Section {
                    Button(t("backup")) { s.export(false,store.pro) }
                    Button(t("import")) { importing=true }
                }
            }.navigationTitle(t("projects"))
                .toolbar { Button { s.submit(Room(),store.pro) } label:{ Image(systemName:"plus.circle.fill") } }
                .alert(t("delete")+"?",isPresented:Binding(get:{deleting != nil},set:{_ in deleting=nil}),presenting:deleting) { room in
                    Button(t("delete"),role:.destructive) { var b=s.book; b.remove(room); s.save(b) }
                    Button(t("cancel"),role:.cancel) {}
                }
                .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
                    do {
                        let url=try result.get()
                        let access=url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        let b=try Storage(file:url).decode(Data(contentsOf:url))
                        if b.allows(store.pro) { s.pending=b } else { s.panel = .unlock }
                    } catch { s.alert="error" }
                }
                .alert(t("replace"),isPresented:Binding(get:{s.pending != nil},set:{_ in s.pending=nil}),presenting:s.pending) { b in
                    Button(t("import"),role:.destructive) { s.save(b) }
                    Button(t("cancel"),role:.cancel) {}
                }
        }
    }
    func roomRow(_ r:Room)->some View {
        HStack {
            Button {
                var b=s.book; b.selected=r.id; s.save(b); s.tab=0
            } label:{
                HStack {
                    if let p=s.plans[r.id] {
                        MapView(p:p,t:t,unit:s.unit,margin:0).frame(width:46,height:46)
                        VStack(alignment:.leading) {
                            Text(t.title(r)).bold()
                            Text("\(t.area(p,s.unit)) · \(p.bom(store.pro,s.unit==2).boxes) \(t("boxes"))").font(.caption)
                        }
                    } else { Text(t.title(r)) }
                }
            }.buttonStyle(.plain)
            Spacer()
            Menu {
                Button(t("duplicate")) {
                    var copy=r; copy.id=UUID().uuidString; copy.name=t.title(r)+" 2"; copy.isSample=false
                    s.submit(copy,store.pro)
                }
                Button(t("delete"),role:.destructive) { deleting=r }
            } label:{ Image(systemName:"ellipsis.circle").padding(6) }
        }
    }
}
