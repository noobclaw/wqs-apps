import SwiftUI
import StoreKit
import UniformTypeIdentifiers

func heroImage() -> UIImage? {
    Bundle.main.url(forResource: "dial_hero", withExtension: "png").flatMap { UIImage(contentsOfFile: $0.path) }
}
struct QuoteCard: View {
    let p: Project
    let anonymous: Bool
    var body: some View {
        VStack(alignment:.leading,spacing:36) {
            Text("TurnIndex").font(.custom("SpaceGrotesk-SemiBold",fixedSize:74)).foregroundStyle(Color.copper)
            Text(anonymous ? clockText(p.duration) : p.title).font(.system(size:36,weight:.medium,design:.monospaced)).lineLimit(2)
            Spacer()
            Text("“"+p.quote(anonymous)+"”").font(.system(size:72,weight:.medium,design:.serif)).minimumScaleFactor(0.64).lineLimit(6)
            Spacer()
            HStack(spacing:0) {
                ForEach(p.speakers) { speaker in
                    Color.voices[speaker.color].frame(width:CGFloat(p.percentage(speaker))*9.2,height:24)
                }
            }.clipShape(Capsule())
            ForEach(p.speakers) { speaker in
                HStack {
                    Text(anonymous ? p.alias(p.speakers.firstIndex(of:speaker) ?? 0):speaker.name).lineLimit(1).minimumScaleFactor(0.5)
                    Spacer()
                    Text("\(p.percentage(speaker))%").monospacedDigit()
                }.foregroundStyle(Color.voices[speaker.color])
            }.font(.system(size:40,weight:.semibold))
            Divider()
            Text("Made with TurnIndex").font(.custom("SpaceGrotesk-SemiBold",fixedSize:38))
        }.padding(80).frame(width:1080,height:1350).background(Color.paper).foregroundStyle(Color.ink)
            .environment(\.colorScheme,.light)
    }
    @MainActor func render() -> UIImage? {
        let renderer = ImageRenderer(content:self)
        renderer.scale = 1
        return renderer.uiImage
    }
}
struct DeliverySheet: UIViewControllerRepresentable {
    let file:Delivery
    let complete:(Bool)->Void
    func makeUIViewController(context:Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems:[file.id],applicationActivities:nil)
        vc.completionWithItemsHandler = { _,sent,_,error in complete(sent && error == nil) }
        return vc
    }
    func updateUIViewController(_ uiViewController:UIActivityViewController,context:Context) {}
}
struct Roster: View {
    @ObservedObject var m:Workbench
    @State var wrong = ""
    @State var right = ""
    @State var all = false
    @Environment(\.dynamicTypeSize) var size
    var body: some View {
        if m.page == .speakers {
        HStack { Text(m.t("speakers")).font(.title2.bold()); Spacer(); Text(m.p.title).font(.footnote) }
        SpeakerTimelineBar(p:m.p)
        VStack(spacing:16) {
            let projectID = m.p.id
            ForEach(m.p.speakers) { person in
                let layout = size > .large || m.language == "de" ? AnyLayout(VStackLayout(alignment:.leading)):AnyLayout(HStackLayout())
                layout {
                    Menu {
                        ForEach(0..<4) { c in
                            Button { m.edit(projectID) { $0.editSpeaker(person.id) { $0.color = c } } } label: { Text("● \(c+1)").foregroundStyle(Color.voices[c]) }
                        }
                    } label: {
                        Text(person.name.split(separator:" ").compactMap { $0.first }.prefix(2).map(String.init).joined())
                            .font(.system(size:14,weight:.bold)).foregroundStyle(Color.voices[person.color])
                            .frame(width:42,height:42).background(Color.voices[person.color].opacity(0.15),in:Circle())
                    }
                    TextField(m.t("speaker"),text:Binding(get:{person.name},set:{ value in m.edit(projectID) { $0.editSpeaker(person.id) { $0.name = value } } }),axis:.vertical)
                        .textFieldStyle(.roundedBorder)
                    Text("\(m.p.percentage(person))%").foregroundStyle(Color.voices[person.color])
                    Menu(m.t("merge")) {
                        ForEach(m.p.speakers.filter { $0.id != person.id }) { s in
                            Button(s.name) { m.edit(projectID) { $0.merge(person.id,into:s.id) } }
                        }
                    }.disabled(m.p.speakers.count<2)
                }.font(.subheadline)
            }
        }.slab()
        Text(m.t("rename")).font(.footnote).foregroundStyle(Color.muted)
        }
        if m.page == .speakers { Text(m.t("glossary")).font(.title2.bold()).accessibilityIdentifier("glossary") }
        VStack(spacing:11) {
            ForEach(m.library.rules) { rule in
                HStack {
                    Text(rule.wrong).frame(maxWidth:.infinity,alignment:.leading)
                    Text("→").foregroundStyle(Color.copper)
                    Text(rule.right).bold().frame(maxWidth:.infinity,alignment:.leading)
                    Button { _ = m.update { $0.removeRule(rule.id) } } label: { Image(systemName:"trash") }.accessibilityLabel(m.t("remove"))
                }
                Divider()
            }
            HStack {
                TextField(m.t("wrong"),text:$wrong,axis:.vertical)
                Text("→")
                TextField(m.t("right"),text:$right,axis:.vertical)
            }.textFieldStyle(.roundedBorder)
            Button("+ "+m.t("add_rule")) {
                m.update { $0.rules.append(Rule(wrong:wrong,right:right)) }
                wrong = ""; right = ""
            }.disabled(wrong.isEmpty || right.isEmpty)
        }.slab()
        Toggle(m.t("entire"),isOn:$all)
        Button(m.t("apply_rules")) { _ = m.update { $0.apply(all ? nil : m.p.id) } }.buttonStyle(ActionStyle())
        Button(m.t("undo")) { _ = m.update { $0.restore() } }.buttonStyle(ActionStyle(filled:false)).disabled(m.library.undo.isEmpty)
    }
}
struct Panels: View {
    @ObservedObject var m:Workbench
    @ObservedObject var store:Store
    @Environment(\.requestReview) var requestReview
    @Environment(\.openURL) var openURL
    var title:String {
        switch m.page {
        case .speakers:return "roster"
        case .glossary:return "glossary"
        case .settings:return "settings"
        case .share:return "card"
        case .output:return "export_title"
        default:return ""
        }
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                HStack {
                    Button { m.page = m.page == .paywall ? m.previous:.home } label: {
                        Image(systemName:"chevron.left").frame(width:40,height:44)
                    }.accessibilityIdentifier("back")
                    if !title.isEmpty { Text(m.t(title)).font(.custom("SpaceGrotesk-SemiBold",size:23)) }
                }
                switch m.page {
                case .speakers,.glossary: Roster(m:m).disabled(m.running)
                case .settings: settings
                case .paywall: paywall
                case .share: share
                case .output:
                    Text(m.p.title).font(.title2.bold())
                    ForEach(["txt","md","docx","zip"],id:\.self) { f in
                        Button(f=="md" ? "Markdown":f.uppercased()) { m.send(f) }.buttonStyle(ActionStyle(filled:false))
                    }
                    Button(m.t("backup")) { m.send("all") }.buttonStyle(ActionStyle())
                    Text(m.t("free_export"))
                    if !store.pro { Text(m.t("quota")+" · "+clockText(max(0,1200000-m.library.used))).monospacedDigit() }
                case .home: EmptyView()
                }
            }.padding(16)
        }.scrollDismissesKeyboard(.interactively)
    }
    @State private var image:UIImage?
    private struct CardKey:Equatable { let project:Project; let anonymous:Bool }
    @ViewBuilder var share:some View {
        let key = CardKey(project:m.p,anonymous:m.library.anonymize)
        Toggle(m.t("hide"),isOn:Binding(get:{m.library.anonymize},set:{ flag in m.update { $0.anonymize = flag } }))
            .accessibilityIdentifier("hide")
            .onChange(of:key,initial:true) { _,current in
                image = QuoteCard(p:current.project,anonymous:current.anonymous).render()
            }
        if let image {
            Image(uiImage:image).resizable().scaledToFit().frame(maxWidth:m.page == .settings ? 185:355)
                .clipShape(RoundedRectangle(cornerRadius:16)).frame(maxWidth:.infinity)
            Button(m.t("share")) { m.send("png",image:image) }.buttonStyle(ActionStyle()).accessibilityIdentifier("send")
        }
    }
    func row(_ key:String,_ icon:String,_ subtitle:String = "") -> some View {
        HStack(spacing:13) {
            Image(systemName:icon).font(.system(size:19)).frame(width:26).foregroundStyle(Color.copper)
            VStack(alignment:.leading,spacing:4) {
                Text(m.t(key)).bold()
                if !subtitle.isEmpty { Text(subtitle).font(.footnote).foregroundStyle(Color.muted) }
            }
            Spacer()
            Image(systemName:"chevron.right").font(.caption)
        }.padding(.vertical,9).contentShape(Rectangle())
    }
    @ViewBuilder var settings:some View {
        Button { m.paywall() } label: {
            HStack {
                if let hero = heroImage() { Image(uiImage:hero).resizable().frame(width:80,height:80) }
                VStack(alignment:.leading) {
                    Text("TurnIndex Pro").font(.custom("SpaceGrotesk-SemiBold",size:23))
                    Text(store.pro ? m.t("saved"):m.t("unlimited")).font(.footnote)
                }
                Spacer()
            }.foregroundStyle(.white).padding().background(Color(red:0.11,green:0.09,blue:0.08),in:RoundedRectangle(cornerRadius:24))
        }.accessibilityIdentifier("pro")
        VStack {
            Menu {
                ForEach(languages,id:\.self) { tag in Button(nativeNames[languages.firstIndex(of:tag) ?? 0]) { m.language = tag } }
            } label: { row("language","globe",nativeNames[languages.firstIndex(of:m.language) ?? 0]) }.accessibilityIdentifier("language")
            Divider()
            Link(destination:privacyURL) { row("privacy","hand.raised","bigpump.cc") }.accessibilityIdentifier("privacy")
            Divider()
            Button {
                openURL(URL(string:"https://apps.apple.com/app/id6852425791?action=write-review")!) { accepted in if !accepted { requestReview() } }
            } label: { row("rate","star") }
            Divider()
            Link(destination:URL(string:"mailto:lineascription@gmail.com")!) { row("support","envelope","lineascription@gmail.com") }
        }.buttonStyle(.plain).multilineTextAlignment(.leading).slab()
        share
    }
    var paywall: some View {
        VStack(spacing:17) {
            if let hero = heroImage() { Image(uiImage:hero).resizable().frame(width:126,height:126) }
            Text("TurnIndex Pro").font(.custom("SpaceGrotesk-SemiBold",size:34))
            if store.busy || store.loading { ProgressView() }
            if let price = store.product?.displayPrice {
                Text(price+" "+m.t("once")).font(.title3.bold()).foregroundStyle(Color.copper)
            } else if !store.loading {
                Button(m.t("price_retry")) { Task { await store.reload() } }
            }
            VStack(alignment:.leading,spacing:18) {
                Label(m.t("unlimited"),systemImage:"infinity")
                Label(m.t("resume_info"),systemImage:"waveform")
                Label(m.t("private_info"),systemImage:"checkmark.shield")
            }.font(.headline).slab()
            Button(m.t(store.pro ? "saved":"unlock")) { Task { await store.purchase(restore:false) } }
                .buttonStyle(ActionStyle()).disabled(store.busy || store.loading || store.pro || store.product == nil).accessibilityIdentifier("unlock")
            Button(m.t("restore")) { Task { await store.purchase(restore:true) } }.disabled(store.busy).accessibilityIdentifier("restore")
            Text(m.t("free_export")).font(.footnote)
            Link(m.t("privacy"),destination:privacyURL).accessibilityIdentifier("privacy")
        }.frame(maxWidth:.infinity).task { await store.reload() }
    }
}

