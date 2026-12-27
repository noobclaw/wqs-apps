import SwiftUI
import PhotosUI
import StoreKit
import AVFoundation

@main struct TrackCrateApp:App {
    var body:some Scene {WindowGroup {Deck()}}
}
extension View {
    func panel(_ radius:CGFloat=14)->some View {
        padding(14).background(Color.panel,in:RoundedRectangle(cornerRadius:radius))
            .overlay(RoundedRectangle(cornerRadius:radius).stroke(Color.line,lineWidth:0.6))
    }
    func pill(_ color:Color)->some View {
        font(.caption.bold()).padding(.horizontal,9).padding(.vertical,5)
            .foregroundStyle(color).background(color.opacity(0.12),in:RoundedRectangle(cornerRadius:8))
    }
}
struct Thumb:View {
    let media:MediaKey
    let cache:NSCache<NSString,UIImage>
    let duration:Double
    @State private var bitmap:UIImage?
    var body:some View {
        ZStack(alignment:.bottomTrailing) {
            Color.soft
            if let bitmap=bitmap ?? cache.object(forKey:media.cacheKey) {Image(uiImage:bitmap).resizable().scaledToFill().frame(width:70,height:56).clipped()}
            Text(timeLabel(duration)).font(.caption2.bold().monospacedDigit()).foregroundStyle(.white).padding(3).background(.black.opacity(0.7))
        }.frame(width:70,height:56).clipShape(RoundedRectangle(cornerRadius:8)).task(id:media) {
            if let cached=cache.object(forKey:media.cacheKey) {bitmap=cached;return}
            let generator=AVAssetImageGenerator(asset:AVURLAsset(url:media.url))
            generator.appliesPreferredTrackTransform=true
            generator.maximumSize=CGSize(width:260,height:260)
            if let (image,_)=try? await generator.image(at:.zero) {
                let value=UIImage(cgImage:image)
                cache.setObject(value,forKey:media.cacheKey)
                if !Task.isCancelled {bitmap=value}
            }
        }
    }
}
struct Deck:View {
    @StateObject private var s=Studio()
    @StateObject private var store=Store()
    @Environment(\.openURL) private var openURL
    @Environment(\.requestReview) private var requestReview
    @Environment(\.dynamicTypeSize) private var type
    @State private var picking=false
    @State private var files=false
    @State private var photos=false
    @State private var imports=[PhotosPickerItem]()
    @State private var from=Page.deck
    @State private var forcedDark:Bool?
    private struct CardRequest:Equatable {
        let data:Payload, title:String, hide:Bool
    }
    @State private var rendered:(CardRequest,UIImage)?
    var b:Batch {s.batch}
    var large:Bool {type >= .xxLarge}
    var layout:AnyLayout {large ? AnyLayout(VStackLayout(alignment:.leading,spacing:10)) : AnyLayout(HStackLayout(spacing:10))}
    func l(_ key:String)->String {s.l(key)}
    var first:Item? {b.selection.first}
    var body:some View {
        let pay=s.page == .paywall
        VStack(spacing:0) {
            header.padding(.horizontal,18).padding(.vertical,8)
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    switch s.page {
                    case .deck: deck
                    case .settings: settings
                    case .share: card(false)
                    case .inspector: if b.items.indices.contains(s.inspect){inspector(b.items[s.inspect])}
                    case .paywall: paywall
                    }
                }.padding(16).frame(maxWidth:.infinity,alignment:.leading)
            }.id(s.page).scrollDismissesKeyboard(.interactively)
            if s.page == .deck || s.page == .inspector {
                footer.padding(.horizontal,16).padding(.vertical,10)
            }
        }
        .foregroundStyle(Color.ink).tint(Color.plum)
        .background(Color.canvas.ignoresSafeArea())
        .environment(\.colorScheme,pay || forcedDark == true ? .dark : scheme)
        .disabled(s.busy)
        .overlay {if s.busy && s.working==nil {ProgressView().panel()}}
        .task {await store.start()}
        .task {
            await s.start()
            #if DEBUG
            let env=ProcessInfo.processInfo.environment
            if let key=env["TC_LANG"] {s.language=key}
            if let key=env["TC_PAGE"] {s.page=Page(rawValue:key) ?? .deck;forcedDark=env["TC_DARK"]=="1"}
            #endif
        }
        .task(id:first.map(s.mediaKey)) {
            await s.loadPreview(first.map(s.mediaKey))
        }
        .onChange(of:s.page) {_,_ in s.stop()}
        .confirmationDialog(l("add"),isPresented:$picking) {
            Button(l("photos")) {photos=true}
            Button(l("files")) {files=true}
        }
        .photosPicker(isPresented:$photos,selection:$imports,matching:.videos)
        .onChange(of:imports) {_,values in
            if !values.isEmpty {imports=[];Task {await s.add([],photos:values)}}
        }
        .fileImporter(isPresented:$files,allowedContentTypes:[.movie],allowsMultipleSelection:true) { result in
            if let urls=try? result.get(){Task {await s.add(urls)}} else {s.error=true}
        }
        .sheet(item:$s.shared) {value in Activity(shared:value){success in s.finished(success)}}
        .alert(l("error_message"),isPresented:$s.error){Button(l("done")){}}
        .alert(l("rate"),isPresented:$s.prompt){
            Button(l("rate")){requestReview()}
            Button(l("cancel"),role:.cancel){}
        }
    }
    @Environment(\.colorScheme) private var systemScheme
    var scheme:ColorScheme { forcedDark == false ? .light:systemScheme }
    var header:some View {
        HStack {
            if s.page == .deck {
                Text("TrackCrate").font(.custom("PlusJakartaSans-SemiBold",size:30,relativeTo:.title)).minimumScaleFactor(0.5)
                Spacer()
                icon("square.and.arrow.up","share"){s.page = .share}
                icon("gearshape","settings"){s.page = .settings}
            } else {
                icon("chevron.left","done"){s.save();s.page = s.page == .paywall ? from:.deck;from = .deck}
                Spacer()
                if s.page != .paywall {Text(l(s.page.rawValue)).font(.headline).multilineTextAlignment(.center)}
                Spacer()
                if s.page == .inspector {Button(l("done")){s.save();s.page = .deck}.foregroundStyle(Color.plum)}
            }
        }
    }
    func icon(_ symbol:String,_ key:String,_ action:@escaping()->Void)->some View {
        Button(action:action){Image(systemName:symbol).font(.title3).frame(width:42,height:42).background(Color.panel,in:Circle())}
            .accessibilityLabel(l(key)).accessibilityIdentifier(key)
    }
    func action(_ key:String,_ main:Bool=false,_ perform:@escaping()->Void)->some View {
        Button(action:perform) {
            Text((key=="add" ? "＋  ":"")+l(key)).font(.subheadline.bold()).multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
                .frame(maxWidth:.infinity,minHeight:32).padding(9)
                .foregroundStyle(main ? Color.panel:Color.plum)
                .background(main ? Color.plum:Color.plum.opacity(0.1),in:RoundedRectangle(cornerRadius:14))
        }
    }
    @ViewBuilder var footer:some View {
        if s.page == .deck {
            VStack {
                if let i=s.working {ProgressView(value:Double(i+1),total:Double(max(1,b.items.count)))}
                layout {
                    action("add"){picking=true}
                    action("extract",true){s.run(pro:store.pro)}.disabled(first==nil)
                }
            }
        } else {
            layout {
                action("zip_export"){Task {await s.export(true)}}
                action("share_selected",true){Task {await s.export(false)}}
            }.disabled(!b.selection.contains(where:{$0.report != nil})).opacity(b.selection.contains(where:{$0.report != nil}) ? 1:0.5)
        }
    }
    func metric(_ key:String,_ amount:Double,_ color:Color)->some View {
        let fields=large ? AnyLayout(HStackLayout(spacing:8)) : AnyLayout(VStackLayout(alignment:.leading,spacing:4))
        return fields {
            Text(l(key)).font(.caption).foregroundStyle(Color.muted)
            if large {Spacer(minLength:0)}
            Text(mb(amount)).font(large ? .subheadline.bold() : .title3.bold()).monospacedDigit().foregroundStyle(color)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    func bitrateChoice(_ n:Int,singleLine:Bool=false)->some View {
        let active=(b.format.direct && b.format.kind == .m4a ? 0:b.format.kbps)==n
        return Button {
            s.batch.format.direct=n==0
            if n>0 {s.batch.format.kbps=n}
            s.save()
        } label:{
            Text(n==0 ? l("direct"):"\(n)k").font(.caption.bold())
                .fixedSize(horizontal:singleLine,vertical:true)
                .multilineTextAlignment(.center).padding(.horizontal,8).padding(.vertical,6)
                .frame(maxWidth:.infinity,minHeight:44)
                .foregroundStyle(active ? Color.plum:Color.muted)
                .background(active ? Color.plum.opacity(0.1):Color.panel,in:Capsule())
                .overlay(Capsule().stroke(active ? Color.plum:Color.line))
                .contentShape(Rectangle())
        }.accessibilityIdentifier("bitrate-\(n)")
    }
    var bitrateGrid:some View {
        VStack(spacing:6) {
            HStack(spacing:6) {bitrateChoice(128);bitrateChoice(192)}
            HStack(spacing:6) {bitrateChoice(320);bitrateChoice(0)}
        }
    }
    @ViewBuilder var bitrateSelector:some View {
        if b.format.kind == .mp3 {
            HStack(spacing:6) {bitrateChoice(128);bitrateChoice(192);bitrateChoice(320)}
        } else if large {
            bitrateGrid
        } else {
            ViewThatFits(in:.horizontal) {
                HStack(spacing:6) {
                    ForEach([128,192,320,0],id:\.self) {n in bitrateChoice(n,singleLine:true)}
                }
                bitrateGrid
            }
        }
    }
    @ViewBuilder var deck:some View {
        let data=Payload(b,preview:s.preview,actual:false)
        VStack(alignment:.leading,spacing:10) {
            layout {
                metric("source",data.source,.ink)
                metric("estimate",data.result,.plum)
                if !large {Text(data.percent).pill(.plum)}
            }
            HStack {
                if let first {icon(s.playing ? "pause.fill":"play.fill","preview"){s.play(first)}.foregroundStyle(Color.plum)}
                BitratePayloadMeter(data:data)
                if large {Text(data.percent).pill(.plum)}
            }
            if let t=first?.track {
                layout {
                    Text(t.technical).font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
                    Spacer(minLength:0)
                    if !large && b.format.copy(t) {Text("» "+l("direct")).pill(.mintCheck)}
                    if b.format.kind == .wav {Text("PCM · 16 bit").pill(.amber)}
                }
            }
        }.panel(22)
        HStack {
            ForEach(Kind.allCases,id:\.self) { kind in
                Button {
                    s.batch.format.kind=kind
                    s.save()
                } label:{
                    Text(kind.rawValue.uppercased()).font(.subheadline.bold()).frame(maxWidth:.infinity).padding(.vertical,8)
                        .foregroundStyle(kind==b.format.kind ? Color.plum:Color.muted)
                        .background(kind==b.format.kind ? Color.panel:Color.clear,in:RoundedRectangle(cornerRadius:10))
                }
            }
        }.padding(4).background(Color.soft,in:RoundedRectangle(cornerRadius:14))
        if b.format.kind != .wav {bitrateSelector}
        layout {
            Text(l("queue")+" · \(b.items.count)").font(.headline)
            Spacer(minLength:0)
            if !b.items.isEmpty {
                Button(l(b.selection.count==b.items.count ? "deselect":"select_all")){
                    let select=b.selection.count != b.items.count
                    for i in b.items.indices {s.batch.items[i].selected=select}
                    s.save()
                }.font(.caption.bold()).foregroundStyle(Color.plum)
            }
        }
        if b.selection.contains(where:{$0.failed}) {action("retry"){s.run(pro:store.pro,retry:true)}}
        LazyVStack(spacing:8) {
            ForEach(Array(b.items.enumerated()),id:\.element.id){ i,row in
                HStack {
                    Button {s.inspect=i;s.page = .inspector} label:{rowInfo(row)}.accessibilityIdentifier("item-\(i)")
                    Spacer(minLength:0)
                    Button {s.batch.items[i].selected.toggle();s.save()} label: {
                        Image(systemName:row.selected ? "checkmark.circle.fill":"circle").font(.title2)
                            .foregroundStyle(row.report==nil ? Color.plum:Color.mintCheck).frame(width:38,height:44)
                    }
                }.panel()
            }
        }
    }
    func rowInfo(_ row:Item)->some View {
        layout {
            let media=s.mediaKey(row)
            Thumb(media:media,cache:s.thumbnails,duration:row.track?.seconds ?? 0).id(media)
            VStack(alignment:.leading,spacing:5) {
                Text(row.name).font(.subheadline.bold()).multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                layout {
                    Text(row.failed ? l("failed"):"∿  "+l("track")+" \(row.index+1)  ⌄").pill(row.failed ? .red:.plum)
                    Text(mb(Double(row.size))).font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
                }
                if row.report != nil {Text("✓ "+l("verified")).font(.caption).foregroundStyle(Color.mintCheck)}
            }
        }
    }
    @ViewBuilder func inspector(_ row:Item)->some View {
        if s.busy {ProgressView().frame(maxWidth:.infinity)}
        Button {s.play(row)} label:{rowInfo(row)}.panel()
        Text(l("tracks")).font(.headline)
        VStack(alignment:.leading,spacing:14) {
            ForEach(row.tracks,id:\.index) {t in
                Button {
                    s.stop()
                    if row.index != t.index {
                        s.batch.items[s.inspect].index=t.index
                        s.batch.items[s.inspect].report=nil
                        s.save()
                        s.batch.items[s.inspect].cleanOutputs(s.root)
                    }
                } label:{
                    HStack {
                        Image(systemName:"waveform").foregroundStyle(Color.plum)
                        Text(l("track")+" \(t.index+1) · "+t.technical).multilineTextAlignment(.leading)
                        Spacer()
                        if row.index==t.index {Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.plum)}
                    }.font(.subheadline)
                }
            }
        }.panel()
        Text(l("naming")).font(.headline)
        VStack(alignment:.leading) {
            TextField(l("prefix"),text:$s.batch.prefix).textInputAutocapitalization(.never).onSubmit {s.save()}
            Divider()
            Text(b.filename(s.inspect,row.report?.kind ?? b.format.kind)).font(.caption.monospaced())
        }.panel()
        Text(l("integrity")).font(.headline)
        if let r=row.report {
            let direct = r.passthrough ? " · \(l("direct"))" : ""
            let verified = "✓ \(l("verified"))\(direct)"
            let bytes = Double(r.bytes)
            let kbps = Int((bytes * 0.008 / r.seconds).rounded())
            let rms = String(format:"%.3f",r.rms)
            let integrity = "✓ \(l("integrity")) · RMS \(rms)"
            VStack(alignment:.leading,spacing:10) {
                Text(verified).pill(.mintCheck)
                Text("\(r.kind.rawValue.uppercased()) · \(kbps) kbps · \(timeLabel(r.seconds)) · \(mb(bytes))").monospacedDigit()
                Divider()
                Text(integrity).font(.caption.monospacedDigit()).foregroundStyle(Color.mintCheck)
            }.panel()
        } else if row.failed {Text(l("failed")).foregroundStyle(.red)}
        else {action("extract"){s.run(pro:store.pro)}}
        Button(role:.destructive) {
            s.stop()
            s.batch.items.remove(at:s.inspect)
            s.save()
            try? FileManager.default.removeItem(at:row.input(s.root))
            for kind in Kind.allCases {try? FileManager.default.removeItem(at:row.result(s.root,kind))}
            s.page = .deck
        } label:{Label(l("remove_item"),systemImage:"trash").foregroundStyle(.red).frame(maxWidth:.infinity)}
    }
    func artwork(_ size:CGFloat)->some View {
        Group {if let hero { Image(uiImage:hero).resizable().frame(width:size,height:size) }}
    }
    @ViewBuilder var settings:some View {
        Button {from = .settings;s.page = .paywall} label:{
            layout {
                artwork(78)
                VStack(alignment:.leading,spacing:6) {
                    Text("TrackCrate Pro").font(.custom("PlusJakartaSans-SemiBold",size:22))
                    Text(store.pro ? l("saved"):l("remaining")+" · \(b.left)").font(.subheadline)
                }.multilineTextAlignment(.leading)
                Spacer(minLength:0)
                Image(systemName:"chevron.right")
            }.padding(18).frame(maxWidth:.infinity,alignment:.leading).foregroundStyle(.white)
                .background(LinearGradient(colors:[Color(uiColor:UIColor(rgb:0x402766)),Color(uiColor:UIColor(rgb:0x191529))],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:22))
        }
        .accessibilityIdentifier("pro")
        VStack(spacing:14) {
            Menu {
                ForEach(languages,id:\.self) {code in
                    Button(languageNames[code] ?? "English") {
                        s.language=code
                        UserDefaults.standard.set(code,forKey:"language")
                    }
                }
            } label:{setting("globe","language",languageNames[s.language] ?? "English")}
            Divider()
            Button {openURL(privacyURL)} label:{setting("hand.raised","privacy","bigpump.cc")}
            Divider()
            Button {
                openURL(URL(string:"https://apps.apple.com/app/id6852426009?action=write-review")!) {ok in if !ok {requestReview()}}
            } label:{setting("star","rate","")}
            Divider()
            Button {openURL(URL(string:"mailto:lineascription@gmail.com")!)} label:{setting("envelope","support","")}
        }.panel()
        card(true)
    }
    func setting(_ icon:String,_ key:String,_ detail:String)->some View {
        HStack {
            Image(systemName:icon).frame(width:26).foregroundStyle(Color.plum)
            layout {
                Text(l(key)).multilineTextAlignment(.leading)
                Spacer(minLength:0)
                if !detail.isEmpty {Text(detail).font(.caption).foregroundStyle(Color.muted)}
            }
            Image(systemName:"chevron.right").foregroundStyle(Color.muted)
        }.frame(minHeight:34)
    }
    var paywall:some View {
        VStack(spacing:22) {
            artwork(146)
            Text("TrackCrate Pro").font(.custom("PlusJakartaSans-SemiBold",size:32))
            if store.loading {ProgressView()}
            else if let product=store.product {
                Text(product.displayPrice+" · "+l("once")).font(.title3.bold()).foregroundStyle(Color.plum)
            } else {
                Button(l("price_retry")) {Task {await store.reloadProduct()}}
            }
            VStack(alignment:.leading,spacing:15) {
                ForEach(["unlimited","formats","offline"],id:\.self) {key in
                    HStack {Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.plum);Text(l(key))}
                }
            }
            action(store.pro ? "saved":"unlock",true){Task {await store.purchase(restore:false)}}.disabled(store.pro || store.busy || store.loading || store.product == nil)
            layout {
                Button(l("restore")){Task {await store.purchase(restore:true)}}.disabled(store.busy)
                if store.busy {ProgressView()}
                Spacer(minLength:0)
                Link(l("privacy"),destination:privacyURL)
            }.foregroundStyle(Color.plum).font(.subheadline.bold())
            if let key=store.message {Text(l(key))}
        }.task {await store.reloadProduct()}
    }
    @ViewBuilder func card(_ compact:Bool)->some View {
        let data=Payload(b,preview:s.preview)
        let title=l(data.completed ? (data.change>0 ? "increase":"space"):"estimate")
        let request=CardRequest(data:data,title:title,hide:s.hideFilenames)
        let image=rendered?.0==request ? rendered?.1 : nil
        HStack {
            Text(l("share")).font(.headline)
            Spacer()
            Text("1080 × 1350").font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
        }
        let arrangement=compact && !large ? AnyLayout(HStackLayout(spacing:16)):AnyLayout(VStackLayout(spacing:16))
        arrangement {
            if let image {
                Image(uiImage:image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:18))
                    .frame(maxWidth:compact ? 166:340)
            } else {ProgressView()}
            VStack(spacing:18) {
                Toggle(l("hide"),isOn:$s.hideFilenames)
                action("share",!compact){
                    do {
                        let url=FileManager.default.temporaryDirectory.appendingPathComponent("TrackCrate.png")
                        guard let png=image?.pngData() else {throw Failure.invalid}
                        try png.write(to:url,options:.atomic)
                        s.shared=Shared(files:[url])
                    } catch {s.error=true}
                }.disabled(image==nil)
            }
        }.task(id:request) {
            guard rendered?.0 != request else {return}
            let result=await Task.detached {request.data.card(request.title,hideFilenames:request.hide)}.value
            if !Task.isCancelled {rendered=(request,result)}
        }
    }
}
