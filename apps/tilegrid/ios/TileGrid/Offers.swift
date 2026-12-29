import SwiftUI
import Photos
import StoreKit

struct Share:View {
    @EnvironmentObject var s:Studio
    @EnvironmentObject var store:Store
    @State private var hide=true
    @State private var image:UIImage?
    @State private var share=false
    @State private var denied=false
    var t:Words { s.words }
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:16) {
                    if let image {
                        Image(uiImage:image).resizable().aspectRatio(contentMode:.fit).clipShape(RoundedRectangle(cornerRadius:18))
                    } else { ProgressView() }
                    Toggle(t("hide"),isOn:$hide).accessibilityIdentifier("hide")
                    Button(t("share")) { share=true }.buttonStyle(.borderedProminent).disabled(image==nil)
                    Button(t("photos")) { save() }.disabled(image==nil).accessibilityIdentifier("photos")
                }.padding()
            }.navigationTitle(t("share")).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(t("done")) { s.panel=nil } }
        }.task(id:hide) {
            image=nil
            let hidden=hide, pro=store.pro, u=s.unit, words=t, r=s.r
            let card=await Task.detached { Drawing.card(Geometry.compute(r),words,u,hidden,pro) }.value
            if !Task.isCancelled { image=card }
        }
        .sheet(isPresented:$share) { if let image { Activity(item:image) } }
        .alert(t("permission"),isPresented:$denied) {
            Button(t("open")) { UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!) }
            Button(t("cancel"),role:.cancel) {}
        }
    }
    func save() {
        guard let image else { return }
        Task {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-denied-test") { denied=true; return }
            #endif
            let status=await PHPhotoLibrary.requestAuthorization(for:.addOnly)
            guard status == .authorized || status == .limited else { denied=true; return }
            do {
                try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.creationRequestForAsset(from:image) }
                s.alert="saved"
            } catch { s.alert="error" }
        }
    }
}

struct Paywall:View {
    @EnvironmentObject var s:Studio
    @EnvironmentObject var store:Store
    @State private var hero:Plan?
    var t:Words { s.words }
    var body:some View {
        VStack(spacing:0) {
            ScrollView {
                ZStack(alignment:.topTrailing) {
                    Color(uiColor:Drawing.blue)
                    if let hero { MapView(p:hero,t:t,unit:s.unit,margin:30,hero:true) }
                    Button { s.panel=nil } label:{ Image(systemName:"xmark.circle.fill").font(.title).foregroundStyle(.white).padding() }.accessibilityIdentifier("close")
                }.frame(height:216)
                VStack(alignment:.leading,spacing:12) {
                    Text(t("unlock")).font(.title.bold())
                    Text(t("renewal")).font(.footnote).foregroundStyle(.secondary)
                    ViewThatFits(in:.horizontal) {
                        HStack(spacing:20) { legalLinks }
                        VStack(alignment:.leading) { legalLinks }
                    }.font(.footnote)
                    row(t("features"),t("free"),"Pro").bold()
                    row(t("room"),"1",t("unlimited"))
                    row(t("grid")+" · "+t("half")+" · "+t("third"),"✓","✓")
                    row(t("share"),"✓","✓")
                    row(t("combined"),"–","✓")
                    row(t("hole"),"–","✓")
                    row("45° · "+t("herring"),"–","✓")
                    row(t("reuse"),"–","✓")
                    row(t("pdf"),"–","✓")
                }.padding()
            }
            Divider()
            VStack(spacing:10) {
                if store.loading { ProgressView() }
                else if let product=store.product {
                    let price=product.displayPrice+" "+t("per_year")
                    if store.pro { Text("✓ "+t("unlock")+" · "+price).bold() }
                    else {
                        Button { Task { await store.buy() } } label:{
                            Text(t("subscribe")+" · "+price).bold().frame(maxWidth:.infinity).padding(6)
                        }.buttonStyle(.borderedProminent)
                    }
                } else {
                    if store.pro { Text("✓ "+t("unlock")).bold() }
                    Button(t("retry")) { Task { await store.load() } }.accessibilityIdentifier("retry")
                }
                if let status=store.status { Text(t(status)).font(.caption) }
                Button(t("restore")) { Task { await store.buy(restore:true) } }.disabled(store.loading)
            }.padding()
        }.task {
            hero=await Task.detached { Geometry.compute(Room.demos[0]) }.value
            await store.load()
        }
    }
    @ViewBuilder var legalLinks:some View {
        Button(t("privacy")) { s.panel = .privacy }.frame(minHeight:44).accessibilityIdentifier("privacy")
        Button(t("terms")) { s.panel = .terms }.frame(minHeight:44).accessibilityIdentifier("terms")
    }
    func row(_ key:String,_ free:String,_ pro:String)->some View {
        HStack {
            Text(key).frame(maxWidth:.infinity,alignment:.leading)
            Text(free).frame(maxWidth:84)
            Text(pro).foregroundStyle(.blue).frame(maxWidth:96).padding(.vertical,6).background(Color.blue.opacity(0.09))
        }.font(.subheadline)
    }
}
