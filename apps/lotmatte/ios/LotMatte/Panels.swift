import SwiftUI
import StoreKit

@MainActor
enum StudioArtwork {
    static let monolith = Bundle.main.url(forResource: "monolith", withExtension: "png")
        .flatMap { UIImage(contentsOfFile: $0.path) }
}

private actor RefineRenderer {
    static let shared = RefineRenderer()
    func render(_ file: URL, job: Job, edits: Recipe) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return autoreleasepool {
            try? Plate.render(Plate.read(file,limit:900),recipe:edits,format:nil,vision:!job.sample).0
        }
    }
}

extension StudioView {
    @ViewBuilder private var monolith: some View {
        if let artwork = StudioArtwork.monolith {
            Image(uiImage: artwork).renderingMode(.original).resizable().scaledToFit()
        }
    }

    func change(_ recipe: Recipe) {
        undo.append(edits)
        edits = recipe
    }
    @ViewBuilder var refine: some View {
        header("refine")
        ZStack {
            Backdrop(index:m.inspecting)
            if let preview {
                Image(decorative:preview,scale:1).resizable().scaledToFit()
                    .overlay { brushCanvas }
                    .scaleEffect(zoomed ? 2:1,anchor:focus)
            }
        }.frame(height:310).clipShape(RoundedRectangle(cornerRadius:24))
            .overlay(alignment:.topTrailing) {
                Button {
                    if !zoomed, let pt = edits.strokes.last?.points.last {
                        focus = UnitPoint(x:max(0,min(1,2*pt.x-0.5)),y:max(0,min(1,2*pt.y-0.5)))
                    }
                    zoomed.toggle()
                } label: {
                    Label(zoomed ? "1.0×":"2.0×",systemImage:"magnifyingglass")
                        .font(.footnote.bold()).padding(12).background(p.surface,in:Capsule())
                }.accessibilityIdentifier("zoom").padding(10)
            }
            .task(id:edits) {
                guard let job = m.job, let file = m.studio?.url(job.id) else { return }
                let current = edits
                let result = await RefineRenderer.shared.render(file,job:job,edits:current)
                if !Task.isCancelled { preview = result }
            }
        backdropKeys(compact:true)
        HStack {
            action("keep",keep,"paintbrush.fill") { keep = true }
            action("erase",!keep,"eraser") { keep = false }
        }
        HStack {
            Text(t("brush"))
            Slider(value:$size,in:4...96)
            Text("\(Int(size)) px").monospacedDigit().font(.footnote)
        }
        HStack {
            Text(t("feather"))
            Slider(value:Binding(get:{Double(edits.feather)},set:{ value in
                var next = edits
                next.feather = Int(value)
                if edits != next { change(next) }
            }),in:0...4,step:1)
        }
        Toggle(t("halo"),isOn:Binding(get:{edits.halo},set:{ value in
            var next = edits
            next.halo = value
            change(next)
        })).padding(12).background(p.surface,in:RoundedRectangle(cornerRadius:14))
        let layout = wide ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        layout {
            action("undo",false,"arrow.uturn.backward") { if let previous = undo.popLast() { edits = previous } }
                .disabled(undo.isEmpty)
            action("apply_batch",true) { m.apply(edits,all:true) }
        }
        action("reset_edit") { change(Recipe()) }
    }

