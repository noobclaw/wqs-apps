import SwiftUI
import PhotosUI

#if DEBUG
private var testTheme: ColorScheme? {
    switch ProcessInfo.processInfo.environment["SR_THEME"] {
    case "dark": return .dark
    case "light": return .light
    default: return nil
    }
}
#endif

@main
struct SeamRollApp: App {
    @StateObject private var studio = Studio()
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup {
            Bench().environmentObject(studio).environmentObject(store)
                .environment(\.locale,Locale(identifier:studio.lang))
                .fontDesign(.rounded).tint(laser)
                #if DEBUG
                .preferredColorScheme(testTheme)
                #endif
        }
    }
}

struct FrameImage: View {
    let frame: Frame
    let side: Int
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage:image).resizable() }
            else { Color.secondary.opacity(0.1) }
        }
        .onDisappear { image = nil }
        .task(id:frame) {
            let result = await Task.detached {
                guard var raster = try? Raster(Disk.url(frame),maxSide:side) else { return UIImage?.none }
                raster.mosaic(frame.bars)
                return try? UIImage(cgImage:raster.image())
            }.value
            if !Task.isCancelled { image = result }
        }
    }
}

struct Bench: View {
    @EnvironmentObject var s: Studio
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) var phase
    @Environment(\.colorScheme) var scheme
    @Environment(\.openURL) var open
    @State private var photos = [PhotosPickerItem]()
    @State private var picker = false
    @State private var files = false
    @State private var expanded = true
    @State private var preset: String?
    var body: some View {
        VStack(spacing:0) {
            header
            if let i = s.seam { Loupe(i:i) }
            else {
                stage
                dock
            }
        }
        .background(scheme == .dark ? Color(red:17/255,green:19/255,blue:23/255) : Color(red:241/255,green:243/255,blue:246/255))
        .disabled(s.busy)
        .overlay { if s.busy { ProgressView().padding(24).background(.regularMaterial,in:Circle()) } }
        .sheet(item:$s.panel,onDismiss:s.dismissed) { item in
            Panels(panel:item).fontDesign(.rounded).tint(laser)
                #if DEBUG
                .preferredColorScheme(testTheme)
                #endif
        }
        .photosPicker(isPresented:$picker,selection:$photos,maxSelectionCount:nil,selectionBehavior:.ordered,matching:.images,preferredItemEncoding:.current)
        .onChange(of:photos) { _, items in
            if !items.isEmpty { s.importing(items,[]); photos = [] }
        }
        .fileImporter(isPresented:$files,allowedContentTypes:[.image],allowsMultipleSelection:true) { result in
            switch result {
            case .success(let urls): s.importing([],urls)
            case .failure: s.alert = "importError"
            }
        }
        .onChange(of:phase) { _, value in
            s.active(value == .active)
            if value == .active { Task { await store.refresh() } }
        }
        .alert(s.t(s.alert ?? "failure"),isPresented:Binding(get:{s.alert != nil},set:{if !$0 { s.alert = nil }})) {
            if s.alert == "denied" {
                Button(s.t("open")) { open(URL(string:UIApplication.openSettingsURLString)!) }
            }
            if s.alert == "replace", let preset {
                Button(s.t("replaceAction"),role:.destructive) { s.demo(preset) }
            }
            Button(s.t("close"),role:.cancel) {}
        }
    }
    var header: some View {
        HStack {
            Menu {
                Button(s.t("photos"),systemImage:"photo.stack") { picker = true }
                Button(s.t("files"),systemImage:"folder") { files = true }
                Section(s.t("demos")) {
                    ForEach(["chat","log","wide"],id:\.self) { name in
                        Button(s.t(name)) {
                            if s.roll.frames.isEmpty || s.roll.isSample { s.demo(name) }
                            else { preset = name; s.alert = "replace" }
                        }
                    }
                }
            } label: {
                Label(s.t("add"),systemImage:"plus").padding(.horizontal,12).frame(minHeight:42)
                    .background(Color(uiColor:.secondarySystemGroupedBackground),in:Capsule())
            }.foregroundStyle(.primary).accessibilityIdentifier("add")
            Spacer(minLength:0)
            Button {
                var next = s.roll
                next.horizontal.toggle()
                s.update(next,select:s.selected)
            } label: {
                VStack(spacing:1) {
                    HStack(spacing:4) {
                        Text(s.t(s.roll.horizontal ? "horizontal" : "vertical"))
                        Image(systemName:s.roll.horizontal ? "arrow.left.and.right" : "arrow.up.and.down")
                            .font(.caption.weight(.semibold)).accessibilityHidden(true)
                    }
                    Text(s.count).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }.foregroundStyle(.primary).accessibilityIdentifier("direction")
            Spacer(minLength:0)
            Button(s.t("export")) { s.panel = .export }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                .disabled(s.roll.frames.isEmpty).accessibilityIdentifier("export")
        }
        .font(.subheadline.bold()).minimumScaleFactor(0.65).padding(12)
        .disabled(s.seam != nil)
    }
    var stage: some View {
        GeometryReader { geo in
            let wide = s.roll.horizontal
            let pieces = s.roll.layout
            let available = max(1,(wide ? geo.size.height : geo.size.width)-56)
            let axis = wide ? geo.size.width : geo.size.height
            let ratio = CGFloat(max(1,s.roll.cross))/CGFloat(max(1,pieces.first?.length ?? 1))
            let cross = pieces.count > 1 ? min(available,max(available*0.65,axis*0.82*ratio)) : available
            let scale = cross/CGFloat(max(1,s.roll.cross))
            ZStack {
                Canvas { ctx,size in
                    for i in stride(from:0,to:Int(wide ? size.width : size.height),by:8) {
                        let v = CGFloat(i), len: CGFloat = i%40 == 0 ? 12 : 6
                        for end in [false,true] {
                            let side = end ? (wide ? size.height : size.width)-14 : 14-len
                            let rect = wide ? CGRect(x:v,y:side,width:1,height:len) : CGRect(x:side,y:v,width:len,height:1)
                            ctx.fill(Path(rect),with:.color(.secondary.opacity(0.4)))
                        }
                    }
                }
                if pieces.isEmpty {
                    ContentUnavailableView(s.t("empty"),systemImage:"photo.stack",description:Text(s.t("hint")))
                } else {
                    ScrollView(wide ? .horizontal : .vertical) {
                        if wide {
                            LazyHStack(spacing:0) { tiles(pieces,scale,cross) }.padding(.horizontal,24)
                        } else {
                            LazyVStack(spacing:0) { tiles(pieces,scale,cross) }.padding(.vertical,24)
                        }
                    }
                    .id(s.roll.frames.map(\.id).joined()+String(wide))
                }
            }
        }
    }
    func tiles(_ pieces: [Layout],_ scale: CGFloat,_ cross: CGFloat) -> some View {
        ForEach(Array(pieces.enumerated()),id:\.element.frame.id) { i,p in
            let wide = s.roll.horizontal
            let width = wide ? CGFloat(p.length)*scale : cross
            let height = wide ? cross : CGFloat(p.length)*scale
            let shift = -CGFloat(p.start)*scale
            FrameImage(frame:p.frame,side:1440)
                .frame(width:CGFloat(p.frame.width)*scale,height:CGFloat(p.frame.height)*scale)
                .offset(x:wide ? shift : 0,y:wide ? 0 : shift)
                .frame(width:width,height:height,alignment:.topLeading).clipped()
                .background(.white).contentShape(Rectangle())
                .overlay(alignment:wide ? .leading : .top) {
                    if i > 0 { junction(i-1,wide) }
                }
                .zIndex(Double(i))
        }
    }
    func junction(_ i: Int,_ wide: Bool) -> some View {
        let joint = s.roll[i]
        let mode = joint.auto ? s.t("auto")+" ✓" : s.t("manual")+" ✎"
        let label = "\(s.t("seam")) \(i+1)–\(i+2) · \(mode) \(joint.overlap) px"
        return Rectangle().fill(laser).frame(width:wide ? 2 : nil,height:wide ? nil : 2)
            .overlay {
            Button { s.seam = i } label: {
                Label(label,systemImage:"plus.magnifyingglass")
                    .font(.caption.bold().monospacedDigit()).fixedSize().padding(9)
                    .background(joint.auto ? Color(red:0.1,green:0.13,blue:0.18) : laser,in:Capsule())
                    .overlay(Capsule().stroke(laser,lineWidth:2)).foregroundStyle(.white)
            }.accessibilityIdentifier("seam\(i)")
        }

    }
    var dock: some View {
        VStack(spacing:6) {
            Capsule().fill(.secondary.opacity(0.35)).frame(width:44,height:4)
            HStack(spacing:4) {
                Button { expanded.toggle() } label: {
                    Label("\(s.roll.width) × \(s.roll.height)",systemImage:expanded ? "chevron.down" : "chevron.up")
                        .font(.caption.monospacedDigit())
                }
                Spacer()
                ForEach(["left","right","reverse","remove"],id:\.self) { key in
                    let icon = ["left":"arrow.left","right":"arrow.right","reverse":"arrow.up.arrow.down","remove":"xmark"][key]!
                    Button { s.rearrange(key) } label: { Image(systemName:icon).frame(width:38,height:38) }
                        .accessibilityLabel(s.t(key)).accessibilityIdentifier(key)
                        .disabled(s.roll.frames.isEmpty || (key == "left" && s.selected == 0) || (key == "right" && s.selected+1 >= s.roll.frames.count))
                }
            }
            if expanded {
                ScrollView(.horizontal,showsIndicators:false) {
                    LazyHStack(spacing:10) {
                        ForEach(Array(s.roll.frames.enumerated()),id:\.element.id) { i,f in
                            Button { s.selected = i } label: {
                                FrameImage(frame:f,side:240).frame(width:68,height:84).clipShape(.rect(cornerRadius:9))
                                    .overlay(alignment:.topLeading) {
                                        Text(String(format:"%02d",i+1)).font(.caption.monospaced().bold())
                                            .padding(4).background(.black.opacity(0.82),in:Capsule()).foregroundStyle(.white)
                                    }
                                    .overlay(RoundedRectangle(cornerRadius:9).stroke(i == s.selected ? laser : .secondary.opacity(0.4),lineWidth:2))
                            }.accessibilityIdentifier("frame\(i)")
                        }
                    }.padding(2)
                }.frame(height:90)
            }
            Divider()
            HStack(alignment:.top) {
                tool("strip","crop",active:s.roll.strip) { s.strip(!s.roll.strip) }
                tool("blur","circle.grid.3x3.fill",active:s.roll.frames.contains { !$0.bars.isEmpty }) { s.panel = .blur }.disabled(s.roll.frames.isEmpty)
                tool("card","square.and.arrow.up") { s.panel = .card }.disabled(s.roll.frames.isEmpty)
                tool("settings","gearshape") { s.panel = .settings }
            }
        }
        .foregroundStyle(.primary).padding(12)
        .background(Color(uiColor:.secondarySystemGroupedBackground),in:UnevenRoundedRectangle(topLeadingRadius:24,topTrailingRadius:24))
        .shadow(color:.black.opacity(0.06),radius:6)
    }
    func tool(_ key: String,_ icon: String,active: Bool = false,_ action: @escaping ()->Void) -> some View {
        Button(action:action) {
            VStack {
                Image(systemName:icon).font(.title3)
                Text(s.t(key)).font(.caption2.bold()).minimumScaleFactor(0.72)
            }.frame(maxWidth:.infinity,minHeight:46)
        }.foregroundStyle(active ? laser : .primary).accessibilityIdentifier(key)
    }
}

