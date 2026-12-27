import PDFKit
import StoreKit
import SwiftUI

@MainActor final class Workspace: ObservableObject {
    @Published private(set) var drafts: [Draft] = []
    @Published private(set) var ledger = Ledger()
    @Published private(set) var vault = Vault(profiles: [Profile(name: localized("personal"))])
    @Published var error: String?
    @Published var busy = false
    @Published var language = Languages.current {
        didSet { UserDefaults.standard.set(language, forKey: "language") }
    }
    let root: URL
    private var ledgerFile: URL { root.appendingPathComponent("ledger.json") }
    private var vaultFile: URL { root.appendingPathComponent("vault.json") }
    private func file(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString + ".draft") }
    func source(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString + ".pdf") }
    func draft(_ id: UUID) -> Draft? { drafts.first { $0.id == id } }
    private(set) var available = false

    init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("FormDock")) {
        root = directory
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            var folder = root
            var attributes = URLResourceValues()
            attributes.isExcludedFromBackup = true
            try folder.setResourceValues(attributes)
            let fresh = !fm.fileExists(atPath: ledgerFile.path)
            if !fresh { ledger = try Disk.load(Ledger.self, ledgerFile) }
            if fm.fileExists(atPath: vaultFile.path) {
                vault = try Disk.load(Vault.self, vaultFile)
                try vault.validate()
            } else {
                try vault.save(to: vaultFile)
            }
            for url in try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            where url.pathExtension == "draft" {
                do { drafts.append(try Disk.load(Draft.self, url)) } catch { self.error = localized("damaged") }
            }
            drafts.sort { $0.updated > $1.updated }
            if fresh {
                if drafts.isEmpty { _ = try add(Demo.pdf(), name: Demo.name, demo: true) }
                try Disk.save(ledger, to: ledgerFile)
            }
            available = true
        } catch { self.error = localized("damaged") }
    }

    @discardableResult
    func add(_ data: Data, name: String, demo: Bool = false) throws -> Draft {
        let draft = try Self.persist(data, name: name, demo: demo, root: root)
        drafts.insert(draft, at: 0)
        return draft
    }

    func importPDF(_ url: URL) async throws -> Draft {
        let directory = root
        let draft = try await Task.detached(priority: .userInitiated) {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            return try Self.persist(data, name: url.lastPathComponent, demo: false, root: directory)
        }.value
        drafts.insert(draft, at: 0)
        return draft
    }

    nonisolated private static func persist(_ data: Data, name: String, demo: Bool, root: URL) throws -> Draft {
        var draft = try PDFEngine.inspect(data, name: name)
        if demo {
            draft.fields = Demo.seed()
            draft.page = 3
            draft.demo = true
        }
        let url = root.appendingPathComponent(draft.id.uuidString + ".pdf")
        try Disk.protect(data, at: url)
        do { try Disk.save(draft, to: root.appendingPathComponent(draft.id.uuidString + ".draft")) } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        return draft
    }

    @discardableResult
    func commit(_ draft: Draft) -> Bool {
        guard let index = drafts.firstIndex(where: { $0.id == draft.id }) else { return false }
        var next = draft
        if drafts[index].fields != next.fields { next.verified = false }
        next.updated = Date()
        do {
            try Disk.save(next, to: file(next.id))
            drafts.remove(at: index)
            drafts.insert(next, at: 0)
            return true
        } catch {
            self.error = localized("saveError")
            return false
        }
    }

    func remove(_ draft: Draft) {
        do {
            try FileManager.default.removeItem(at: file(draft.id))
            drafts.removeAll { $0.id == draft.id }
            try FileManager.default.removeItem(at: source(draft.id))
        } catch { self.error = localized("saveError") }
    }

    func save(_ next: Vault) throws {
        try next.save(to: vaultFile)
        vault = next
    }

    func restore(_ data: Data) throws { vault = try Vault.restore(data, to: vaultFile) }

    func backupCopy() throws -> URL {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let copy = folder.appendingPathComponent("FormDock-Vault.json")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            try fm.copyItem(at: vaultFile, to: copy)
            return copy
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }

    func export(_ draft: Draft, pro: Bool) async throws -> URL {
        guard available, !busy, ledger.allowed(draft.id, pro: pro) else { throw Failure.limit }
        busy = true
        defer { busy = false }
        let original = source(draft.id)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var stem = (draft.name as NSString).deletingPathExtension
        while stem.utf8.count > 235 { stem.removeLast() }
        let name = stem + "-signed.pdf"
        let output = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try await Task.detached(priority: .userInitiated) {
                try PDFEngine.flatten(draft, source: original, to: output)
            }.value
            var next = ledger
            try next.record(draft.id, pro: pro, file: ledgerFile) {
                // flatten already verified the file on the worker. Only charge the exported revision.
                guard self.draft(draft.id) == draft else { throw Failure.damaged }
            }
            ledger = next
            var finished = draft
            finished.verified = true
            // Once verified and counted, keep the PDF available even if the status write fails.
            _ = commit(finished)
            return output
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    func requestRating() -> Bool {
        guard ledger.shouldAsk(now: Date(), success: true, paywall: false) else { return false }
        var next = ledger
        next.lastPrompt = Date()
        do {
            try Disk.save(next, to: ledgerFile)
            ledger = next
            return true
        } catch { return false }
    }
}

@MainActor final class Store: ObservableObject {
    static let id = "com.qunsheng.formdock.pro_unlock"
    @Published private(set) var pro = false
    @Published private(set) var product: Product?
    @Published private(set) var working = false
    @Published var message: String?
    private var observer: Task<Void, Never>?

    init() {
        observer = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                guard let self, case .verified(let transaction) = result, transaction.productID == Self.id else {
                    continue
                }
                await self.refresh()
                await transaction.finish()
            }
        }
    }
    deinit { observer?.cancel() }

    func refresh() async {
        var unlocked = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Self.id,
                transaction.revocationDate == nil
            {
                unlocked = true
            }
        }
        pro = unlocked
    }

    func load() async {
        do {
            product = try await Product.products(for: [Self.id]).first
            if product == nil && working { message = localized("storeError") }
        } catch { if working { message = localized("storeError") } }
    }

    func purchase() async {
        guard !working else { return }
        working = true
        defer { working = false }
        if product == nil { await load() }
        guard let product else { return }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction))
            where transaction.productID == Self.id && transaction.revocationDate == nil:
                pro = true
                await transaction.finish()
            case .userCancelled: break
            case .pending: message = localized("pending")
            default: message = localized("storeError")
            }
        } catch { if working { message = localized("storeError") } }
    }

    func restore() async {
        guard !working else { return }
        working = true
        defer { working = false }
        do {
            try await AppStore.sync()
            await refresh()
            if !pro { message = localized("noPurchase") }
        } catch { if working { message = localized("storeError") } }
    }
}