    var brushCanvas: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            Canvas { context,_ in
                var path = Path()
                for (idx,pt) in line.enumerated() {
                    let point = CGPoint(x:pt.x*w,y:pt.y*h)
                    if idx == 0 { path.move(to:point) }
                    path.addLine(to:point)
                }
                context.stroke(path,with:.color((keep ? p.accent:Color.red).opacity(0.6)),
                               style:StrokeStyle(lineWidth:size/(zoomed ? 2:1),lineCap:.round,lineJoin:.round))
            }.contentShape(Rectangle()).highPriorityGesture(DragGesture(minimumDistance:0)
                .onChanged { v in
                    line.append(CGPoint(x:max(0,min(1,v.location.x/w)),y:max(0,min(1,v.location.y/h))))
                }.onEnded { _ in
                    var next = edits
                    next.strokes.append(Stroke(keep:keep,radius:size/(zoomed ? 4:2)/max(w,h),points:line))
                    line = []
                    change(next)
                })
        }
    }
    @ViewBuilder var paywall: some View {
        HStack {
            Spacer()
            icon("close_action","xmark") { m.page = m.prior }.background(p.subtle,in:Circle())
        }
        monolith.frame(height:172).scaleEffect(1.55)
        Text("LotMatte Pro").font(.custom("Sora-SemiBold",size:30,relativeTo:.title))
        VStack(spacing:12) {
            benefit("unlimited","square.3.layers.3d")
            benefit("naming","archivebox")
            benefit("manual","slider.horizontal.3")
        }.padding(.vertical,8)
        Divider()
        Group {
            if let product = store.product {
                StackFit {
                    Text(product.displayPrice).font(.custom("Sora-SemiBold",size:34,relativeTo:.largeTitle)).accessibilityIdentifier("price")
                    Text(t("once")).foregroundStyle(p.muted)
                }
            } else if !store.loading {
                Button(t("retry_price")) { Task { await store.reload() } }
            }
            if store.busy || store.loading { ProgressView() }
        }
        action("unlock",true) { Task { await store.purchase(restore:false) } }
            .disabled(store.busy || store.loading || store.product == nil)
            .task { if store.product == nil { await store.reload() } }
        Text(t("promise")).font(.footnote).foregroundStyle(p.muted)
        StackFit {
            Button(t("restore")) { Task { await store.purchase(restore:true) } }.disabled(store.busy).frame(minHeight:44).accessibilityIdentifier("restore")
            Link(t("privacy"),destination:privacyURL).frame(minHeight:44).accessibilityIdentifier("privacy")
        }.font(.footnote.bold()).foregroundStyle(p.accent)
    }
    func benefit(_ key: String, _ symbol: String) -> some View {
        HStack(spacing:12) {
            Image(systemName:symbol).frame(width:40,height:40).foregroundStyle(p.accent)
                .background(p.accent.opacity(0.12),in:RoundedRectangle(cornerRadius:14))
            Text(t(key)).font(.body.weight(.semibold))
            Spacer()
        }
    }
    func row(_ key:String,_ symbol:String, value:String = "") -> some View {
        HStack {
            Image(systemName:symbol).frame(width:24).foregroundStyle(p.muted)
            VStack(alignment:.leading) {
                Text(t(key))
                if wide && !value.isEmpty { Text(value).font(.caption).foregroundStyle(p.muted) }
            }
            Spacer()
            if !wide { Text(value).font(.footnote).foregroundStyle(p.muted) }
            Image(systemName:"chevron.right").font(.caption)
        }.padding(.horizontal,14).frame(minHeight:46).padding(.vertical,2)
    }
    @ViewBuilder var settings: some View {
        header("settings")
        Button {
            if !store.pro { m.prior = .settings; m.page = .paywall }
        } label: {
            HStack {
                monolith.frame(width:60,height:60)
                VStack(alignment:.leading,spacing:3) {
                    Text("LotMatte Pro").bold()
                    if !store.pro { Text(t("trial")+" · \(max(0,5-m.state.counted.count))").font(.caption) }
                }.fixedSize(horizontal:false,vertical:true)
                Spacer()
                if store.pro { Image(systemName:"checkmark.seal.fill").foregroundStyle(Color(hex:0x3AD18F)) }
                else { Image(systemName:"chevron.right") }
            }.padding(.horizontal,10).padding(.vertical,4).foregroundStyle(.white).background(Color(hex:0x18241E),in:RoundedRectangle(cornerRadius:14))
        }.accessibilityIdentifier("pro")
        VStack(spacing:0) {
            Menu {
                ForEach(languages.indices,id:\.self) { i in Button(nativeNames[i]) { m.language = languages[i] } }
            } label: { row("language","globe",value:nativeNames[languages.firstIndex(of:m.language) ?? 0]) }
                .accessibilityIdentifier("language")
            Divider()
            Link(destination:privacyURL) { row("privacy","hand.raised",value:"bigpump.cc") }.accessibilityIdentifier("privacy")
            Divider()
            Button {
                openURL(URL(string:"https://apps.apple.com/app/id6852372188?action=write-review")!) { ok in
                    if !ok { requestReview() }
                }
            } label: { row("rate","star") }
            Divider()
            Link(destination:URL(string:"mailto:lineascription@gmail.com")!) { row("support","envelope") }
        }.foregroundStyle(p.ink).background(p.surface,in:RoundedRectangle(cornerRadius:14))
        card
    }
    @ViewBuilder var card: some View {
        if let job = m.job, job.stage == .ready {
            HStack {
                if m.page == .settings { Text(t("card")).font(.headline) }
                Text("1080×1350").font(.caption.monospacedDigit())
                Spacer()
                icon("send","square.and.arrow.up") {
                    guard let proof else { return }
                    proofExport = Task {
                        defer { proofExport = nil }
                        let worker = Task.detached(priority:.userInitiated) {
                            try Task.checkCancellation()
                            guard let data = proof.pngData() else { throw StudioError.image }
                            try Task.checkCancellation()
                            let dir = try Studio.exportDirectory()
                            do {
                                let file = dir.appendingPathComponent("LotMatte.png")
                                try data.write(to:file,options:.atomic)
                                try Task.checkCancellation()
                                return file
                            } catch {
                                try? FileManager.default.removeItem(at:dir)
                                throw error
                            }
                        }
                        do {
                            let file = try await withTaskCancellationHandler {
                                try await worker.value
                            } onCancel: { worker.cancel() }
                            if Task.isCancelled {
                                try? FileManager.default.removeItem(at:file.deletingLastPathComponent())
                            } else { m.sharing = file }
                        } catch is CancellationError { }
                        catch { m.alert = "error_message" }
                    }
                }.disabled(proof == nil || proofExport != nil)
            }
            if let proof {
                Image(uiImage:proof).resizable().scaledToFit().frame(maxHeight:m.page == .settings ? 250:465)
                    .clipShape(RoundedRectangle(cornerRadius:6)).shadow(color:.black.opacity(0.14),radius:4,y:2)
                    .accessibilityIdentifier("proof")
            }
            Toggle(t("hide"),isOn:$m.state.hide).padding(12).background(p.surface,in:RoundedRectangle(cornerRadius:14))
                .accessibilityIdentifier("hide")
                .onChange(of:m.state.hide) { _,_ in m.persist() }
                .task(id:"\(m.language)\(m.state.hide)\(job.id)") {
                    guard let file = m.studio?.url(job.id) else { return }
                    proof = nil
                    proofExport?.cancel()
                    let hidden = m.state.hide, before = t("before"), after = t("after")
                    let worker = Task.detached(priority:.userInitiated) {
                        Proof.make(file,job:job,hidden:hidden,before:before,after:after)
                    }
                    let image = await withTaskCancellationHandler {
                        await worker.value
                    } onCancel: { worker.cancel() }
                    guard !Task.isCancelled else { return }
                    proof = image
                    if image == nil { m.alert = "error_message" }
                }
                .onDisappear {
                    proofExport?.cancel()
                    proof = nil
                }
        }
    }
}