@main struct TurnIndexApp: App {
    @StateObject private var model = Workbench()
    @StateObject private var store = Store()
    var body:some Scene {
        WindowGroup { Root(m:model,store:store) }
    }
}
struct Root:View {
    @ObservedObject var m:Workbench
    @ObservedObject var store:Store
    @Environment(\.requestReview) var requestReview
    var body: some View {
        ZStack {
            Color.paper.ignoresSafeArea()
            if m.page == .home { Home(m:m) }
            else { Panels(m:m,store:store).id(m.page) }
        }.foregroundStyle(Color.ink).tint(.copper)
        .task { await store.start() }
        .onChange(of:store.message) { _,value in if let value { m.message = value; store.message = nil } }
        .onChange(of:store.pro) { _,value in if value && m.page == .paywall { m.page = .home } }
        .fileImporter(isPresented:$m.picker,allowedContentTypes:[.audio]) { result in
            if case let .success(url) = result { Task { await m.open(url,pro:store.pro) } }
        }
        .sheet(item:$m.sharing,onDismiss:m.afterShare) { file in
            DeliverySheet(file:file) { m.delivered($0,eligible:file.eligible) }
        }
        .alert(m.t(m.message ?? "done"),isPresented:Binding(get:{m.message != nil},set:{ if !$0 { m.message = nil } })) {
            Button(m.t("done"),role:.cancel) {}
        }
        .alert(m.t("rate"),isPresented:$m.review) {
            Button(m.t("rate")) { requestReview() }
            Button(m.t("later"),role:.cancel) {}
        }
        #if DEBUG
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-dark") ? .dark : (ProcessInfo.processInfo.arguments.contains("-light") ? .light:nil))
        #endif
    }
}
