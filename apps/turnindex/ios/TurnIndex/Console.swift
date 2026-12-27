import SwiftUI
import StoreKit
import UniformTypeIdentifiers

extension Color {
    static func tone(_ day:Int,_ night:Int) -> Color {
        Color(uiColor:UIColor { traits in
            let x = traits.userInterfaceStyle == .dark ? night : day
            return UIColor(red:CGFloat(x>>16)/255,green:CGFloat(x>>8&255)/255,blue:CGFloat(x&255)/255,alpha:1)
        })
    }
    static let paper = tone(0xfaf7f2,0x171412)
    static let panel = tone(0xffffff,0x221e1b)
    static let soft = tone(0xf1ebe2,0x2d2723)
    static let ink = tone(0x1c1714,0xf6f1ea)
    static let muted = tone(0x695e56,0xaca197)
    static let edge = tone(0xe2d9ce,0x3b332d)
    static let copper = tone(0xc4511d,0xf08a54)
    static let voices = [copper,tone(0x1e6f78,0x55b8c4),tone(0x6e7428,0xbac25e),tone(0x7d3c7a,0xce85cb)]
}
extension View {
    func slab(_ radius:CGFloat = 16) -> some View {
        padding(14).background(Color.panel,in:RoundedRectangle(cornerRadius:radius))
            .overlay(RoundedRectangle(cornerRadius:radius).stroke(Color.edge))
    }
    func chip(_ bg:Color = .soft) -> some View {
        padding(.horizontal,9).padding(.vertical,6).background(bg,in:Capsule())
    }
}
struct ActionStyle: ButtonStyle {
    var filled = true
    func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.subheadline.bold()).multilineTextAlignment(.center)
            .fixedSize(horizontal:false,vertical:true).padding(10).frame(maxWidth:.infinity,minHeight:49)
            .foregroundStyle(filled ? Color.paper : .copper)
            .background(filled ? Color.copper : Color.clear,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).stroke(Color.copper.opacity(0.6)))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
