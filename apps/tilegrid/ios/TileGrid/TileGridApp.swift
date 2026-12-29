import SwiftUI
import StoreKit
import SafariServices
import UniformTypeIdentifiers

@main struct TileGridApp: App {
    @StateObject private var studio=Studio()
    @StateObject private var store=Store()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            Root().environmentObject(studio).environmentObject(store)
                .environment(\.locale,Locale(identifier:studio.book.lang))
                #if DEBUG
                .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-dark-test") ? .dark : nil)
                .modifier(TestScale())
                #endif
                .tint(Color(uiColor:Drawing.blue))
                .onChange(of:phase) { _,value in
                    studio.active(value == .active)
                    if value == .active { Task { await store.refresh() } }
                }
        }
    }
}
struct Safari: UIViewControllerRepresentable {
    let address:String
    func makeUIViewController(context:Context)->SFSafariViewController {
        SFSafariViewController(url:URL(string:address)!)
    }
    func updateUIViewController(_ view:SFSafariViewController,context:Context) {}
}
struct Activity: UIViewControllerRepresentable {
    var item:Any
    var done:(Bool)->Void = { _ in }
    func makeUIViewController(context:Context)->UIActivityViewController {
        let vc=UIActivityViewController(activityItems:[item],applicationActivities:nil)
        vc.completionWithItemsHandler={ _,ok,_,_ in done(ok) }
        return vc
    }
    func updateUIViewController(_ view:UIActivityViewController,context:Context) {}
}
struct Root: View {
    @EnvironmentObject var s:Studio
    @Environment(\.requestReview) var review
    @Environment(\.openURL) var openURL
    var body: some View {
        let t=s.words
        TabView(selection:$s.tab) {
            Planner().tabItem { Label(t("layout"),systemImage:"square.split.2x2") }.tag(0)
            Materials().tabItem { Label(t("materials"),systemImage:"square.3.layers.3d") }.tag(1)
            Projects().tabItem { Label(t("projects"),systemImage:"folder") }.tag(2)
        }
        .sheet(item:$s.panel) { panel in
            Group {
                switch panel {
                case .dimensions: Dimensions().presentationDetents([.fraction(0.68),.large])
                case .unlock: Paywall()
                case .share: Share()
                case .privacy: Safari(address:"https://bigpump.cc/privacy/")
                case .terms: Safari(address:"https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")
                default:
                    NavigationStack {
                        List { panelList(panel) }.navigationTitle(t(panel.rawValue))
                            .toolbar { Button(t("done")) { s.panel=nil }.accessibilityIdentifier("dismiss") }
                    }
                }
            }.alert(t(s.alert),isPresented:Binding(get:{!s.alert.isEmpty && s.alert != "rate"},set:{_ in s.alert=""})) {
                Button(t("done")) { s.alert="" }
            }
        }
        .sheet(isPresented:Binding(get:{s.file != nil},set:{_ in s.file=nil})) {
            if let file=s.file {
                Activity(item:file) { ok in
                    if ok && file.pathExtension=="pdf" { s.milestone() }
                }
            }
        }
        .alert(t(s.alert),isPresented:Binding(get:{!s.alert.isEmpty && s.panel==nil},set:{_ in s.alert=""})) {
            if s.alert=="rate" {
                Button(t("rate")) { review() }
                Button(t("feedback")) { openURL(URL(string:"mailto:lineascription@gmail.com")!) }
            }
            Button(t("done"),role:.cancel) {}
        }
    }
    @ViewBuilder func panelList(_ panel:Panel)->some View {
        switch panel {
        case .language:
            ForEach(languages.indices,id:\.self) { n in
                Button(languageNames[n]) {
                    var b=s.book; b.lang=languages[n]; s.save(b); s.panel = .settings
                }.accessibilityIdentifier(languages[n])
            }
        case .units:
            ForEach(units.indices,id:\.self) { n in
                Button(s.words(units[n])) {
                    var b=s.book; b.unit=n; s.save(b); s.panel = .settings
                }
            }
        case .cutlist:
            if let plan=s.plan {
                let cuts=plan.tiles.filter { !$0.whole }
                ForEach(cuts.indices,id:\.self) { i in
                    let part=cuts[i]
                    Text("C-\(i+1)   \(s.dim(part.w)) × \(s.dim(part.h))")
                        .monospaced().foregroundStyle(part.sliver ? Color.orange : .primary)
                }
            }
        default: SettingsRows()
        }
    }
}

