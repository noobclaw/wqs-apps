import SwiftUI
import StoreKit

@main struct LotMatteApp: App {
    @StateObject private var model = Workbench()
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup {
            StudioView(m:model, store:store)
                #if DEBUG
                .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-studioTest") ? (ProcessInfo.processInfo.arguments.contains("-dark") ? .dark : .light) : nil)
                #endif
                .task { await model.launch() }
                .task { await store.start() }
        }
    }
}

extension Color {
    init(hex: Int) {
        self.init(red:Double(hex>>16)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255)
    }
}
struct Palette {
    let dark: Bool
    var canvas: Color { Color(hex:dark ? 0x131615 : 0xF4F4F0) }
    var surface: Color { Color(hex:dark ? 0x1C211F : 0xFFFFFF) }
    var subtle: Color { Color(hex:dark ? 0x262D2A : 0xE9EAE3) }
    var ink: Color { Color(hex:dark ? 0xF1F4F2 : 0x141816) }
    var muted: Color { Color(hex:dark ? 0x9EAAA4 : 0x525C57) }
    var accent: Color { Color(hex:dark ? 0x3AD18F : 0x127A4E) }
    var line: Color { Color(hex:dark ? 0x313A36 : 0xD7DBD5) }
    var onAccent: Color { dark ? Color(hex:0x131615) : .white }
}

struct Backdrop: View {
    let index: Int
    var body: some View {
        Canvas { c,size in
            let base = [0xF8F9F7,0xFFFFFF,0x111315,0xE7DDCC][index]
            c.fill(Path(CGRect(origin:.zero,size:size)),with:.color(Color(hex:base)))
            if index == 0 {
                for y in 0...Int(size.height/12) {
                    for x in stride(from:y%2,to:Int(size.width/12)+1,by:2) {
                        c.fill(Path(CGRect(x:x*12,y:y*12,width:12,height:12)),with:.color(Color(hex:0xE7EAE6)))
                    }
                }
            }
        }.clipped()
    }
}

struct StackFit<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ViewThatFits(in:.horizontal) {
            HStack(spacing:8) { content() }.fixedSize(horizontal:true,vertical:true)
            VStack(spacing:6) { content() }
        }
    }
}

struct MatteCoverageStrip: View {
    var job: Job
    let p: Palette
    let m: Workbench
    var body: some View {
        VStack(spacing:6) {
            StackFit {
                Text(String(format:"%.1f%%",job.coverage*100)+" "+m.t("subject")).foregroundStyle(p.accent)
                Text("\(job.width)×\(job.height)")
                if job.recipe.halo { Label(m.t("active"), systemImage:"checkmark.seal.fill").foregroundStyle(p.accent) }
            }.font(.caption.weight(.semibold)).monospacedDigit()
            GeometryReader { geo in
                ZStack(alignment:.leading) {
                    Backdrop(index:0)
                    p.accent.frame(width:geo.size.width * min(1,job.coverage)).overlay(alignment:.trailing) { p.ink.frame(width:2) }
                }
            }.frame(height:9).clipShape(Capsule())
        }.padding(.horizontal,14).padding(.bottom,14)
    }
}

struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .animation(reduced ? nil : .timingCurve(0.23,1,0.32,1,duration:0.12),value:configuration.isPressed)
    }
}

@MainActor final class PreviewCache {
    private let images = NSCache<NSString,UIImage>()
    init() { images.totalCostLimit = 12*1024*1024 }
    func invalidate(_ id: String) {
        for suffix in [".png","-thumb.png"] { images.removeObject(forKey:(id+suffix) as NSString) }
    }
    func image(_ file: URL) async -> UIImage? {
        let key = file.lastPathComponent as NSString
        if let cached = images.object(forKey:key) { return cached }
        let decoded = await Task.detached(priority:.userInitiated) {
            UIImage(contentsOfFile:file.path)?.preparingForDisplay()
        }.value
        guard !Task.isCancelled, let decoded else { return nil }
        images.setObject(decoded,forKey:key,cost:Int(decoded.size.width*decoded.size.height)*4)
        return decoded
    }
}