struct Adaptive<Content:View>: View {
    @Environment(\.dynamicTypeSize) var size
    @ViewBuilder var content: () -> Content
    var body: some View {
        ViewThatFits(in:.horizontal) {
            if size <= .xLarge { HStack(spacing:10) { content() }.fixedSize(horizontal:true,vertical:false) }
            VStack(alignment:.leading,spacing:8) { content() }
        }
    }
}
struct SpeakerTimelineBar: View {
    let p: Project
    var body: some View {
        Canvas { context, size in
            let values = p.percentages()
            var x:CGFloat = 0
            for i in p.speakers.indices {
                let width = size.width*CGFloat(values[i])/100
                if width > 0 {
                    let rect = CGRect(x:x,y:0,width:max(1,width-2),height:size.height)
                    context.fill(Path(roundedRect:rect,cornerRadius:3),with:.color(Color.voices[p.speakers[i].color]))
                }
                x += width
            }
        }.frame(height:9).clipped().background(Color.soft)
    }
}
struct Deck: View {
    @ObservedObject var m:Workbench
    @ObservedObject var audio:Transport
    var p:Project { m.p }
    var body: some View {
        VStack(spacing:11) {
            Adaptive {
                Text("\(p.speakers.count) \(m.t("speakers")) · \(p.turns.count) \(m.t("turns"))").font(.subheadline.bold())
                Text(clockText(audio.position)+" / "+clockText(p.duration)).font(.footnote.monospaced()).foregroundStyle(Color.copper)
            }.frame(maxWidth:.infinity,alignment:.leading)
            SpeakerTimelineBar(p:p)
            Adaptive {
                ForEach(p.speakers) { s in
                    let index = p.speakers.firstIndex(of:s) ?? 0
                    HStack(spacing:4) {
                        Circle().fill(Color.voices[s.color]).frame(width:8,height:8)
                        Text((p.sample ? String(s.name.split(separator:" ").first ?? "") : s.name)+" \(p.percentages()[index])%")
                    }.font(.caption.weight(.semibold))
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
            GeometryReader { geo in
                Canvas { context,size in
                    let step = size.width/CGFloat(p.wave.count)
                    let head = size.width*CGFloat(audio.position)/CGFloat(p.duration)
                    for (index,amp) in p.wave.enumerated() {
                        let x = CGFloat(index)*step
                        let h = max(3,CGFloat(amp)*size.height/100)
                        let rect = CGRect(x:x,y:(size.height-h)/2,width:step*0.72,height:h)
                        context.fill(Path(roundedRect:rect,cornerRadius:1),with:.color(x<=head ? .copper : .muted.opacity(0.74)))
                    }
                    context.fill(Path(CGRect(x:head,y:0,width:2,height:size.height)),with:.color(.copper))
                    context.fill(Path(ellipseIn:CGRect(x:head-3,y:0,width:8,height:8)),with:.color(.copper))
                }.clipped().contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { drag in
                    audio.seek(Int(drag.location.x/max(1,geo.size.width)*CGFloat(p.duration)),duration:p.duration)
                })
            }.frame(height:54)
            HStack {
                Button(String(format:"%.1f×",audio.speed)) {
                    audio.speed = audio.speed == 2 ? 1 : audio.speed+0.5
                    audio.configure()
                }.font(.system(size:14,weight:.semibold)).chip()
                Spacer()
                Button { audio.seek(audio.position-10000,duration:p.duration) } label: { Image(systemName:"gobackward.10") }
                Spacer()
                Button {
                    do { try audio.play(m.audio) } catch { m.message = "error_message" }
                } label: {
                    Image(systemName:audio.playing ? "pause.fill" : "play.fill")
                        .frame(width:47,height:47).background(Color.copper,in:Circle()).foregroundStyle(Color.paper)
                }.accessibilityLabel(m.t(audio.playing ? "pause":"play"))
                Spacer()
                Button { audio.seek(audio.position+10000,duration:p.duration) } label: { Image(systemName:"goforward.10") }
                Spacer()
                Button { audio.muted.toggle(); audio.configure() } label: { Image(systemName:audio.muted ? "speaker.slash":"speaker.wave.2") }
            }.font(.system(size:22)).buttonStyle(.plain)
        }.slab(24)
    }
}
struct Conversation: View {
    @ObservedObject var m:Workbench
    @ObservedObject var audio:Transport
    let turn: Turn
    let projectID:String
    let query:String
    @State var editing = false
    @FocusState var focused:Bool
    var body:some View {
        let s = m.p.person(turn)
        let color = Color.voices[s.color]
        let active = audio.playing && (turn.startMs..<turn.endMs).contains(audio.position)
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Adaptive {
                    Menu {
                        ForEach(m.p.speakers) { person in
                            Button(person.name) { m.edit(projectID) { p in
                                guard p.speakers.contains(where:{ $0.id == person.id }) else { return }
                                p.editTurn(turn.id) { $0.speaker = person.id }
                            } }
                        }
                    } label: { Text("● "+s.name).foregroundStyle(color).chip(color.opacity(0.12)) }
                    Button(turn.badge) {
                        do { try audio.play(m.audio,turn:turn) } catch { m.message = "error_message" }
                    }.font(.footnote.monospaced()).foregroundStyle(active ? Color.paper:.muted).chip(active ? .copper:.soft)
                }
                Spacer()
                Button { m.edit(projectID) { $0.editTurn(turn.id) { $0.pinned.toggle() } } } label: {
                    Image(systemName:turn.pinned ? "star.fill":"star").foregroundStyle(turn.pinned ? Color.copper:.muted).frame(width:36,height:36)
                }
            }.font(.footnote.bold())
            if editing {
                TextField(m.t("edit"),text:Binding(get:{ turn.text },set:{ value in m.edit(projectID) { $0.editTurn(turn.id) { $0.text = value } } }),axis:.vertical)
                    .focused($focused).onAppear { focused = true }
                Button(m.t("done")) { editing = false }
            } else {
                Button { editing = true } label: {
                    Text(highlight).multilineTextAlignment(.leading).frame(maxWidth:.infinity,alignment:.leading)
                        .foregroundStyle(turn.text.isEmpty ? Color.muted:.ink)
                }
            }
        }.padding(9).background(active ? Color.copper.opacity(0.1):.clear,in:RoundedRectangle(cornerRadius:16))
    }
    var highlight: AttributedString {
        var value = AttributedString(turn.text.isEmpty ? m.t("edit"):turn.text)
        if !query.isEmpty, let range = value.range(of:query,options:.caseInsensitive) { value[range].backgroundColor = .yellow.opacity(0.45) }
        return value
    }
}
struct Home: View {
    @ObservedObject var m:Workbench
    @State var query = ""
    @State var stars = false
    @Environment(\.dynamicTypeSize) var size
    @State private var deleting:Project?
    @Environment(\.openURL) private var openURL
    var matches: [Turn] {
        m.p.turns.filter { turn in
            return (!stars || turn.pinned) && (query.isEmpty || turn.text.localizedCaseInsensitiveContains(query) || m.p.person(turn).name.localizedCaseInsensitiveContains(query))
        }
    }
    var body: some View {
        ScrollView {
            LazyVStack(spacing:12) {
                HStack {
                    Text("TurnIndex").font(.custom("SpaceGrotesk-SemiBold",size:34)).minimumScaleFactor(0.55).lineLimit(1)
                    Spacer()
                    Button { m.page = .share } label: { Image(systemName:"square.and.arrow.up").foregroundStyle(Color.copper).frame(width:42,height:44) }.accessibilityIdentifier("share")
                    Button { m.page = .settings } label: { Image(systemName:"gearshape").frame(width:42,height:44) }.accessibilityIdentifier("settings")
                }.font(.system(size:22))
                if size.isAccessibilitySize {
                    Menu {
                        ForEach(m.library.projects) { project in
                            Button(project.title) {
                                m.select(project.id); query = ""; stars = false
                            }
                        }
                    } label: { Text(m.p.title+" ▾").font(.headline) }.disabled(m.running)
                } else {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack {
                        ForEach(m.library.projects) { project in
                            Button(project.title) {
                                m.select(project.id); query = ""; stars = false
                            }.foregroundStyle(project.id==m.p.id ? Color.paper:.muted).chip(project.id==m.p.id ? .ink:.soft)
                        }
                    }
                }.font(.subheadline.bold()).disabled(m.running)
                }
                Adaptive {
                    Button("+ "+m.t("import_audio")) { m.picker = true }.foregroundStyle(Color.copper).chip(Color.copper.opacity(0.12)).disabled(m.running)
                    if !m.p.sample {
                        Button(role:.destructive) { deleting = m.p } label: { Image(systemName:"trash") }
                            .accessibilityLabel(m.t("delete_project")).disabled(m.running)
                    }
                    if m.importing { ProgressView() }
                    if !m.p.complete {
                        Button(m.t(m.running ? "pause":"resume")+" \(m.p.cursor*100/m.p.frames)%") {
                            if m.running { m.pause() } else { Task { await m.resume() } }
                        }
                    }
                }.font(.footnote.bold()).frame(maxWidth:.infinity,alignment:.leading)
                if let key = m.p.speechNotice {
                    VStack(alignment:.leading,spacing:6) {
                        Text(m.t(key)).font(.footnote)
                        if key == "speech_denied" || key == "speech_restricted" {
                            Button(m.t("open_settings")) { openURL(URL(string:UIApplication.openSettingsURLString)!) }
                        }
                    }.slab()
                }
                Deck(m:m,audio:m.transport)
                HStack {
                    Image(systemName:"magnifyingglass").font(.system(size:18))
                    TextField(m.t("search"),text:$query,axis:.vertical)
                    if !size.isAccessibilitySize {
                    Button { m.page = .speakers } label: { Image(systemName:"person.2") }
                    Button { m.page = .glossary } label: { Image(systemName:"book") }
                    }
                    Button { stars.toggle() } label: { Image(systemName:stars ? "star.fill":"star") }.accessibilityLabel(m.t("star"))
                }.padding(10).background(Color.soft,in:RoundedRectangle(cornerRadius:12)).foregroundStyle(Color.muted)
                if !m.p.sample && m.p.turns.contains(where:{$0.text.isEmpty}) { Text(m.t("index_info")).font(.footnote).foregroundStyle(Color.muted) }
                if matches.isEmpty { Text(m.t("empty")) }
                let projectID = m.p.id
                ForEach(matches) { turn in
                    Conversation(m:m,audio:m.transport,turn:turn,projectID:projectID,query:query).disabled(m.running)
                    Divider()
                }.id(m.p.id)
                if size.isAccessibilitySize { actions }
            }.padding(.horizontal,16).padding(.vertical,10)
        }.scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge:.bottom) {
            if !size.isAccessibilitySize { actions.padding(.horizontal,16).padding(.vertical,8).background(Color.paper) }
        }.disabled(m.importing)
        .confirmationDialog(m.t("delete_project"),isPresented:Binding(get:{ deleting != nil },set:{ if !$0 { deleting = nil } }),
                            titleVisibility:.visible,presenting:deleting) { item in
            Button(m.t("remove"),role:.destructive) { m.delete(item.id) }
        } message: { item in Text(item.title) }
    }
    var actions: some View {
        let layout = size > .xLarge || m.language == "de" ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            Button(m.t("roster")) { m.page = .speakers }.buttonStyle(ActionStyle(filled:false)).accessibilityIdentifier("roster")
            Button(m.t("export_title")) { m.page = .output }.buttonStyle(ActionStyle()).accessibilityIdentifier("export")
        }
    }
}