struct Loupe: View {
    @EnvironmentObject var s: Studio
    let i: Int
    @State private var pair: [Raster] = []
    @State private var diff = true
    @State private var result: UIImage?
    var body: some View {
        let seam = s.roll[i]
        let wide = s.roll.horizontal
        ScrollView {
            VStack(spacing:12) {
                HStack {
                    Text("\(s.t("seam"))  \(i+1) / \(i+2)    2×").monospaced()
                    Spacer()
                    Button(s.t("done")) { s.seam = nil }.accessibilityIdentifier("done")
                }
                Picker("",selection:$diff) {
                    Text(s.t("normal")).tag(false)
                    Text(s.t("difference")).tag(true)
                }.pickerStyle(.segmented)
                Color.black
                    .frame(minWidth:0,maxWidth:.infinity).frame(height:190)
                    .overlay {
                        // Keep the 2× image out of the card's width calculation.
                        if let result {
                            Image(uiImage:result).resizable().interpolation(.none).scaledToFit()
                                .frame(width:result.size.width*2,height:result.size.height*2)
                        } else { ProgressView() }
                    }
                    .overlay {
                        Rectangle().fill(laser).frame(width:wide ? 1 : nil,height:wide ? nil : 1)
                    }
                    .clipShape(.rect(cornerRadius:28))
                    .overlay(RoundedRectangle(cornerRadius:28).stroke(.gray,lineWidth:2))
                control("overlap",\.overlap,s.roll.frames[i+1].length(wide)-1)
                HStack {
                    ForEach([-10,-1,1,10],id:\.self) { n in
                        Button(String(format:"%+d",n)) { s.edit(i,\.overlap,seam.overlap+n) }
                            .buttonStyle(.bordered).accessibilityIdentifier("nudge\(n)")
                    }
                    Text("px")
                }.monospacedDigit()
                control(wide ? "leading" : "top",\.top,s.roll.frames[i+1].length(wide)/2)
                control(wide ? "trailing" : "bottom",\.bottom,s.roll.frames[i].length(wide)/2)
                Button(s.t("rematch")) {
                    var next = s.roll
                    let key = next.key(i)
                    next.seams.removeValue(forKey:key)
                    s.update(next,select:i)
                }.buttonStyle(.borderedProminent)
            }
            .padding().frame(minWidth:0,maxWidth:.infinity)
            .background(Color(red:0.10,green:0.12,blue:0.16),in:RoundedRectangle(cornerRadius:24))
        }
        .frame(minWidth:0,maxWidth:.infinity)
        .padding(.horizontal,16).environment(\.colorScheme,.dark)
        .task {
            let frames = [s.roll.frames[i],s.roll.frames[i+1]]
            do { pair = try await Task.detached { try frames.map(Disk.load) }.value }
            catch { s.seam = nil; s.alert = "failure" }
        }
        .task(id:"\(seam)-\(diff)-\(pair.count)") {
            guard pair.count == 2 else { return }
            let inputs = pair, mode = diff
            let output = await Task.detached { try? Raster.ghost(inputs[0],inputs[1],seam,wide,mode).image() }.value
            if !Task.isCancelled, let output { result = UIImage(cgImage:output) }
        }
    }
    func control(_ key: String,_ field: WritableKeyPath<Seam,Int>,_ limit: Int) -> some View {
        VStack(spacing:0) {
            HStack {
                Text(s.t(key))
                Spacer()
                Text("\(s.roll[i][keyPath:field]) px").monospaced().monospacedDigit().foregroundStyle(laser)
                    .accessibilityIdentifier(key)
            }
            Slider(value:Binding(get:{Double(s.roll[i][keyPath:field])},set:{s.edit(i,field,Int($0))}),in:0...Double(max(1,limit)),step:1)
        }
    }
}