private struct CachedPreview: View {
    let file: URL
    let cache: PreviewCache
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image { Image(uiImage:image).resizable().scaledToFit() }
            else { Color.clear }
        }.task(id:file) {
            image = nil
            let next = await cache.image(file)
            if !Task.isCancelled { image = next }
        }
    }
}

struct StudioView: View {
    @ObservedObject var m: Workbench
    @ObservedObject var store: Store
    @Environment(\.colorScheme) var scheme
    @Environment(\.dynamicTypeSize) var type
    @Environment(\.requestReview) var requestReview
    @Environment(\.openURL) var openURL
    @State var zoomed = false
    @State var focus = UnitPoint(x:0.78,y:0.30)
    @State var size = 24.0
    @State var keep = true
    @State var edits = Recipe()
    @State var undo: [Recipe] = []
    @State var line = [CGPoint]()
    @State var preview: CGImage?
    @State var proof: UIImage?
    @State var proofExport: Task<Void,Never>?
    var p: Palette { Palette(dark:scheme == .dark) }
    var wide: Bool { type > .large || !["en","zh-Hant","zh-Hans","ja"].contains(m.language) }
    var t: (String)->String { m.t }

    var body: some View {
        ScrollView {
            VStack(spacing:12) {
                switch m.page {
                case .home: home
                case .settings: settings
                case .share: header("card"); card
                case .paywall: paywall
                case .refine: refine
                case .output: output
                }
                if m.busy {
                    ProgressView(value:Double(m.progress),total:Double(max(1,m.state.jobs.count)))
                    Text("\(m.progress) / \(m.state.jobs.count)").monospacedDigit()
                }
            }.padding(.horizontal,16).padding(.bottom,18).disabled(m.busy)
        }
        .scrollDisabled(m.page == .refine && !line.isEmpty)
        .onDisappear { line = [] }
        .scrollDismissesKeyboard(.interactively)
        .background(p.canvas.ignoresSafeArea()).foregroundStyle(p.ink).tint(p.accent)
        .font(.body.weight(.medium)).buttonStyle(Press())
        .id(m.page)
        .sheet(isPresented:$m.picker) { ImportPicker(owner:m) }
        .sheet(isPresented:Binding(get:{m.sharing != nil},set:{if !$0 { m.sharing = nil }}),onDismiss:{ m.finishSharing() }) {
            if let url = m.sharing { ShareSheet(file:url) }
        }
        .onChange(of:store.pro) { _,owned in if owned && m.page == .paywall { m.page = .home } }
        .onChange(of:store.message) { _,value in if let value { m.alert = value; store.message = nil } }
        .alert(t(m.alert ?? "done"),isPresented:Binding(get:{m.alert != nil},set:{ if !$0 { m.alert = nil } }),presenting:m.alert) { key in
            if key == "photos_denied" {
                Button(t("open_settings")) {
                    if let url = URL(string:UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            if key == "review_request" { Button(t("rate")) { requestReview() } }
            Button(t("close_action"),role:.cancel) {
                if key == "saved" { Task { try? await Task.sleep(for:.milliseconds(450)); m.considerReview() } }
            }
        }
    }

    func icon(_ key: String, _ symbol: String, action: @escaping ()->Void) -> some View {
        Button(action:action) { Image(systemName:symbol).frame(width:44,height:44) }
            .accessibilityLabel(t(key)).accessibilityIdentifier(key)
    }
    func action(_ key: String, _ primary: Bool = false, _ symbol: String? = nil, run: @escaping ()->Void) -> some View {
        Button(action:run) {
            HStack(spacing:6) {
                if let symbol { Image(systemName:symbol) }
                Text(t(key)).fixedSize(horizontal:false,vertical:true)
            }.font(.subheadline.bold()).padding(.horizontal,8).padding(.vertical,10)
                .frame(maxWidth:.infinity,minHeight:52)
                .foregroundStyle(primary ? p.onAccent:p.accent)
                .background(primary ? p.accent:p.surface,in:RoundedRectangle(cornerRadius:14))
        }.accessibilityIdentifier(key)
    }
    func header(_ title: String) -> some View {
        HStack {
            icon("back","chevron.left") { m.page = .home }
            Spacer()
            Text(t(title)).font(.headline)
            Spacer()
            if title == "refine" {
                Button(t("done")) { m.apply(edits,all:false) }.foregroundStyle(p.accent).frame(minHeight:44)
            } else { Color.clear.frame(width:44,height:1) }
        }
    }
    func backdropKeys(compact: Bool) -> some View {
        let labels = ["alpha","white","dark","warm"]
        return LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:compact || !wide ? 4 : (type.isAccessibilitySize ? 1:2)),spacing:4) {
            ForEach(labels.indices,id:\.self) { i in
                Button { m.inspecting = i } label: {
                    HStack(spacing:3) {
                        Backdrop(index:i).frame(width:compact ? 23:14,height:compact ? 23:14).clipShape(Circle())
                            .overlay(Circle().stroke(p.muted.opacity(0.5)))
                        if !compact { Text(t(labels[i])).font(.footnote.weight(.semibold)) }
                    }.padding(.vertical,8).frame(maxWidth:.infinity)
                        .foregroundStyle(m.inspecting == i ? p.onAccent:p.muted)
                        .background(m.inspecting == i ? p.accent:p.subtle,in:Capsule()).frame(minHeight:44)
                }.accessibilityLabel(t(labels[i])).accessibilityIdentifier(labels[i])
            }
        }.padding(.horizontal,8)
    }
    func refineJob(_ job: Job) {
        m.selected = job.id
        guard job.stage == .ready else { return }
        zoomed = false
        focus = UnitPoint(x:0.78,y:0.30)
        edits = job.recipe
        undo = []
        line = []
        preview = nil
        m.page = .refine
    }

    @ViewBuilder var home: some View {
        HStack(spacing:2) {
            Text("LotMatte").font(.custom("Sora-SemiBold",size:28,relativeTo:.title)).minimumScaleFactor(0.62).lineLimit(1)
            Spacer()
            icon("share","square.and.arrow.up") { m.page = .share }.disabled(m.job?.stage != .ready)
            icon("settings","gearshape") { m.page = .settings }
        }.padding(.top,4)
        VStack(spacing:4) {
            ZStack {
                Backdrop(index:m.inspecting)
                if let job = m.job, job.stage == .ready, let url = m.studio?.url(job.id+".png") {
                    CachedPreview(file:url,cache:m.previews).id(job.id)
                } else if m.busy { ProgressView() }
                else { Image(systemName:"photo.stack").font(.largeTitle).foregroundStyle(p.accent) }
            }.frame(height:300).overlay(alignment:.topTrailing) {
                if let job = m.job,job.stage == .ready {
                    icon("refine","arrow.up.left.and.arrow.down.right") { refineJob(job) }.background(p.surface,in:Circle()).padding(10)
                }
            }
            backdropKeys(compact:false)
            Divider().padding(.horizontal)
            if let job = m.job, job.stage == .ready { MatteCoverageStrip(job:job,p:p,m:m) }
            if m.busy { ProgressView(value:Double(m.progress),total:Double(max(1,m.state.jobs.count))).padding(10) }
        }.background(p.surface).clipShape(RoundedRectangle(cornerRadius:24))
            .overlay(RoundedRectangle(cornerRadius:24).stroke(p.line))
        HStack {
            Text(t("batch")).bold()
            Spacer()
            Text("\(m.ready.count) / \(m.state.jobs.count) " + t("ready")).font(.footnote).foregroundStyle(p.muted)
                .accessibilityIdentifier(m.ready.count == 3 && !m.busy ? "samplesReady":"count")
        }
        ScrollView(.horizontal,showsIndicators:false) {
            LazyHStack(spacing:10) {
                ForEach(m.state.jobs) { job in
                    Button { refineJob(job) } label: {
                        ZStack(alignment:.topTrailing) {
                            RoundedRectangle(cornerRadius:14).fill(Color.white)
                            if job.stage == .ready, let url = m.studio?.url(job.id+"-thumb.png") {
                                CachedPreview(file:url,cache:m.previews)
                            }
                            Image(systemName:job.stage == .ready ? "checkmark.circle.fill" : (job.stage == .failed ? "exclamationmark.triangle.fill":"clock"))
                                .font(.footnote).foregroundStyle(job.stage == .failed ? Color.red:p.accent).background(Color.white,in:Circle()).padding(4)
                        }.frame(width:80,height:78)
                            .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(m.selected == job.id ? p.accent:.clear,lineWidth:2))
                    }.accessibilityLabel(job.name)
                }
                icon("add","plus") { m.picker = true }.frame(width:70,height:78).background(p.subtle,in:RoundedRectangle(cornerRadius:14))
            }
        }
        options
        let layout = wide ? AnyLayout(VStackLayout(spacing:8)) : AnyLayout(HStackLayout(spacing:10))
        layout {
            action("add",false,"plus") { m.picker = true }
            action("export_batch",true,"square.and.arrow.up") { m.page = .output }
        }
        if m.state.jobs.contains(where:{$0.stage == .failed}) { action("retry") { m.reprocess(failedOnly:true) } }
        action("process") { m.reprocess() }
    }

