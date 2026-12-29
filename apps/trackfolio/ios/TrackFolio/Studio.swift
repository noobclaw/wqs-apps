import SwiftUI
import StoreKit
import UniformTypeIdentifiers

let policy = URL(string: "https://bigpump.cc/privacy/")!
let languages = ["en", "zh-Hant", "zh-Hans", "ja", "ko", "de", "fr", "es", "pt-BR", "it"]
let languageNames = [
    "English", "繁體中文", "简体中文", "日本語", "한국어", "Deutsch", "Français", "Español", "Português (Brasil)", "Italiano",
]

enum Page: String, Identifiable {
    case library, merge, settings, card, pro, mark, rename, privacy
    var id: String { rawValue }
}
struct OutputFile: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var url: URL
    init(_ url: URL) { self.url = url }
    init(configuration: ReadConfiguration) throws { throw Failure.invalid }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: url, options: .immediate)
    }
}

@MainActor
final class Studio: ObservableObject {
    @Published var items = [Track]()
    @Published var stats: Analysis?
    @Published var tab = 0
    @Published var detent = 1
    @Published var mode = 0
    @Published var index = 0
    @Published var from = 0
    @Published var to = 1
    @Published var keep = true
    @Published var busy = false
    @Published var picking = false
    @Published var writing = false
    @Published var review = false
    @Published var page: Page?
    @Published var message = ""
    @Published var language: String { didSet { prefs.set(language, forKey: "language") } }
    @Published var imperial: Bool { didSet { prefs.set(imperial, forKey: "imperial") } }
    @Published var limits: Limits
    var unit: Units { Units(imperial: imperial) }
    @Published var focus: Int?
    var target: Track?
    var restoring = false
    var output: OutputFile?
    var exporting: Track?
    let prefs = UserDefaults.standard
    private var activeSince: Double?
    private let vault = Vault(root: URL.applicationSupportDirectory.appendingPathComponent("Library"))
    var now: Double { Date().timeIntervalSince1970 }

