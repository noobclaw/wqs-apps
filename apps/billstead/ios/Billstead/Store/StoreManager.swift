import Foundation
import StoreKit
import Observation

@MainActor @Observable final class StoreManager {
    private let defaults: UserDefaults
    private(set) var product: Product?
    private let fetchProduct: () async throws -> Product?
    private let sync: () async throws -> Void
    private(set) var loading = false
    private(set) var failed = false
    private var entitlementRevision = 0
    private var appliedRevision = 0
    private(set) var unlocked: Bool {
        didSet { defaults.set(unlocked, forKey: "unlocked") }
    }
    private(set) var busy = false
    private(set) var exported: Set<String>
    var price: String? { product?.displayPrice }
    var used: Int { min(exported.count, 3) }
    init(defaults: UserDefaults = .standard,
         fetchProduct: @escaping () async throws -> Product? = {
             try await Product.products(for: [AppConfig.productID]).first
         },
         sync: @escaping () async throws -> Void = { try await AppStore.sync() }) {
        self.fetchProduct = fetchProduct
        self.sync = sync
        unlocked = defaults.bool(forKey: "unlocked")
        self.defaults = defaults
        exported = Set(defaults.stringArray(forKey: "exported") ?? [])
    }
    func allows(_ id: UUID) -> Bool { unlocked || exported.count < 3 || exported.contains(id.uuidString) }
    @discardableResult
    func finishExport(_ id: UUID, success: Bool) -> Bool {
        guard success, allows(id), exported.insert(id.uuidString).inserted else { return false }
        defaults.set(Array(exported), forKey: "exported")
        return true
    }
    func includeHistory(_ ids: [String]) {
        exported.formUnion(ids)
        defaults.set(Array(exported), forKey: "exported")
    }
    func listen() async {
        for await event in Transaction.updates {
            if case let .verified(transaction) = event, transaction.productID == AppConfig.productID {
                await refresh()
                await transaction.finish()
            }
        }
    }
    func refresh() async {
        entitlementRevision += 1
        let revision = entitlementRevision
        var active = false
        for await event in Transaction.currentEntitlements {
            if case let .verified(t) = event, t.productID == AppConfig.productID, t.revocationDate == nil {
                active = true
            }
        }
        // A newer query may still be running when a restore finishes.
        // Only a result already applied (or a verified purchase) supersedes this one.
        guard revision > appliedRevision, !Task.isCancelled else { return }
        appliedRevision = revision
        unlocked = active
    }
    func load() async {
        guard product == nil, !loading else { return }
        loading = true
        failed = false
        defer { loading = false }
        product = try? await fetchProduct()
        failed = product == nil
    }
    func purchase() async throws {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        await load()
        guard let product else { throw LedgerError.unavailable }
        switch try await product.purchase() {
        case .success(.verified(let transaction)):
            guard transaction.productID == AppConfig.productID, transaction.revocationDate == nil else { throw LedgerError.unavailable }
            entitlementRevision += 1
            appliedRevision = entitlementRevision
            unlocked = true
            await transaction.finish()
        case .userCancelled: return
        case .pending: throw LedgerError.pending
        default: throw LedgerError.unavailable
        }
    }
    @discardableResult
    func restore() async throws -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        do { try await sync() }
        catch StoreKitError.userCancelled { return false }
        await refresh()
        if !unlocked { throw LedgerError.missing }
        return true
    }
}
