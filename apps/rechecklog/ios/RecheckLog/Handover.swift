import SwiftUI
import PDFKit

struct Matrix: View {
    let job: Job
    let compact: Bool
    @EnvironmentObject var prefs: Preferences
    var body: some View {
        let stats = Counts(job.items), t = prefs.t
        VStack(spacing:compact ? 5 : 8) {
            HStack {
                Text(t("matrix")).font(.headline)
                Spacer()
                Text("\(stats.verified)/\(stats.total)").font(.mono(14)).foregroundStyle(Color.steel)
            }
            Grid(horizontalSpacing:12,verticalSpacing:compact ? 4 : 7) {
                ForEach(job.usedTrades,id:\.self) { trade in
                    let c = Counts(job.items.filter { $0.trade == trade })
                    GridRow {
                        Text(t.field(trade)).font(compact ? .footnote.weight(.medium) : .subheadline.weight(.medium)).gridColumnAlignment(.leading).frame(maxWidth:113,alignment:.leading)
                        Ribbon(counts:c)
                        Text("\(c.verified)/\(c.total)").font(.mono(12)).gridColumnAlignment(.trailing)
                    }
                }
            }
            HStack {
                ForEach(StateCode.allCases,id:\.self) { state in
                    HStack(spacing:5) {
                        Circle().fill(state.color).frame(width:8,height:8)
                        Text(t(state.rawValue)).font(.caption).foregroundStyle(Color.slate)
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            }
        }.panel(compact ? 10 : 14)
    }
}

struct PDFPageView: View {
    let url: URL
    @State var page = 0
    @State var document: PDFDocument?
    @State var preview: UIImage?
    var body: some View {
        ZStack {
            Canvas { c,s in
                for x in stride(from:10.0,to:s.width,by:12) {
                    for y in stride(from:10.0,to:s.height,by:12) {
                        c.fill(Path(ellipseIn:CGRect(x:x,y:y,width:1.5,height:1.5)),with:.color(.steel.opacity(0.23)))
                    }
                }
            }.background(Color.rule.opacity(0.7))
            if let preview {
                Image(uiImage:preview).resizable().scaledToFit().padding(10).shadow(color:.black.opacity(0.14),radius:5)
                    .accessibilityIdentifier("previewPage")
            }
            HStack {
                Button { page -= 1 } label: { Image(systemName:"chevron.left").frame(width:44,height:44).background(Color.surface,in:Circle()) }.disabled(page == 0)
                Spacer()
                Button { page += 1 } label: { Image(systemName:"chevron.right").frame(width:44,height:44).background(Color.surface,in:Circle()) }
                    .disabled(page+1 >= (document?.pageCount ?? 0))
            }.padding(12)
        }.clipShape(RoundedRectangle(cornerRadius:15))
        .onChange(of:url,initial:true) { _,value in document = PDFDocument(url:value); page = 0; render() }
        .onChange(of:page) { _,_ in render() }
    }
    func render() { preview = document?.page(at:page)?.thumbnail(of:CGSize(width:420,height:540),for:.mediaBox) }
}

struct Handover: View {
    let job: Job
    @Binding var modal: Surface?
    @EnvironmentObject var prefs: Preferences
    @EnvironmentObject var store: Journal
    @EnvironmentObject var billing: Billing
    @State var delta = false
    @State var importing = false
    @State var working = false
    @State var failed = false
    @State var trade = ""
    @State var since = 1
    @State var retry = 0
    @State var pdf: URL?
    @State var share: SharedFile?
    var t: Catalog { prefs.t }
    var filtered: Bool { delta && billing.isPro }
    var selected: String { trade.isEmpty ? job.usedTrades.first ?? job.lastTrade : trade }
    var report: Report {
        Report(job:job,disk:store.disk,paper:prefs.paper,t:t,trade:filtered ? selected : nil,since:since)
    }
    var request: String { report.destination.path+"-"+prefs.language+"-\(retry)" }
    var body: some View {
        GeometryReader { viewport in
            let height = viewport.size.height
            let compact = height < 650
            let reserved: CGFloat = compact ? 390 : 452
            content(compact:compact,previewHeight:min(260,max(180,height-reserved)))
        }
    }

    private func content(compact: Bool, previewHeight: CGFloat) -> some View {
        ScrollView {
            VStack(spacing:compact ? 5 : 8) {
                HStack {
                    Text(t("handover")).font(.system(size:compact ? 28 : 31,weight:.bold))
                    Spacer()
                    if working { ProgressView() }
                    Menu {
                        Button(t("backup")) { exportZip() }
                        Button(t("import")) { if billing.isPro { importing = true } else { modal = .pro } }
                    } label: { Image(systemName:"archivebox").font(.title3).frame(width:44,height:44) }
                    .disabled(working).accessibilityLabel(t("backup"))
                }
                Matrix(job:job,compact:compact)
                Picker("",selection:Binding(get:{ filtered },set:{ value in
                    if value && !billing.isPro { modal = .pro } else { delta = value }
                })) {
                    Text(t("full")+" · "+t("free")).tag(false)
                    Text(t("delta")+" · Pro").tag(true)
                }.pickerStyle(.segmented)
                if filtered {
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(job.usedTrades,id:\.self) { name in
                                Button { trade = name } label: { Text(t.field(name)).chip(name == selected) }
                            }
                        }
                    }
                    Picker(t("since"),selection:$since) {
                        ForEach(1...max(1,job.visit-1),id:\.self) { Text(t("since")+" \($0)").tag($0) }
                    }.pickerStyle(.menu)
                }
                HStack {
                    Text(t("pdf")).font(.headline)
                    Spacer()
                    Picker("",selection:$prefs.paper) {
                        ForEach(Paper.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).frame(width:158)
                }
                if let pdf { PDFPageView(url:pdf).frame(height:previewHeight) }
                else if failed {
                    Text(t("diskError"))
                    Button(t("retry")) { retry += 1 }
                    if PDFDocument(url:report.destination) != nil {
                        Button(t("previous")) { share = SharedFile(url:report.destination) }
                    }
                } else { ProgressView().frame(height:previewHeight) }
                Button { if let pdf { share = SharedFile(url:pdf) } } label: {
                    Label(t("sharePDF"),systemImage:"square.and.arrow.up").action()
                }.disabled(pdf == nil).accessibilityIdentifier("sharePDF")
                Button { modal = .card } label: {
                    HStack {
                        Label(t("card"),systemImage:"photo.on.rectangle")
                        Text("1080×1350").font(.mono(11))
                        Text(t("free")).foregroundStyle(Color.seal).font(.caption.bold())
                            .padding(.horizontal,7).padding(.vertical,3).background(Color.seal.opacity(0.1),in:Capsule())
                        Image(systemName:"eye.slash")
                    }.font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8).frame(minHeight:44)
                }.accessibilityIdentifier("progressCard")
            }.padding(.horizontal,16).padding(.vertical,compact ? 2 : 6)
        }
        .task(id:request) {
            pdf = nil
            failed = false
            let snapshot = report
            do {
                let file = try await ReportQueue.shared.make(snapshot)
                if !Task.isCancelled { pdf = file }
            } catch { if !Task.isCancelled { failed = true; store.failure = error } }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.zip]) { result in
            guard billing.isPro, case .success(let url) = result else { return }
            working = true
            let disk = store.disk
            Task {
                defer { working = false }
                do {
                    let restored = try await Task.detached {
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        return try Archive.restore(url,disk:disk)
                    }.value
                    try store.change { try $0.add(restored,pro:billing.isPro) }
                } catch { store.failure = error }
            }
        }
        .sheet(item:$share) { file in
            Activity(url:file.url) {
                guard file.url.pathExtension == "pdf" else { return }
                store.run { try store.change {
                    if !$0.exported { $0.exported = true; $0.reviewDue = true }
                } }
            }
        }
    }
    func exportZip() {
        guard billing.isPro else { modal = .pro; return }
        working = true
        let disk = store.disk, snapshot = job
        let url = URL.temporaryDirectory.appendingPathComponent("RecheckLog-"+UUID().uuidString+".zip")
        Task {
            defer { working = false }
            do {
                try await Task.detached { try Archive.export(snapshot,disk:disk,to:url) }.value
                share = SharedFile(url:url)
            } catch { store.failure = error }
        }
    }
}
actor ReportQueue {
    static let shared = ReportQueue()
    func make(_ report: Report) throws -> URL {
        try Task.checkCancellation()
        try report.write(to:report.destination)
        return report.destination
    }
}

