import Combine
import SwiftUI
import StoreKit

extension Color {
    static func rgb(_ value: Int) -> Color {
        Color(red:Double(value>>16)/255,green:Double((value>>8)&255)/255,blue:Double(value&255)/255)
    }
    static func pair(_ light: Int,_ dark: Int) -> Color {
        Color(uiColor:UIColor { traits in UIColor(Color.rgb(traits.userInterfaceStyle == .dark ? dark : light)) })
    }
    static let concrete = pair(0xf4f4f0,0x10151c), surface = pair(0xffffff,0x18202b)
    static let ink = pair(0x14181f,0xf2f5f8), slate = pair(0x556070,0xb7c3d1)
    static let rule = pair(0xdce0e6,0x344153), steel = pair(0x244b7a,0x99bde8)
    static let activeTab = pair(0x935600,0xf2a900)
    static let signal = pair(0xd98a00,0xf2a900), safety = rgb(0xf2a900)
    static let seal = pair(0x0f8a5f,0x46d59f), failed = pair(0xd1342f,0xff817b)
    static let verifyFill = rgb(0x0f8159), blackInk = rgb(0x14181f)
}
extension StateCode {
    var color: Color { switch self { case .verified: .seal; case .reopened: .failed; case .open: .signal } }
}
extension Font {
    static func mono(_ n: CGFloat) -> Font { .system(size:n,weight:.semibold,design:.monospaced) }
}
extension Journal {
    func failureBinding(active: Bool) -> Binding<Bool> {
        Binding(get:{ active && self.failure != nil },set:{ shown in
            if active && !shown { self.failure = nil }
        })
    }
}

extension View {
    func diskNotice(_ store: Journal,_ t: Catalog, active: Bool = true) -> some View {
        alert(t("failed"),isPresented:store.failureBinding(active:active)) {
            Button(t("ok")) {}
        } message: { Text(t("diskError")) }
    }