    init() {
        let d = UserDefaults.standard
        let defaultLocale = Bundle.preferredLocalizations(from: languages).first ?? "en"
        language = d.string(forKey: "language") ?? defaultLocale
        imperial = d.bool(forKey: "imperial")
        let installed = d.object(forKey: "installed") as? Double ?? Date().timeIntervalSince1970
        d.set(installed, forKey: "installed")
        limits = Limits(
            used: d.integer(forKey: "used"), installed: installed, active: d.double(forKey: "active"),
            reviewed: d.double(forKey: "reviewed"))
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-ui") {
                language = "en"; imperial = false
                if ProcessInfo.processInfo.arguments.contains("-empty") { return }
            }
        #endif
        let first = !d.bool(forKey: "seeded")
        let selected = d.string(forKey: "selected")
        update { vault, _ in
            try FileManager.default.createDirectory(at: URL.cachesDirectory, withIntermediateDirectories: true)
            try Vault.exclude(URL.cachesDirectory)
            for name in ["Cards", "Exports"] {
                try? FileManager.default.removeItem(at: URL.cachesDirectory.appendingPathComponent(name))
            }
            var tracks = try vault.load()
            if first {
                for (number, file) in samples.enumerated() {
                    guard let url = Bundle.main.url(forResource: file, withExtension: nil) else {
                        throw Failure.invalid
                    }
                    let data = try Data(contentsOf: url)
                    var t = try RouteReader.parse(data)
                    if tracks.contains(where: { $0.isSample && $0.name == t.name }) { continue }
                    t.id = "00000031-0000-4000-8000-00000000000" + String(number)
                    t.isSample = true
                    try vault.save(t, raw: data)
                    tracks.append(t)
                }
            }
            if let i = tracks.firstIndex(where: { $0.id == selected }) {
                let t = tracks.remove(at: i); tracks.insert(t, at: 0)
            }
            return tracks
        }
    }
    func l(_ key: String) -> String {
        let path = Bundle.main.path(forResource: language, ofType: "lproj")
        let bundle = path.flatMap { Bundle(path: $0) } ?? Bundle.main
        return bundle.localizedString(forKey: key, value: nil, table: nil)
    }
    func active(_ value: Bool) {
        if let start = activeSince {
            limits.active += max(0, now - start); prefs.set(limits.active, forKey: "active")
        }
        activeSince = value ? now : nil
    }
    private func update(_ work: @escaping (Vault, [Track]) throws -> [Track]) {
        guard !busy else { return }
        busy = true
        let old = items, storage = vault
        Task {
            defer { busy = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    () throws -> ([Track], Analysis?) in
                    let list = try work(storage, old)
                    try storage.index(list)
                    return (list, list.first.map(Analysis.init))
                }.value
                items = result.0; stats = result.1
                prefs.set(true, forKey: "seeded")
                prefs.set(items.first?.id, forKey: "selected")
                from = 0; to = (items.first?.points.count ?? 2) - 1; index = to / 2
                focus = nil; keep = true; tab = 0; detent = 1
            } catch { message = "error_file" }
        }
    }
    func select(_ t: Track) {
        page = nil
        update { _, old in [t] + old.filter { $0.id != t.id } }
    }
    func save(_ tracks: [Track]) {
        page = nil
        update { vault, old in
            for t in tracks { try vault.save(t) }
            return tracks + old.filter { item in !tracks.contains { $0.id == item.id } }
        }
    }
    func delete(_ t: Track) {
        page = nil
        update { vault, old in
            try vault.remove(t)
            return old.filter { $0.id != t.id }
        }
    }
    private var pendingPicker = false
    private var waitingForExportDismissal = false
    func pick(_ zip: Bool = false) {
        restoring = zip
        if page == nil { picking = true } else { pendingPicker = true; page = nil }
    }
    func dismissed() {
        if pendingPicker { pendingPicker = false; picking = true }
        if waitingForExportDismissal {
            waitingForExportDismissal = false
            if output != nil { writing = true }
        }
    }
    func receive(_ url: URL) {
        let zip = restoring
        update { vault, old in
            guard url.isFileURL else { throw Failure.invalid }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= (zip ? 512 : 96) << 20 else { throw Failure.invalid }
            let copy = URL.cachesDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: copy) }
            try Vault.atomicWrite(Data(contentsOf: url), to: copy)
            let data = try Data(contentsOf: copy, options: .mappedIfSafe)
            if zip { return try vault.restore(data, existing: old) }
            let filename = url.lastPathComponent
            let stem = filename[..<(filename.lastIndex(of: ".") ?? filename.endIndex)]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let t = try RouteReader.parse(data, name: stem.isEmpty ? "TrackFolio" : stem)
            try vault.save(t, raw: data)
            return [t] + old
        }
    }
    func export(_ format: String, pro: Bool) {
        let track = format == "zip" ? nil : items.first
        if let t = track, !limits.allowed(t.isSample, pro) { page = .pro; return }
        let storage = vault
        output = nil
        waitingForExportDismissal = page != nil
        page = nil; busy = true
        Task {
            defer { busy = false }
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    let folder = URL.cachesDirectory.appendingPathComponent("Exports")
                    let name = (track?.name ?? "TrackFolio").replacingOccurrences(of: "/", with: "-")
                    let u = folder.appendingPathComponent(String(name.prefix(50)) + "." + format)
                    let bytes = try track?.export(kml: format == "kml") ?? storage.backup()
                    try Vault.atomicWrite(bytes, to: u)
                    try Vault.exclude(folder); try Vault.exclude(u)
                    return u
                }.value
                output = OutputFile(url); exporting = track
                if !waitingForExportDismissal { writing = true }
            } catch { message = "error_file" }
        }
    }
    func handleFileError(_ error: Error) {
        if (error as? CocoaError)?.code == .userCancelled { return }
        message = "error_file"
    }
    func completed(_ result: Result<URL, Error>, pro: Bool) {
        if case .failure(let error) = result { handleFileError(error); return }
        guard let t = exporting else { message = "saved"; return }
        active(true)
        let time = now
        review = limits.complete(success: true, sample: t.isSample, pro: pro, now: time)
        prefs.set(limits.used, forKey: "used"); prefs.set(limits.reviewed, forKey: "reviewed")
        if !review { message = "saved" }
    }
}

@MainActor
final class Store: ObservableObject {
    static let sku = "com.qunsheng.trackfolio.pro_unlock"
    @Published var product: Product?
    @Published var loading = true
    @Published var pro = false
    @Published var processing = false
    @Published var status = ""
    private var listener: Task<Void, Never>?
    init() {
        listener = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update, transaction.productID == Store.sku {
                    await transaction.finish()
                    await self?.refresh()
                }
            }
        }
        Task {
            await refresh(); await load()
        }
    }
    deinit { listener?.cancel() }
    func refresh() async {
        var owned = false
        for await item in Transaction.currentEntitlements {
            if case .verified(let t) = item, t.productID == Self.sku, t.revocationDate == nil { owned = true }
        }
        pro = owned
    }
    func load() async {
        loading = true
        defer { loading = false }
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-noPrice") { product = nil; return }
        #endif
        product = try? await Product.products(for: [Self.sku]).first
    }
    func transact(restore: Bool) async {
        guard !processing else { return }
        processing = true; status = ""
        defer { processing = false }
        do {
            if restore {
                try await AppStore.sync()
            } else if let product {
                switch try await product.purchase() {
                case .success(.verified(let t)) where t.productID == Self.sku: await t.finish()
                case .userCancelled: return
                case .pending: status = "pending"; return
                default: throw Failure.invalid
                }
            }
            await refresh()
            status = pro ? "owned" : "none_found"
        } catch { status = "unavailable" }
    }
}