struct CardView: View {
    let job: Job
    @EnvironmentObject var prefs: Preferences
    @Environment(\.dismiss) var dismiss
    @State var hide = true
    @State var failed = false
    @State var file: SharedFile?
    @State private var rendered: (hidden: Bool, png: Data, image: UIImage)?
    private func render() {
        let png = ProgressCard(job:job,t:prefs.t,hideClient:hide).png()
        guard let image = UIImage(data:png) else { rendered = nil; failed = true; return }
        rendered = (hide,png,image)
    }
    var body: some View {
        NavigationStack {
            VStack(spacing:18) {
                if let rendered, rendered.hidden == hide {
                    Image(uiImage:rendered.image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:18))
                }
                Toggle(prefs.t("hide"),isOn:$hide)
                Button {
                    guard let rendered, rendered.hidden == hide else { return }
                    let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString+".png")
                    do { try rendered.png.write(to:url,options:.atomic); file = SharedFile(url:url) }
                    catch { failed = true }
                } label: { Label(prefs.t("share")+" · 1080×1350",systemImage:"square.and.arrow.up").action() }
                .disabled(rendered?.hidden != hide)
            }.onChange(of:hide,initial:true) { _,_ in render() }
                .onChange(of:prefs.language) { _,_ in render() }
                .padding().navigationTitle(prefs.t("card")).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(prefs.t("done")) { dismiss() } }
                .sheet(item:$file) { Activity(url:$0.url) }
                .alert(prefs.t("diskError"),isPresented:$failed) { Button(prefs.t("ok")) {} }
        }
    }
}
