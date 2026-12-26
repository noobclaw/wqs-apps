import SwiftUI
import AVFoundation
import StoreKit
import PhotosUI
import UniformTypeIdentifiers

let productID = "com.qunsheng.trackcrate.pro_unlock"
let languages = ["en","zh-Hant","zh-Hans","ja","ko","de","fr","es","pt-BR","it"]
let languageNames=[
    "en":"English", "zh-Hant":"繁體中文", "zh-Hans":"简体中文", "ja":"日本語",
    "ko":"한국어", "de":"Deutsch", "fr":"Français", "es":"Español",
    "pt-BR":"Português (Brasil)", "it":"Italiano"
]
let privacyURL=URL(string:"https://bigpump.cc/privacy/")!
let hero = Bundle.main.url(forResource: "jack_hero", withExtension: "png").flatMap { UIImage(contentsOfFile: $0.path) }
@MainActor final class Store: ObservableObject {
    @Published var pro = false
    @Published var product: Product?
    @Published var message: String?
    @Published var busy = false
    private var observer: Task<Void,Never>?

    func start() async {
        guard observer == nil else { return }
        observer = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                if case .verified(let t) = result, t.productID == productID {
                    await self?.refresh()
                    await t.finish()
                }
            }
        }
        await refresh()
        product = try? await Product.products(for:[productID]).first
    }
    func refresh() async {
        var owned = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == productID, t.revocationDate == nil { owned = true }
        }
        pro = owned
    }
    func purchase(restore: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            if restore {
                try await AppStore.sync()
                await refresh()
                if !pro { message = "error_message" }
                return
            }
            if product == nil { product = try await Product.products(for:[productID]).first }
            guard let product else { throw Failure.invalid }
            switch try await product.purchase() {
            case .success(.verified(let t)) where t.productID == productID && t.revocationDate == nil:
                pro = true
                await t.finish()
            case .userCancelled: break
            case .pending: message = "pending"
            default: message = "error_message"
            }
        } catch { message = "error_message" }
    }

}
enum Page:String {case deck,inspector,settings,paywall,share}
struct VideoFile:Transferable {
    let url:URL
    static var transferRepresentation:some TransferRepresentation {
        FileRepresentation(importedContentType:.movie) { file in
            let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+"."+file.file.pathExtension)
            try FileManager.default.copyItem(at:file.file,to:url)
            return VideoFile(url:url)
        }
    }
}
struct Shared:Identifiable {let id=UUID();let files:[URL]}
struct Activity:UIViewControllerRepresentable {
    let shared:Shared
    var complete:(Bool)->Void
    func makeUIViewController(context:Context)->UIActivityViewController {
        let controller=UIActivityViewController(activityItems:shared.files,applicationActivities:nil)
        controller.completionWithItemsHandler={_,success,_,_ in complete(success)}
        return controller
    }
    func updateUIViewController(_ uiViewController:UIActivityViewController,context:Context){}
}

struct MediaKey:Hashable {
    let url:URL
    let trackIndex:Int
    var cacheKey:NSString { "\(trackIndex):\(url.path)" as NSString }
}

@MainActor final class Studio:ObservableObject {
    @Published var batch=Batch()
    @Published var page=Page.deck
    @Published var busy=false
    @Published var working:Int?
    @Published var inspect=0
    @Published var shared:Shared?
    @Published var error=false
    @Published var prompt=false
    @Published var playing=false
    @Published var hideFilenames=true
    @Published private(set) var preview=[Double]()
    private let waveforms=NSCache<NSString,NSArray>()
    let thumbnails=NSCache<NSString,UIImage>()

    init() {
        waveforms.countLimit=64
        thumbnails.countLimit=32
    }

    func mediaKey(_ item:Item)->MediaKey {
        MediaKey(url:item.input(root),trackIndex:item.index)
    }

    func loadPreview(_ key:MediaKey?) async {
        stop()
        guard let key else {preview=[];return}
        if let cached=waveforms.object(forKey:key.cacheKey) as? [Double] {
            preview=cached
            return
        }
        preview=[]
        let peaks=await Task.detached {Engine.preview(key.url,key.trackIndex)}.value
        if !peaks.isEmpty {waveforms.setObject(peaks as NSArray,forKey:key.cacheKey)}
        if !Task.isCancelled {preview=peaks}
    }

