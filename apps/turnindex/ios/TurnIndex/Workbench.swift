import SwiftUI

enum Page { case home, speakers, glossary, output, settings, paywall, share }
struct Delivery: Identifiable {
    let id: URL
    let eligible: Bool
}
@MainActor final class Workbench: ObservableObject {
    @Published var library: Library
    @Published var index = 0
    @Published var page = Page.home
    var previous = Page.home
    @Published var language = UserDefaults.standard.string(forKey:"locale") ?? Bundle.main.preferredLocalizations.first ?? "en" {
        didSet { UserDefaults.standard.set(language,forKey:"locale") }
    }
    @Published var message: String?
    @Published var importing = false
    @Published var running = false
    @Published var picker = false
    @Published var sharing: Delivery?
    @Published var review = false
    private var pendingReview = false
    private var journalReadable = true
    private var pauseRequested = false
    let root = URL.applicationSupportDirectory.appendingPathComponent("TurnIndex",isDirectory:true)
    var journal: URL { root.appendingPathComponent("library.json") }
    var p: Project { library.projects[index] }
    var audio: URL { p.sample ? Bundle.main.bundleURL.appendingPathComponent(p.audio) : root.appendingPathComponent(p.audio) }
    let transport = Transport()
    init() {
        let url = Bundle.main.url(forResource:"samples",withExtension:"json")!
        library = Library(projects:try! JSONDecoder().decode([Project].self,from:Data(contentsOf:url)))
        do {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            var folder = root
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try? folder.setResourceValues(attributes)
            if FileManager.default.fileExists(atPath:journal.path) {
                library = try Library.read(journal)
                index = library.projects.firstIndex { !$0.complete } ?? 0
            } else { try library.save(journal) }
        } catch { journalReadable = false; message = "error_message" }
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of:"-locale"), args.indices.contains(i+1) { language = args[i+1] }
        #endif
    }
    func t(_ key:String) -> String {
        guard let path = Bundle.main.path(forResource:language,ofType:"lproj") else { return key }
        return Bundle(path:path)?.localizedString(forKey:key,value:nil,table:nil) ?? key
    }
    @discardableResult func update(_ edit:(inout Library)->Void) -> Bool {
        guard journalReadable else { message = "error_message"; return false }
        var next = library
        edit(&next)
        do { try next.save(journal); library = next; return true }
        catch { message = "error_message"; return false }
    }
    func edit(_ change:(inout Project)->Void) {
        update { lib in change(&lib.projects[index]); lib.projects[index].edited = true }
    }
    func paywall() { previous = page; page = .paywall }
    func open(_ source:URL, pro:Bool) async {
        guard !running && !importing else { return }
        importing = true
        defer { importing = false }
        do {
            let root = root
            var item = try await Task.detached { try LocalAudio.copy(source,to:root) }.value
            for i in item.speakers.indices { item.speakers[i].name = t("speaker")+" \(i+1)" }
            let allowed = library.permits(item.duration,pro:pro)
            guard allowed && update({ $0.projects.insert(item,at:0) }) else {
                try? FileManager.default.removeItem(at:root.appendingPathComponent(item.audio))
                if !allowed { paywall() }
                return
            }
            transport.stop()
            index = 0
            importing = false
            await resume()
        } catch { message = "error_message" }
    }
    func pause() { pauseRequested = true }
    func resume() async {
        guard !running && !p.complete else { return }
        running = true
        pauseRequested = false
        defer { running = false }
        let recognize = await LocalAudio.authorization()
        do {
            while !p.complete && !pauseRequested {
                let item = try await LocalAudio.chunk(p,url:audio,recognize:recognize)
                guard update({ $0.projects[index] = item }) else { break }
            }
        } catch { message = "error_message" }
    }
    func send(_ format:String, image:UIImage? = nil) {
        do {
            let data: Data
            switch format {
            case "png":
                guard let bytes = image?.pngData() else { throw CocoaError(.fileWriteUnknown) }
                data = bytes
            case "docx": data = Export.docx(p)
            case "all","zip": data = try Export.backup(format=="all" ? library.projects : [p],rules:library.rules)
            default: data = Data(p.transcript(markdown:format=="md").utf8)
            }
            let name = format=="all" ? "TurnIndex-Backup.zip" : "TurnIndex."+format
            let url = URL.temporaryDirectory.appendingPathComponent(name)
            try data.write(to:url,options:.atomic)
            sharing = Delivery(id:url,eligible:format != "png" && !p.sample && p.edited && p.complete)
        } catch { message = "error_message" }
    }
    func delivered(_ success:Bool, eligible:Bool) {
        pendingReview = success && eligible
        sharing = nil
    }
    func afterShare() {
        let now = Date().timeIntervalSince1970
        if library.review(now,completed:pendingReview,blocked:message != nil || sharing != nil || page == .paywall || running || importing) {
            review = update { $0.last = now }
        }
        pendingReview = false
    }
}
