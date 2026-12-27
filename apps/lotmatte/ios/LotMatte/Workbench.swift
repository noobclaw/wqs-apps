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
    @Published private(set) var loading = false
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
        await reload()
    }
    func reload() async {
        guard product == nil, !loading else { return }
        loading = true
        defer { loading = false }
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
                message = pro ? "restored" : "nothing_to_restore"
                return
            }
            if product == nil { product = try await Product.products(for:[productID]).first }
            guard let product else { message = "retry_price"; return }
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
    @Published var sharing: URL? {
        didSet { if let sharing { shareDirectory = sharing.deletingLastPathComponent() } }
    }
    private var shareDirectory: URL?
    func finishSharing() {
        sharing = nil
        if let dir = shareDirectory { try? FileManager.default.removeItem(at:dir) }
        shareDirectory = nil
        considerReview()
    }
    @Published var alert: String?
    @Published var picker = false
    @Published var language = UserDefaults.standard.string(forKey:"locale") ?? "en" {
        didSet { UserDefaults.standard.set(language,forKey:"locale") }
    }
    var job: Job? { state.jobs.first { $0.id == selected } ?? state.jobs.first }
    var ready: [Job] { state.jobs.filter { $0.stage == .ready } }
    var studio: Studio?
    let previews = PreviewCache()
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
            await Task.detached(priority:.utility) { Studio.sweepExports() }.value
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
            for i in state.jobs.indices where state.jobs[i].stage == .ready && (max(state.jobs[i].width,state.jobs[i].height) > Format.exportLimit || !FileManager.default.fileExists(atPath:disk.url(state.jobs[i].id+".png").path)) {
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
        while let idx = state.jobs.firstIndex(where: { $0.stage == .waiting }) {
            progress = state.jobs.filter { $0.stage != .waiting }.count
            let input = state.jobs[idx]
            let format = state.format
            let value = await Task.detached(priority:.userInitiated) { disk.process(input,format) }.value
            guard let index = state.jobs.firstIndex(where: { $0.id == input.id }) else {
                disk.delete(input)
                continue
            }
            guard state.jobs[index].recipe == input.recipe, format.ratio == state.format.ratio,
                  format.fill == state.format.fill else { continue }
            previews.invalidate(input.id)
            state.jobs[index] = value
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
        previews.invalidate(job.id)
        studio?.delete(job)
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
                    for sample in state.jobs where sample.sample {
                        previews.invalidate(sample.id)
                        studio.delete(sample)
                    }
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
            let dest = try Studio.exportDirectory()
            var sharingArchive = false
            defer { if !sharingArchive { try? FileManager.default.removeItem(at:dest) } }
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
                        if !item.sample { state.counted.insert(item.id) }
                    }
                    delivered.append(item.id)
                } catch {
                    if mode != .zip && PHPhotoLibrary.authorizationStatus(for:.addOnly) == .denied {
                        throw StudioError.denied
                    }
                    if let i = state.jobs.firstIndex(where:{$0.id == item.id}) { state.jobs[i].stage = .failed }
                    alert = "error_message"
                }
                try? FileManager.default.removeItem(at:file)
                progress += 1
                persist()
            }
            if let archive, !delivered.isEmpty {
                try archive.finish()
                state.counted.formUnion(state.billable(delivered))
                sharingArchive = true
                sharing = zip
            }
            if mode != .one && delivered.count >= 2 { state.batchDone = true }
            persist()
            page = .home
            if mode != .zip && alert == nil { alert = "saved" }
        } catch StudioError.denied {
            alert = "photos_denied"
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