struct MapView: View {
    let p:Plan
    let t:Words
    let unit:Int
    var margin=36.0,hero=false,origin=false
    @Environment(\.colorScheme) var scheme
    var body:some View {
        Canvas { context,size in
            context.withCGContext { c in
                UIGraphicsPushContext(c)
                Drawing.map(c,p,t,unit,size,margin:margin,dark:scheme == .dark && !hero,hero:hero,origin:origin)
                UIGraphicsPopContext()
            }
        }
    }
}
struct RoomMenu: View {
    @EnvironmentObject var s:Studio
    var body:some View {
        Menu {
            ForEach(s.book.rooms) { r in
                Button(s.words.title(r)) { var b=s.book; b.selected=r.id; s.save(b) }
            }
        } label:{
            HStack { Text(s.words.title(s.r)).bold().lineLimit(2); Image(systemName:"chevron.down").font(.caption) }
        }
    }
}
struct Planner: View {
    @EnvironmentObject var s:Studio
    @EnvironmentObject var store:Store
    @State private var zoom=1.0
    @State private var pan=CGSize.zero
    @GestureState private var pinch=1.0
    @GestureState private var translation=CGSize.zero
    @State private var moving=false
    @State private var dragSource:P?
    @State private var coarse=false
    @Environment(\.dynamicTypeSize) var type
    @Environment(\.colorScheme) private var scheme
    var t:Words { s.words }
    var body:some View {
        GeometryReader { g in
            ScrollView {
                VStack(spacing:8) {
                    HStack(spacing:16) {
                        RoomMenu().font(.title2).foregroundStyle(.primary)
                        Spacer()
                        Button { s.panel = .share } label:{ Image(systemName:"square.and.arrow.up") }.accessibilityIdentifier("share")
                        Button { s.panel = .settings } label:{ Image(systemName:"gearshape") }.accessibilityIdentifier("settings")
                    }.font(.title3).padding(.horizontal).frame(minHeight:46)
                    choices(shapes,s.r.shape)
                    canvas.frame(height:max(320,g.size.height-322))
                    choices(patterns,s.r.pattern)
                    pad
                }.padding(.bottom,6)
            }.scrollBounceBehavior(.basedOnSize)
        }.onChange(of:s.r.id) { reset() }
    }
    func choices(_ keys:[String],_ selected:Int)->some View {
        let isShape=keys==shapes
        return ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:3) {
                ForEach(keys.indices,id:\.self) { n in
                    Button { choose(n,isShape) } label:{
                        VStack(spacing:4) {
                            if !isShape { PatternIcon(n:n).frame(width:30,height:24) }
                            Text(t(keys[n])).font(.caption.weight(.semibold))
                        }.padding(.horizontal,8).frame(minHeight:isShape ? 40 : 58)
                        .foregroundStyle(n==selected ? Color.accentColor : Color.secondary)
                        .background(n==selected ? Color(uiColor:.systemBackground) : .clear,in:RoundedRectangle(cornerRadius:11))
                    }.accessibilityIdentifier(keys[n])
                }
                if isShape { Button("+ "+t("hole")) { addHole() }.font(.caption.bold()).padding(.horizontal,5) }
            }.padding(4)
        }.background(Color(uiColor:.secondarySystemBackground),in:RoundedRectangle(cornerRadius:15)).padding(.horizontal,10)
    }
    func choose(_ n:Int,_ shape:Bool) {
        if shape {
            s.edit(2) { r in
                if n==3 && r.shape != 3 { r.vertices=r.walls }
                r.shape=n; r.notchW=min(r.w/2,r.notchW); r.notchH=min(r.h/2,r.notchH)
            }
        } else if n>=3 && !store.pro { s.panel = .unlock }
        else if s.r.isSample {
            s.edit(0) { r in r.pattern=n; if !store.pro { r.holes=[] } }
        } else { s.change { $0.pattern=n } }
    }
    func addHole() {
        if !store.pro { s.panel = .unlock; return }
        s.edit(2) { r in r.holes.append(Hole(name:t("hole"),x:0,y:0,w:r.w/4,h:r.h/4)) }
    }
    func reset() { zoom=1; pan = .zero }
    var canvas:some View {
        GeometryReader { g in
            ZStack {
                if let p=s.plan {
                    MapView(p:p,t:t,unit:s.unit,origin:true)
                        .scaleEffect(zoom*pinch)
                        .offset(x:pan.width+translation.width,y:pan.height+translation.height)
                        .contentShape(Rectangle())
                        .gesture(drag(g.size))
                        .simultaneousGesture(MagnifyGesture().updating($pinch) { v,state,_ in state=v.magnification }
                            .onEnded { zoom=min(8,max(1,zoom*$0.magnification)) })
                        .onTapGesture(count:2) { reset() }
                    VStack {
                        HStack {
                            Button { moving.toggle() } label:{
                                Image(systemName:moving ? "move.3d" : "hand.draw").padding(9).background(.regularMaterial,in:Circle())
                            }.accessibilityLabel(t("origin"))
                            Spacer()
                            let clear=p.slivers==0
                            Text("\(clear ? "✓" : "⚠") \(p.slivers) \(t("slivers"))").font(.caption.bold()).monospacedDigit()
                                .padding(8).background((clear ? Color.green : .orange).opacity(0.23),in:Capsule())
                        }
                        Spacer()
                        Button { s.edit(0) } label:{
                            Label(["tile","grout","room"].map { t($0) }.joined(separator:"  ·  "),systemImage:"ruler")
                                .font(.subheadline.bold()).padding(.horizontal,19).padding(.vertical,12)
                                .background(.regularMaterial,in:Capsule()).shadow(color:.black.opacity(0.1),radius:5)
                        }.accessibilityIdentifier("dimensions")
                        .padding(.horizontal,48).frame(maxWidth:.infinity)
                        .overlay(alignment:.trailing) {
                            Button(action:reset) {
                                Image(systemName:"arrow.up.left.and.arrow.down.right")
                                    .frame(width:44,height:44).background(.regularMaterial,in:Circle())
                            }.accessibilityLabel(t("fit")).accessibilityIdentifier("fit")
                        }
                    }.padding(8)
                    .tint(scheme == .dark ? Color(red:0.45,green:0.68,blue:1.0) : Color(uiColor:Drawing.blue))
                } else { ProgressView() }
            }.frame(width:g.size.width,height:g.size.height).clipped().coordinateSpace(name:"board")
        }
    }
    func drag(_ size:CGSize)->some Gesture {
        let scale=Drawing.scale(s.r,size,36)*zoom
        let x=size.width/2+pan.width+(s.r.origin.x-s.r.w/2)*scale
        let y=size.height/2+pan.height-(s.r.origin.y-s.r.h/2)*scale
        func hit(_ value:DragGesture.Value)->Bool {
            moving || dragSource != nil || hypot(value.startLocation.x-x,value.startLocation.y-y)<24
        }
        return DragGesture(coordinateSpace:.named("board"))
            .updating($translation) { v,state,_ in if !hit(v) { state=v.translation } }
            .onChanged { v in
                guard hit(v) else { return }
                let start=dragSource ?? P(s.r.x,s.r.y)
                dragSource=start
                s.change { r in
                    r.x=start.x+v.translation.width/scale
                    r.y=start.y-v.translation.height/scale
                }
            }
            .onEnded { v in
                if dragSource==nil {
                    pan.width+=v.translation.width; pan.height+=v.translation.height
                }
                dragSource=nil
            }
    }
    var step:Double { s.unit==2 ? (coarse ? 25 : 5)/25.4 : (coarse ? 1 : 0.125) }
    func nudge(_ icon:String,_ dx:Double,_ dy:Double)->some View {
        Button {
            s.change { $0.x+=step*dx; $0.y+=step*dy }
            UISelectionFeedbackGenerator().selectionChanged()
        } label:{ Image(systemName:"chevron."+icon).bold().frame(width:44,height:44) }
        .accessibilityIdentifier(icon)
    }
    var pad:some View {
        let layout=type.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            VStack(alignment:.leading,spacing:8) {
                Label(t("origin"),systemImage:"lock").font(.headline)
                Picker("",selection:Binding(get:{s.r.center},set:{ v in s.change { $0.center=v } })) {
                    Text(t("center")).tag(true); Text(t("corner")).tag(false)
                }.pickerStyle(.segmented)
                Text("X  \(s.dim(s.r.x))   Y  \(s.dim(s.r.y))").font(.caption.monospaced()).monospacedDigit().accessibilityIdentifier("offset")
                Text(t("lock")).font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing:0) {
                nudge("up",0,1)
                HStack(spacing:0) {
                    nudge("left",-1,0)
                    Button("±"+s.dim(step)) { coarse.toggle() }.font(.caption2.bold()).frame(minWidth:52,minHeight:52)
                        .background(Color(uiColor:Drawing.blue),in:Circle()).foregroundStyle(.white)
                    nudge("right",1,0)
                }
                nudge("down",0,-1)
            }.background(Color.blue.opacity(0.09),in:Circle())
        }.padding(.horizontal,14)
    }
}
struct PatternIcon:View {
    let n:Int
    var body:some View {
        Canvas { c,size in
            c.translateBy(x:size.width/2,y:size.height/2)
            if n>=3 { c.rotate(by:.degrees(45)) }
            for j in -3...3 {
                for i in -3...3 {
                    let x=Double(i*12), y=Double(j*6)
                    if n==4 {
                        c.fill(Path(CGRect(x:x-y,y:x+y,width:11,height:5)),with:.foreground)
                        c.fill(Path(CGRect(x:x-y+12,y:x+y,width:5,height:11)),with:.foreground)
                    } else {
                        let shift=Double(j)*[0.0,6,4,0][n]
                        c.stroke(Path(CGRect(x:x+shift,y:y,width:12,height:6)),with:.foreground,lineWidth:1)
                    }
                }
            }
        }.clipped()
    }
}

#if DEBUG
struct TestScale:ViewModifier {
    @ViewBuilder func body(content:Content)->some View {
        if ProcessInfo.processInfo.arguments.contains("-large-test") { content.dynamicTypeSize(.accessibility3) }
        else { content }
    }
}
#endif
