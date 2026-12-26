import UniformTypeIdentifiers
import SwiftUI
import PhotosUI
import StoreKit

let productID = "com.qunsheng.lotmatte.pro_unlock"
let privacyURL = URL(string:"https://bigpump.cc/privacy/")!
let languages = ["en","zh-Hant","zh-Hans","ja","ko","de","fr","es","pt-BR","it"]
let nativeNames = ["English","繁體中文","简体中文","日本語","한국어","Deutsch","Français","Español","Português (Brasil)","Italiano"]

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
            guard let product else { throw StudioError.denied }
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

enum Page { case home, settings, share, paywall, refine, output }
enum Delivery { case one, photos, zip }

@MainActor final class Workbench: ObservableObject {
    @Published var state = Session()
    @Published var selected = ""
    @Published var page = Page.home
    @Published var prior = Page.home
    @Published var progress = 0
    @Published var busy = false
    @Published var inspecting = 0
    @Published var sharing: URL?
    @Published var alert: String?
    @Published var picker = false
    @Published var language = UserDefaults.standard.string(forKey:"locale") ?? "en" {
        didSet { UserDefaults.standard.set(language,forKey:"locale") }
    }
    var job: Job? { state.jobs.first { $0.id == selected } ?? state.jobs.first }
    var ready: [Job] { state.jobs.filter { $0.stage == .ready } }
    var studio: Studio?
    private var started = false

    func t(_ key: String) -> String {
        guard let path = Bundle.main.path(forResource:language,ofType:"lproj") else { return key }
        return Bundle(path:path)?.localizedString(forKey:key,value:nil,table:nil) ?? key
    }
    func persist() {
        do { try studio?.persist(state) } catch { alert = "error_message" }
    }
    func launch() async {
        guard !started else { return }
        started = true
        var root = URL.applicationSupportDirectory.appendingPathComponent("Studio")
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-studioTest") {
            root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            if let key = args.firstIndex(of:"-locale") { language = args[key+1] }
        }
        #endif
        do {
            let disk = try Studio(root)
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try root.setResourceValues(attributes)
            let fresh = !FileManager.default.fileExists(atPath:disk.url("queue.json").path)
            studio = disk
            state = try disk.load()
            if fresh {
                for i in 0..<3 {
                    guard let file = Bundle.main.url(forResource:"sample\(i)",withExtension:"png") else { throw StudioError.image }
                    state.jobs.append(try disk.add(file,name:file.lastPathComponent,sample:true))
                }
            }
            selected = state.jobs.first?.id ?? ""
            for i in state.jobs.indices where !FileManager.default.fileExists(atPath:disk.url(state.jobs[i].id+".png").path) && state.jobs[i].stage == .ready {
                state.jobs[i].stage = .waiting
            }
            persist()
            await run()
        } catch { alert = "error_message" }
    }
    func run() async {
        guard !busy, let disk = studio else { return }
        busy = true
        defer { busy = false }
        let format = state.format
        progress = state.jobs.filter { $0.stage != .waiting }.count
        for i in state.jobs.indices where state.jobs[i].stage == .waiting {
            let input = state.jobs[i]
            let value = await Task.detached(priority:.userInitiated) { disk.process(input,format) }.value
            state.jobs[i] = value
            progress += 1
            persist()
        }
    }
    func reprocess(failedOnly: Bool = false) {
        for i in state.jobs.indices where !failedOnly || state.jobs[i].stage == .failed { state.jobs[i].stage = .waiting }
        persist()
        Task { await run() }
    }
    func apply(_ recipe: Recipe, all: Bool) {
        for i in state.jobs.indices {
            if state.jobs[i].id == selected { state.jobs[i].recipe = recipe }
            else if all {
                state.jobs[i].recipe.feather = recipe.feather
                state.jobs[i].recipe.halo = recipe.halo
            } else { continue }
            state.jobs[i].stage = .waiting
        }
        page = .home
        persist()
        Task { await run() }
    }
    func remove() {
        guard let job else { return }
        state.jobs.removeAll { $0.id == job.id }
        selected = state.jobs.first?.id ?? ""
        persist()
        if let studio {
            for suffix in ["",".png","-thumb.png"] { try? FileManager.default.removeItem(at:studio.url(job.id+suffix)) }
        }
        page = .home
    }
    func receive(_ results: [PHPickerResult]) async {
        guard let studio, !results.isEmpty else { return }
        busy = true
        var first = true
        for result in results {
            let provider = result.itemProvider
            let name = provider.suggestedName ?? "Photo"
            let new: Job? = await withCheckedContinuation { cont in
                provider.loadFileRepresentation(forTypeIdentifier:UTType.image.identifier) { url,_ in
                    cont.resume(returning:url.flatMap { try? studio.add($0,name:name) })
                }
            }
            if let new {
                if first {
                    state.jobs.removeAll(where:{ $0.sample })
                    selected = new.id
                    first = false
                }
                state.jobs.append(new)
                persist()
            } else { alert = "error_message" }
        }
        busy = false
        await run()
    }
    func export(_ mode: Delivery, pro: Bool) async {
        guard !busy, let disk = studio else { return }
        let items = mode == .one ? ready.filter { $0.id == selected } : ready
        guard !items.isEmpty else { return }
        guard state.permits(items.map(\.id),pro:pro) else { prior = page; page = .paywall; return }
        busy = true
        progress = 0
        defer { busy = false }
        do {
            if mode != .zip {
                let access = await PHPhotoLibrary.requestAuthorization(for:.addOnly)
                guard access == .authorized || access == .limited else { throw StudioError.denied }
            }
            let dest = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at:dest,withIntermediateDirectories:true)
            let zip = dest.appendingPathComponent("LotMatte.zip")
            let archive = mode == .zip ? try Archive(zip) : nil
            let format = state.format
            var delivered = [String]()
            for (index,item) in items.enumerated() {
                let file = dest.appendingPathComponent(format.name(index+1))
                do {
                    try await Task.detached(priority:.userInitiated) {
                        try disk.export(item,format,to:file)
                        try archive?.add(file)
                    }.value
                    if mode != .zip {
                        try await PHPhotoLibrary.shared().performChanges {
                            PHAssetCreationRequest.forAsset().addResource(with:.photo,fileURL:file,options:nil)
                        }
                        state.counted.insert(item.id)
                    }
                    delivered.append(item.id)
                } catch {
                    if let i = state.jobs.firstIndex(where:{$0.id == item.id}) { state.jobs[i].stage = .failed }
                    alert = "error_message"
                }
                try? FileManager.default.removeItem(at:file)
                progress += 1
                persist()
            }
            if let archive, !delivered.isEmpty {
                try archive.finish()
                state.counted.formUnion(delivered)
                sharing = zip
            }
            if mode != .one && delivered.count >= 2 { state.batchDone = true }
            persist()
            page = .home
            if mode != .zip && alert == nil { alert = "saved" }
        } catch { alert = "error_message" }
    }
    func considerReview() {
        if state.review(now:Date(),blocked:busy || page != .home || sharing != nil || alert != nil || state.jobs.contains { $0.stage == .failed }) {
            state.last = Date()
            persist()
            alert = "review_request"
        }
    }
}

struct ImportPicker: UIViewControllerRepresentable {
    let owner: Workbench
    func makeCoordinator() -> Coordinator { Coordinator(owner) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 0
        config.selection = .ordered
        let picker = PHPickerViewController(configuration:config)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}
    @MainActor final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let owner: Workbench
        init(_ owner: Workbench) { self.owner = owner }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            owner.picker = false
            Task { await owner.receive(results) }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems:[file],applicationActivities:nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
