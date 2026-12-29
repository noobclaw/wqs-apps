import SwiftUI
import StoreKit
import SafariServices

struct Panels: View {
    private static let hero = Bundle.main.url(forResource:"hero",withExtension:"png")
        .flatMap { UIImage(contentsOfFile:$0.path) }
    @EnvironmentObject var s: Studio
    @EnvironmentObject var store: Store
    @Environment(\.openURL) var open
    @Environment(\.requestReview) var requestReview
    let panel: Panel
    @State private var privacy = false
    @State private var obscure = true
    @State private var card: UIImage?
    var body: some View {
        Group {
            switch panel {
            case .share:
                if let url = s.shared {
                    Share(url:url) { success in
                        if success { s.completed(s.sharingCard) }
                        s.panel = nil
                    }
                }
            case .paywall: paywall
            default:
                NavigationStack {
                    content.navigationTitle(s.t(panel.rawValue)).navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement:.confirmationAction) {
                                Button(s.t("done")) { s.panel = nil }.accessibilityIdentifier("done")
                            }
                        }
                }.presentationDetents(panel == .export || panel == .review ? [.medium,.large] : [.large])
            }
        }
        .disabled(s.busy).interactiveDismissDisabled(s.busy)
        .overlay { if s.busy { ProgressView().padding().background(.regularMaterial,in:Circle()) } }
        .sheet(isPresented:$privacy) { Policy() }
    }
    @ViewBuilder var content: some View {
        switch panel {
        case .settings: settings
        case .card: shareCard
        case .export: exports
        case .blur: bars
        case .review:
            VStack(spacing:24) {
                Text(s.t("enjoy")).font(.title2.bold())
                Button(s.t("rate")) { s.panel = nil; requestReview() }.buttonStyle(.borderedProminent)
                Button(s.t("feedback")) { open(URL(string:"mailto:lineascription@gmail.com")!); s.panel = nil }
            }
        default: EmptyView()
        }
    }
    var policyLink: some View {
        Button(s.t("privacy")) { privacy = true }
    }
    var settings: some View {
        List {
            Section {
                Picker(s.t("language"),selection:$s.lang) {
                    ForEach(languages.indices,id:\.self) { i in Text(languageNames[i]).tag(languages[i]) }
                }.pickerStyle(.navigationLink).accessibilityIdentifier("language")
                policyLink
            }
            Section {
                Picker(s.t("format"),selection:$s.format) {
                    ForEach(formats,id:\.self) { key in Text(s.t(key)).tag(key) }
                }.pickerStyle(.navigationLink)
                Toggle(s.t("crop"),isOn:Binding(get:{s.roll.strip},set:s.strip))
            }
            Section {
                Button(s.t("rate")) { open(URL(string:"itms-apps://itunes.apple.com/app/id6853164262?action=write-review")!) }
                Button(s.t(store.pro ? "active" : "unlock")) { s.panel = .paywall }.accessibilityIdentifier("unlock")
            } footer: { Text(s.t("offline")) }
        }.listStyle(.insetGrouped)
    }
    var exports: some View {
        List {
            Button { s.export(s.format == "jpeg" ? "jpeg" : "png",save:true,pro:store.pro) } label: {
                Label(s.t("save"),systemImage:"photo")
            }
            ForEach([s.format]+formats.filter { $0 != s.format },id:\.self) { key in
                Button { s.export(key,save:false,pro:store.pro) } label: {
                    Label(s.t(key+"Share"),systemImage:key == "pdf" ? "doc" : "square.and.arrow.up")
                }
            }
            Button(s.t("card")+" 1080 × 1350") { s.panel = .card }
            if !s.roll.isSample && !store.pro { Text(s.t("remaining")+" \(max(0,3-s.usage.exports))").foregroundStyle(.secondary) }
        }
    }
    var shareCard: some View {
        ScrollView {
            VStack(spacing:18) {
                if let card { Image(uiImage:card).resizable().scaledToFit().clipShape(.rect(cornerRadius:22)) }
                else { ProgressView().frame(height:280) }
                Toggle(s.t("obscure"),isOn:Binding(get:{obscure},set:{ card = nil; obscure = $0 }))
                    .accessibilityIdentifier("obscure")
                Button(s.t("save")) { s.export("png",save:true,pro:false,card:card) }
                    .disabled(card == nil).accessibilityIdentifier("save")
                Button(s.t("share")) { s.export("png",save:false,pro:false,card:card) }
                    .disabled(card == nil).buttonStyle(.borderedProminent)
            }.padding()
        }
        .task(id:obscure) {
            let engine = Exporter(roll:s.roll,load:Disk.load)
            let flag = obscure, count = s.count, made = s.t("made")
            do {
                let output = try await Task.detached { try engine.card(flag,count,made) }.value
                if !Task.isCancelled { card = output }
            } catch { if !Task.isCancelled { s.panel = nil; s.alert = "failure" } }
        }
    }
    private var selectedFrame: Frame? {
        guard s.roll.frames.indices.contains(s.selected) else { return nil }
        return s.roll.frames[s.selected]
    }
    @ViewBuilder var bars: some View {
        if let frame = selectedFrame { barEditor(frame) }
    }
    private func barEditor(_ f: Frame) -> some View {
        ScrollView {
            VStack(spacing:12) {
                FrameImage(frame:f,side:1080).aspectRatio(CGFloat(f.width)/CGFloat(f.height),contentMode:.fit).frame(maxHeight:350)
                ForEach(f.bars.indices,id:\.self) { i in
                    HStack {
                        Text(s.t("position"))
                        Slider(value:barValue(f,i,\.start),in:0...max(0.01,1-f.bars[i].size))
                    }
                    HStack {
                        Text(s.t("size"))
                        Slider(value:barValue(f,i,\.size),in:0.01...0.75)
                        Button(s.t("remove")) {
                            editBars(f) { bars in
                                guard bars.indices.contains(i) else { return }
                                bars.remove(at:i)
                            }
                        }
                    }
                }
                Button(s.t("addBar")) { editBars(f) { $0.append(Bar()) } }.buttonStyle(.borderedProminent)
            }.padding()
        }
    }
    private func editBars(_ frame: Frame,_ change: (inout [Bar])->Void) {
        guard let current = selectedFrame, current.id == frame.id,
              current.bars.count == frame.bars.count else { return }
        change(&s.roll.frames[s.selected].bars)
        s.save()
    }
    private func barValue(_ frame: Frame,_ i: Int,_ field: WritableKeyPath<Bar,Double>) -> Binding<Double> {
        Binding(get:{
            guard let current = selectedFrame, current.id == frame.id,
                  current.bars.indices.contains(i) else { return Bar()[keyPath:field] }
            return current.bars[i][keyPath:field]
        },set:{ value in
            editBars(frame) { bars in
                guard bars.indices.contains(i) else { return }
                bars[i][keyPath:field] = value
                bars[i].start = min(bars[i].start,1-bars[i].size)
            }
        })
    }
    var paywall: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text("SEAMROLL   /   PRO").font(.headline.monospaced()).foregroundStyle(laser)
                Spacer()
                Button { s.panel = nil } label: { Image(systemName:"xmark.circle.fill").font(.title) }.accessibilityIdentifier("done")
            }.padding(.horizontal)
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Text(s.t("story")).font(.system(.largeTitle,design:.serif,weight:.bold)).padding(.horizontal)
                    Text(s.t("once")).padding(.horizontal)
                    if let hero = Self.hero {
                        GeometryReader { geo in
                            Image(uiImage:hero).resizable().scaledToFill().frame(width:geo.size.width,height:210).clipped()
                                .overlay { Rectangle().fill(laser).frame(width:2) }
                                .overlay { Image(systemName:"arrow.left.and.right").padding(8).background(.regularMaterial,in:Circle()) }
                        }.frame(height:210)
                    }
                    LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:24) {
                        ForEach(["unlimited","stream","pdf","blurBars"],id:\.self) { key in
                            VStack(alignment:.leading,spacing:8) {
                                Image(systemName:["unlimited":"infinity","stream":"film","pdf":"doc","blurBars":"circle.grid.3x3.fill"][key]!).foregroundStyle(laser)
                                Text(s.t(key)).bold()
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }
                    }.padding()
                }
            }
            Divider()
            VStack(spacing:12) {
                if let message = store.message { Text(s.t(message)) }
                if store.pro { Text(s.t("active")).bold() }
                else if store.loading { ProgressView() }
                else if let product = store.product {
                    Button { Task { await store.buy(product) } } label: {
                        Text(s.t("unlock")+" · "+product.displayPrice).frame(maxWidth:.infinity).padding(.vertical,8)
                    }.buttonStyle(.borderedProminent)
                } else {
                    Button(s.t("retry")) { Task { await store.price() } }.accessibilityIdentifier("retry")
                }
                HStack {
                    Button(s.t("restore")) { Task { await store.restore() } }.disabled(store.loading)
                    Spacer()
                    policyLink
                }.font(.footnote)
            }.padding()
        }
        .padding(.top,18)
        .task { store.message = nil; await store.price() }
        .task { await store.refresh() }
    }
}

struct Policy: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url:policy) }
    func updateUIViewController(_ uiViewController: SFSafariViewController,context: Context) {}
}
struct Share: UIViewControllerRepresentable {
    let url: URL
    let finished: (Bool)->Void
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems:[url],applicationActivities:nil)
        controller.completionWithItemsHandler = { _,success,_,_ in DispatchQueue.main.async { finished(success) } }
        return controller
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController,context: Context) {}
}