    func panel(_ padding: CGFloat = 14) -> some View {
        self.padding(padding).background(Color.surface,in:RoundedRectangle(cornerRadius:17))
            .shadow(color:.black.opacity(0.045),radius:4,y:2)
    }
    func action(_ fill: Color = .safety) -> some View {
        self.font(.headline).lineLimit(1).minimumScaleFactor(0.78).foregroundStyle(fill == .safety ? Color.blackInk : .white)
            .padding(.horizontal,10).frame(maxWidth:.infinity,minHeight:50)
            .background(fill,in:RoundedRectangle(cornerRadius:14))
    }
    func chip(_ selected: Bool) -> some View {
        self.font(.subheadline.weight(.semibold)).foregroundStyle(selected ? Color.surface : Color.ink)
            .padding(.horizontal,15).frame(height:35)
            .background(selected ? Color.ink : Color.surface,in:Capsule())
            .overlay(Capsule().stroke(Color.rule,lineWidth:selected ? 0 : 0.8)).frame(minHeight:44)
    }
}
struct Activity: UIViewControllerRepresentable {
    let url: URL
    var completed: () -> Void = {}
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems:[url],applicationActivities:nil)
        vc.completionWithItemsHandler = { _,done,_,_ in if done { DispatchQueue.main.async { completed() } } }
        return vc
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
struct SharedFile: Identifiable { let url: URL; var id: URL { url } }
struct Ribbon: View {
    let counts: Counts
    var ticks = false
    var body: some View {
        Canvas { c,size in
            let n = CGFloat(max(1,counts.total))
            let height = size.height - (ticks ? 11 : 0)
            var index = 0
            if counts.total == 0 { c.fill(Path(CGRect(x:0,y:0,width:size.width,height:height)),with:.color(.rule)) }
            for (state,num) in zip(StateCode.allCases,counts.values) where num > 0 {
                let blocks = ticks && size.width/n > 3 ? num : 1
                let w = size.width/n * CGFloat(num)/CGFloat(blocks)
                for b in 0..<blocks {
                    let x = CGFloat(index)*size.width/n + CGFloat(b)*w
                    let box = CGRect(x:x,y:0,width:max(0.5,w-min(2,w*0.14)),height:height)
                    c.fill(Path(roundedRect:box,cornerRadius:3),with:.color(state.color))
                    if ticks {
                        c.fill(Path(CGRect(x:x,y:height+3,width:1,height:b%3 == 0 ? 7 : 4)),with:.color(.steel.opacity(0.4)))
                    }
                }
                index += num
            }
        }.frame(height:ticks ? 34 : 11)
    }
}
struct Evidence: View {
    let url: URL
    var marks: [Mark] = []
    var limit = 400
    var aspectFill = false
    var onFrame: (CGRect) -> Void = { _ in }
    @State private var image: CGImage?
    var body: some View {
        GeometryReader { g in
            if let image {
                let box = Media.fit(image,in:CGRect(origin:.zero,size:g.size),aspectFill:aspectFill)
                ZStack {
                    let photo = Image(decorative:image,scale:1).resizable()
                    if aspectFill {
                        photo.scaledToFill().frame(width:g.size.width,height:g.size.height).clipped()
                    } else {
                        photo.frame(width:box.width,height:box.height).position(x:box.midX,y:box.midY)
                    }
                    Canvas { c,_ in
                        for mark in marks {
                            let p = Path(Media.path(mark,in:box))
                            c.stroke(p,with:.color(.white),lineWidth:4)
                            c.stroke(p,with:.color(.red),lineWidth:2.5)
                        }
                    }
                }.onChange(of:box,initial:true) { _,frame in onFrame(frame) }
            } else { Color.rule.overlay(Image(systemName:"photo").foregroundStyle(Color.slate)) }
        }
        .background(Color.rule.opacity(0.5)).clipped()
        .task(id:url) {
            let file = url, size = limit
            let loaded = await Task.detached(priority:.userInitiated) { Media.decode(file,limit:size) }.value
            if !Task.isCancelled { image = loaded }
        }.onDisappear { image = nil }
    }
}

final class Preferences: ObservableObject {
    @Published var language: String { didSet { UserDefaults.standard.set(language,forKey:"language") } }
    @Published var paper: Paper { didSet { UserDefaults.standard.set(paper.rawValue,forKey:"paper") } }
    var t: Catalog { Catalog(language) }
    init() {
        let language = UserDefaults.standard.string(forKey:"language") ?? Bundle.main.preferredLocalizations.first ?? "en"
        self.language = languages.contains(language) ? language : "en"
        paper = Paper(rawValue:UserDefaults.standard.string(forKey:"paper") ?? "") ?? .letter
    }
}

@main struct RecheckLogApp: App {
    @StateObject private var journal: Journal
    @StateObject private var billing = Billing()
    @StateObject private var prefs = Preferences()
    @Environment(\.scenePhase) private var phase
    private let style: ColorScheme?
    init() {
        var root = URL.applicationSupportDirectory.appendingPathComponent("RecheckLog")
        var color: ColorScheme?
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-sampleTest") {
            root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            color = args.contains("-darkTest") ? .dark : .light
        }
        #endif
        style = color
        _journal = StateObject(wrappedValue:Journal(root:root))
    }
    var body: some Scene {
        WindowGroup {
            Home().environmentObject(journal).environmentObject(prefs).environmentObject(billing)
                .environment(\.locale,Locale(identifier:prefs.language)).preferredColorScheme(style)
                .onChange(of:phase) { _,value in if value == .active { Task { await billing.refresh() } } }
                .task { await billing.start() }
        }
    }
}