enum Proof {
    static func make(_ url: URL, job: Job, hidden: Bool, before: String, after: String) -> UIImage? {
        guard !Task.isCancelled, let raw = try? Plate.read(url,limit:1350), !Task.isCancelled,
              let (cut,_) = try? Plate.render(raw,recipe:job.recipe,format:nil,vision:!job.sample), !Task.isCancelled else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size:CGSize(width:1080,height:1350),format:format).image { renderer in
            let c = renderer.cgContext
            UIColor.white.setFill()
            c.fill(CGRect(x:0,y:0,width:1080,height:1350))
            let scale = max(1080/CGFloat(raw.width),1140/CGFloat(raw.height))
            let w = CGFloat(raw.width)*scale, h = CGFloat(raw.height)*scale
            let rect = CGRect(x:540-w/2,y:570-h/2,width:w,height:h)
            for side in 0...1 {
                c.saveGState()
                c.clip(to:CGRect(x:side*540,y:0,width:540,height:1140))
                if side == 1 {
                    UIColor(white:0.9,alpha:1).setFill()
                    for y in 0..<38 { for x in 18..<36 where (x+y)%2 == 0 { c.fill(CGRect(x:x*30,y:y*30,width:30,height:30)) } }
                }
                UIImage(cgImage:side == 0 ? raw:cut).draw(in:rect)
                c.restoreGState()
            }
            UIColor.white.setFill()
            c.fill(CGRect(x:537,y:0,width:6,height:1140))
            func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ sz:CGFloat,_ badge:Bool) {
                let attrs: [NSAttributedString.Key:Any] = [.font:UIFont.boldSystemFont(ofSize:sz),.foregroundColor:badge ? UIColor.white:UIColor.black]
                let str = text as NSString
                let width = str.size(withAttributes:attrs).width
                if badge {
                    UIColor(white:0.1,alpha:0.9).setFill()
                    UIBezierPath(roundedRect:CGRect(x:x-width/2-28,y:y-12,width:width+56,height:sz+34),cornerRadius:36).fill()
                }
                str.draw(at:CGPoint(x:x-width/2,y:y),withAttributes:attrs)
            }
            label(before,200,60,40,true)
            label(after,880,60,40,true)
            label("Made with LotMatte",540,hidden ? 1210:1174,50,false)
            if !hidden { label(String(job.name.prefix(28)),540,1260,30,false) }
        }
    }
}