    var options: some View {
        let f = m.state.format
        let labels = [["1:1","4:5",t("original")],["70%","80%","88%"],[t("transparent"),t("pure")+" PNG",t("pure")+" JPEG"]]
        let values = [labels[0][f.ratio],"\(f.fill)%",["PNG",t("white")+" PNG","JPEG"][f.kind]]
        let layout = type > .large || f.kind == 1 || f.ratio == 2 ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            ForEach(0..<3,id:\.self) { i in
                Menu {
                    ForEach(0..<3,id:\.self) { j in
                        Button(labels[i][j]) {
                            if i == 0 { m.state.format.ratio = j }
                            if i == 1 { m.state.format.fill = [70,80,88][j] }
                            if i == 2 {
                                m.state.format.kind = j
                                m.inspecting = j == 0 ? 0:1
                                m.persist()
                                return
                            }
                            m.reprocess()
                        }
                    }
                } label: {
                    HStack(spacing:5) {
                        Image(systemName:["aspectratio","magnifyingglass","square.stack"][i]).foregroundStyle(p.muted)
                        Text(values[i]).font(.subheadline.bold())
                        Image(systemName:"chevron.down").font(.caption2)
                    }.frame(maxWidth:.infinity,minHeight:52)
                }
            }
        }.background(p.surface,in:RoundedRectangle(cornerRadius:14))
    }
    @ViewBuilder var output: some View {
        header("export_batch")
        options
        TextField(t("prefix"),text:$m.state.format.prefix).textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding().background(p.surface,in:RoundedRectangle(cornerRadius:14)).onChange(of:m.state.format.prefix) { _,_ in m.persist() }
        Text(m.state.format.name(1)).font(.footnote.monospaced())
        if !store.pro { Text(t("trial")+" · \(max(0,5-m.state.counted.count))") }
        Group {
            action("naming",true,"archivebox") { Task { await m.export(.zip,pro:store.pro) } }
            action("save_all") { Task { await m.export(.photos,pro:store.pro) } }
            action("save_one") { Task { await m.export(.one,pro:store.pro) } }.disabled(m.job?.stage != .ready)
        }.disabled(m.ready.isEmpty)
        if m.job != nil { action("remove_item") { m.remove() } }
    }
}