enum Surface: String, Identifiable {
    case settings, jobs, card, pro
    var id: String { rawValue }
}
struct Home: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject var store: Journal
    @EnvironmentObject var prefs: Preferences
    @Environment(\.requestReview) var review
    @Environment(\.scenePhase) var phase
    @State var tab = 0
    @State var modal: Surface?
    @State var prompt = false
    @State var feedback = false
    @State var failedAt: Date?
    @State var started = Date()
    @State var editing: Issue?
    private static let timer = Timer.publish(every:15,on:.main,in:.common).autoconnect()
    var t: Catalog { prefs.t }
    var body: some View {
        VStack(spacing:0) {
            if let job = store.job {
                Group {
                    switch tab {
                    case 0: Walk(job:job,modal:$modal,editing:$editing)
                    case 1: Recheck(job:job,modal:$modal,editing:$editing)
                    default: Handover(job:job,modal:$modal)
                    }
                }.id(job.id).frame(maxWidth:.infinity,maxHeight:.infinity)
                Divider()
                HStack(spacing:0) {
                    ForEach(0..<3,id:\.self) { i in
                        let key = ["walk","recheck","handover"][i]
                        Button { tab = i } label: {
                            VStack(spacing:3) {
                                Image(systemName:["list.bullet.rectangle.fill","rectangle.split.2x1.fill","doc.text.fill"][i]).font(.title3)
                                Text(t(key)).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                                    .foregroundStyle(tab == i ? Color.activeTab : .slate)
                            }.foregroundStyle(tab == i ? Color.signal : .slate).frame(maxWidth:.infinity,minHeight:54)
                                .contentShape(Rectangle())
                        }.accessibilityIdentifier(key)
                    }
                }.background(Color.surface)
            } else if store.blocked {
                ContentUnavailableView(t("failed"),systemImage:"externaldrive.badge.exclamationmark")
            } else {
                VStack(spacing:20) {
                    Image("Badge").resizable().frame(width:94,height:94).clipShape(RoundedRectangle(cornerRadius:22))
                    Button(t("newJob")) { modal = .jobs }.buttonStyle(.borderedProminent)
                    Button(t("settings")) { modal = .settings }
                }.padding(24)
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity).foregroundStyle(Color.ink).background(Color.concrete)
        .tint(.steel)
        .fullScreenCover(item:$modal) { screen in
            switch screen {
            case .settings: SettingsView()
            case .jobs: Jobs(tab:$tab,editing:$editing)
            case .card: if let job = store.job { CardView(job:job) }
            case .pro: Plans(scheme:scheme)
            }
        }
        .sheet(item:$editing) { issue in
            if let job = store.job { Editor(job:job,item:issue) }
        }
        .diskNotice(store,t,active:modal == nil && editing == nil)
        .onChange(of:store.failure != nil) { _,failed in if failed { failedAt = Date() } }
        .onReceive(Self.timer) { now in
            guard store.data.reviewDue, phase == .active, store.failure == nil, modal == nil, editing == nil,
                  !prompt, !feedback, now.timeIntervalSince(failedAt ?? .distantPast) > 60,
                  now.timeIntervalSince(started) >= 300,
                  now.timeIntervalSince(store.data.lastPrompt ?? .distantPast) >= 30*86400,
                  UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.keyWindow?.rootViewController?.presentedViewController == nil else { return }
            if store.run({ try store.change { $0.reviewDue = false; $0.lastPrompt = now } }) { prompt = true }
        }
        .alert(t("enjoy"),isPresented:$prompt) {
            Button(t("yes")) { review() }
            Button(t("better")) { feedback = true }
            Button(t("later"),role:.cancel) {}
        }
        .sheet(isPresented:$feedback) { Feedback() }
    }
}

struct Feedback: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var prefs: Preferences
    @State var text = ""
    var body: some View {
        NavigationStack {
            Form {
                TextField(prefs.t("feedback"),text:$text,axis:.vertical).lineLimit(5...10)
                ShareLink(item:"RecheckLog · "+text) { Label(prefs.t("share"),systemImage:"square.and.arrow.up") }
                    .disabled(text.isEmpty)
            }.navigationTitle(prefs.t("feedback"))
                .toolbar { Button(prefs.t("done")) { dismiss() } }
        }
    }
}
