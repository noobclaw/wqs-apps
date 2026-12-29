import SwiftUI
import PhotosUI
import StoreKit

let languages = ["en","zh-Hant","zh-Hans","ja","ko","de","fr","es","pt-BR","it"]
let languageNames = ["English","繁體中文","简体中文","日本語","한국어","Deutsch","Français","Español","Português (Brasil)","Italiano"]
let formats = ["png","jpeg","pdf"]
let policy = URL(string:"https://bigpump.cc/privacy/")!
let laser = Color(red:226/255,green:85/255,blue:37/255)

enum Panel: String, Identifiable {
    case settings, paywall, card, export, blur, share, review, privacy
    var id: String { rawValue }
}

enum Disk {
    static let base = URL.applicationSupportDirectory.appending(path:"Roll",directoryHint:.isDirectory)
    static let cache = URL.cachesDirectory.appending(path:"Exports",directoryHint:.isDirectory)
    static let state = base.appending(path:"session.json")
    static func prepare() throws {
        for var url in [base, cache] {
            try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        }
    }
    static func url(_ frame: Frame) -> URL {
        frame.isSample ? Bundle.main.bundleURL.appending(path:frame.id+".png") : base.appending(path:frame.id)
    }
    static func load(_ frame: Frame) throws -> Raster { try Raster(url(frame)) }
    static func add(_ data: Data) throws -> Frame {
        let id = UUID().uuidString
        let file = base.appending(path:id)
        try data.write(to:file,options:.atomic)
        do {
            let image = try Raster(file)
            return Frame(id:id,width:image.w,height:image.h)
        } catch { try? FileManager.default.removeItem(at:file); throw error }
    }
    static func save(_ roll: Roll) throws {
        try JSONEncoder().encode(roll).write(to:state,options:.atomic)
    }
    static func restore() throws -> Roll { try JSONDecoder().decode(Roll.self,from:Data(contentsOf:state)) }
    static func cleanup(_ roll: Roll) {
        let keep = Set(roll.frames.map(\.id))
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at:base,includingPropertiesForKeys:nil)) ?? [] {
            if UUID(uuidString:url.lastPathComponent) != nil && !keep.contains(url.lastPathComponent) {
                try? fm.removeItem(at:url)
            }
        }
    }
    static func output(_ suffix: String) -> URL {
        cache.appending(path:"SeamRoll-\(UUID().uuidString).\(suffix)")
    }
    static func photos(_ url: URL) async throws {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-denyPhotos") { throw Failure.denied }
        #endif
        let status = await PHPhotoLibrary.requestAuthorization(for:.addOnly)
        guard status == .authorized || status == .limited else { throw Failure.denied }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL:url)
        }
    }
}