    @Published var language=UserDefaults.standard.string(forKey:"language") ?? Bundle.main.preferredLocalizations.first ?? "en"
    let root=URL.applicationSupportDirectory.appendingPathComponent("Audio")
    let started=Date()
    private var player:AVPlayer?
    private var observer:NSObjectProtocol?
    private var reviewEligible=false
    func l(_ key:String)->String {
        let path=Bundle.main.path(forResource:language,ofType:"lproj")
        return (path.flatMap {Bundle(path:$0)} ?? .main).localizedString(forKey:key,value:nil,table:nil)
    }
    func save() {
        do {try batch.save(root)} catch {self.error=true}
    }
    func start() async {
        guard !busy else {return}
        busy=true
        defer {busy=false}
        let base=root
        do {
            batch=try await Task.detached {
                let fm=FileManager.default
                try fm.createDirectory(at:base,withIntermediateDirectories:true)
                try? fm.removeItem(at:base.appendingPathComponent("Exports"))
                if fm.fileExists(atPath:base.appendingPathComponent("queue.json").path) {return try Batch.load(base)}
                var b=Batch()
                for i in 0...2 {
                    guard let source=Bundle.main.url(forResource:"sample\(i)",withExtension:"mp4") else {throw Failure.invalid}
                    let target=base.appendingPathComponent(source.lastPathComponent)
                    if !fm.fileExists(atPath:target.path) {try fm.copyItem(at:source,to:target)}
                    b.items.append(Item.read(target,["Alpine Lake.mp4","Violet Ridge.mp4","Coastline.mp4"][i]))
                }
                try b.save(base)
                return b
            }.value
        } catch {self.error=true}
    }

    func add(_ urls:[URL],photos:[PhotosPickerItem]=[]) async {
        guard !busy else {return}
        busy=true
        defer {busy=false;save()}
        var added=[Item]()
        let base=root
        for i in 0..<(urls.count+photos.count) {
            do {
                let url:URL
                if i<urls.count {url=urls[i]}
                else {
                    guard let file=try await photos[i-urls.count].loadTransferable(type:VideoFile.self) else {throw Failure.invalid}
                    url=file.url
                }
                let item=try await Task.detached {
                    let access=url.startAccessingSecurityScopedResource()
                    defer {if access {url.stopAccessingSecurityScopedResource()}}
                    guard url.isFileURL else {throw Failure.invalid}
                    let copy=base.appendingPathComponent(UUID().uuidString+"."+url.pathExtension)
                    try FileManager.default.copyItem(at:url,to:copy)
                    return Item.read(copy,url.lastPathComponent)
                }.value
                if i>=urls.count {try? FileManager.default.removeItem(at:url)}
                added.append(item)
            } catch {self.error=true}
        }
        if !added.isEmpty {
            for i in batch.items.indices {batch.items[i].selected=false}
            batch.items += added
        }
    }
    func run(pro:Bool,retry:Bool=false) {
        guard !busy else {return}
        if !pro && batch.left==0 {page = .paywall;return}
        busy=true
        stop()
        let initial=batch,base=root
        DispatchQueue.global(qos:.userInitiated).async {
            var b=initial
            do {
                let all=try b.run(base,pro:pro,retry:retry,update:{ state,i in
                    DispatchQueue.main.async { self.batch=state;self.working=i }
                })
                let final=b
                DispatchQueue.main.async {
                    self.batch=final
                    self.busy=false
                    self.working=nil
                    if !all {self.page = .paywall}
                    else if let i=final.items.firstIndex(where:{$0.selected && $0.report != nil}) {
                        self.inspect=i
                        self.page = .inspector
                    }
                }
            } catch {
                DispatchQueue.main.async { self.busy=false;self.working=nil;self.error=true }
            }
        }
    }
    func export(_ zip:Bool) async {
        busy=true
        defer {busy=false}
        let b=batch,base=root
        do {
            let urls=try await Task.detached {
                let files=try b.exports(base)
                return zip ? [try Archive.zip(files)] : files
            }.value
            reviewEligible=b.selection.allSatisfy {$0.report != nil}
            shared=Shared(files:urls)
        } catch {self.error=true}
    }
    func finished(_ success:Bool) {
        defer {reviewEligible=false}
        let prefs=UserDefaults.standard
        let now=Date().timeIntervalSince1970
        if success && reviewEligible && Batch.shouldReview(elapsed:-started.timeIntervalSinceNow,since:now-prefs.double(forKey:"review"),error:error || batch.items.contains(where:{$0.failed}),busy:busy,paywall:page == .paywall) {
            prefs.set(now,forKey:"review")
            prompt=true
        }
    }
    func stop() {
        player?.pause()
        player=nil
        if let observer {NotificationCenter.default.removeObserver(observer)}
        observer=nil
        playing=false
    }
    func play(_ row:Item) {
        if playing {stop();return}
        let asset=AVURLAsset(url:row.input(root))
        let tracks=asset.tracks(withMediaType:.audio)
        guard tracks.indices.contains(row.index) else {error=true;return}
        let comp=AVMutableComposition()
        let src=tracks[row.index]
        do {
            try comp.addMutableTrack(withMediaType:.audio,preferredTrackID:kCMPersistentTrackID_Invalid)?.insertTimeRange(src.timeRange,of:src,at:.zero)
            let item=AVPlayerItem(asset:comp)
            player=AVPlayer(playerItem:item)
            observer=NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:item,queue:.main){[weak self] _ in Task {@MainActor in self?.stop()}}
            player?.play()
            playing=true
        } catch {self.error=true}
    }
}
