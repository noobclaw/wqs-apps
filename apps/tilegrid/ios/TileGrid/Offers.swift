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
                    Text("TileGrid Pro").font(.largeTitle.bold())
                    Text(t("once")).foregroundStyle(.secondary)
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
                if store.pro { Text("✓ TileGrid Pro").bold() }
                else if store.loading { ProgressView() }
                else if let product=store.product {
                    Button { Task { await store.buy() } } label:{
                        Text(t("unlock")+" · "+product.displayPrice).bold().frame(maxWidth:.infinity).padding(6)
                    }.buttonStyle(.borderedProminent)
                } else { Button(t("retry")) { Task { await store.load() } }.accessibilityIdentifier("retry") }
                if store.failed { Text(t("error")).font(.caption) }
                Button(t("restore")) { Task { await store.buy(restore:true) } }.disabled(store.loading)
                Button(t("privacy")) { s.panel = .privacy }.font(.footnote)
            }.padding()
        }.task {
            hero=await Task.detached { Geometry.compute(Room.demos[0]) }.value
            await store.load()
        }
    }
    func row(_ key:String,_ free:String,_ pro:String)->some View {
        HStack {
            Text(key).frame(maxWidth:.infinity,alignment:.leading)
            Text(free).frame(maxWidth:84)
            Text(pro).foregroundStyle(.blue).frame(maxWidth:96).padding(.vertical,6).background(Color.blue.opacity(0.09))
        }.font(.subheadline)
    }
}