@MainActor
final class Studio: ObservableObject {
    @Published var roll = Roll()
    @Published var busy = false
    @Published var selected = 0
    @Published var seam: Int?
    @Published var panel: Panel?
    @Published var alert: String?
    @Published var lang: String {
        didSet { UserDefaults.standard.set(lang,forKey:"language") }
    }
    @Published var format = UserDefaults.standard.string(forKey:"format") ?? "png" {
        didSet { UserDefaults.standard.set(format,forKey:"format") }
    }
    @Published var usage: Usage
    private var since: Date? = Date()
    var shared: URL?
    var sharingCard = false
    private var nextAlert: String?
    private var nextReview = false
    func dismissed() {
        guard panel == nil else { return }
        if nextReview { nextReview = false; panel = .review }
        else if let nextAlert { alert = nextAlert; self.nextAlert = nil }
    }
    private func report(_ key: String) {
        if panel == nil { alert = key }
        else { nextAlert = key; panel = nil }
    }
    init() {
        let prefs = UserDefaults.standard
        lang = prefs.string(forKey:"language") ?? Bundle.preferredLocalizations(from:languages).first ?? "en"
        usage = prefs.data(forKey:"usage").flatMap { try? JSONDecoder().decode(Usage.self,from:$0) } ?? Usage()
        do {
            try Disk.prepare()
            if FileManager.default.fileExists(atPath:Disk.state.path) {
                roll = try Disk.restore()
                Disk.cleanup(roll)
            } else { demo("chat") }
            for url in try FileManager.default.contentsOfDirectory(at:Disk.cache,includingPropertiesForKeys:nil) {
                try? FileManager.default.removeItem(at:url)
            }
        } catch { alert = "failure" }
    }
    func t(_ key: String) -> String {
        let path = Bundle.main.path(forResource:lang,ofType:"lproj")
        return (path.flatMap { Bundle(path:$0) } ?? .main).localizedString(forKey:key,value:nil,table:nil)
    }
    var count: String { "\(roll.frames.count) "+t(roll.frames.count == 1 ? "frame" : "frames") }
    func save() {
        do { try Disk.save(roll) } catch { alert = "failure" }
    }
    func active(_ on: Bool) {
        let now = Date()
        if let since { usage.seconds += max(0,now.timeIntervalSince(since)) }
        since = on ? now : nil
        UserDefaults.standard.set(try? JSONEncoder().encode(usage),forKey:"usage")
    }
    func completed(_ card: Bool) {
        if card { return }
        active(true)
        let review = usage.completed(roll.isSample,at:Date())
        active(true)
        if review { nextReview = true }
    }
    func update(_ proposed: Roll, select: Int = 0) {
        guard !busy else { return }
        busy = true
        seam = nil
        Task {
            defer { busy = false }
            do {
                let result = try await Task.detached(priority:.userInitiated) {
                    var next = proposed
                    try next.match(Disk.load)
                    try Disk.save(next)
                    Disk.cleanup(next)
                    return next
                }.value
                selected = max(0,min(result.frames.count-1,select))
                roll = result
            } catch { alert = "failure" }
        }
    }
    func demo(_ name: String) {
        let wide = name == "wide"
        let frames = (0..<(wide ? 3 : 4)).map {
            Frame(id:name+String($0),width:wide ? 1230 : 720,height:wide ? 720 : 1230,isSample:true)
        }
        update(Roll(frames:frames,horizontal:wide,strip:roll.strip))
    }
    func importing(_ photos: [PhotosPickerItem],_ files: [URL]) {
        guard !busy && (!photos.isEmpty || !files.isEmpty) else { return }
        busy = true
        Task {
            do {
                let frames = try await Task.detached(priority:.userInitiated) {
                    var list = [Frame]()
                    for item in photos {
                        guard let data = try await item.loadTransferable(type:Data.self) else { throw Failure.image }
                        try autoreleasepool { list.append(try Disk.add(data)) }
                    }
                    for url in files {
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        try autoreleasepool { list.append(try Disk.add(Data(contentsOf:url))) }
                    }
                    return list
                }.value
                var next = roll.isSample ? Roll(horizontal:roll.horizontal,strip:roll.strip) : roll
                let start = next.frames.count
                next.frames += frames
                busy = false
                update(next,select:start)
            } catch { busy = false; alert = "importError" }
        }
    }
    func rearrange(_ action: String) {
        guard roll.frames.indices.contains(selected) else { return }
        var next = roll
        var index = selected
        switch action {
        case "reverse": next.frames.reverse(); index = next.frames.count-selected-1
        case "remove": next.frames.remove(at:index)
        default:
            index += action == "left" ? -1 : 1
            guard next.frames.indices.contains(index) else { return }
            next.frames.swapAt(selected,index)
        }
        update(next,select:index)
    }
    func strip(_ flag: Bool) {
        var next = roll
        next.strip = flag
        update(next,select:selected)
    }
    func edit(_ i: Int,_ field: WritableKeyPath<Seam,Int>,_ value: Int) {
        var s = roll[i]
        s.auto = false
        s[keyPath:field] = value
        roll[i] = roll.bounded(i,s)
        save()
    }
    func export(_ kind: String,save: Bool,pro: Bool,card: UIImage? = nil) {
        guard !busy else { return }
        if card == nil && !usage.allowed(roll.isSample,pro) { panel = .paywall; return }
        busy = true
        let snapshot = roll
        Task {
            defer { busy = false }
            do {
                let url = try await Task.detached(priority:.userInitiated) {
                    let url = Disk.output(kind == "jpeg" ? "jpg" : kind)
                    let engine = Exporter(roll:snapshot,load:Disk.load)
                    if let card {
                        guard let data = card.pngData() else { throw Failure.output }
                        try data.write(to:url)
                    } else {
                        switch kind {
                        case "pdf": try engine.pdf(url)
                        case "jpeg": try engine.jpeg(url)
                        default: try engine.png(url)
                        }
                    }
                    var path = url
                    var values = URLResourceValues()
                    values.isExcludedFromBackup = true
                    try path.setResourceValues(values)
                    return url
                }.value
                if save {
                    try await Disk.photos(url)
                    completed(card != nil)
                    if nextReview { panel = nil } else { report("saved") }
                } else {
                    shared = url
                    sharingCard = card != nil
                    panel = .share
                }
            } catch Failure.denied { report("denied") }
            catch { report("failure") }
        }
    }
}
