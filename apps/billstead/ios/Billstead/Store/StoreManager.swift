import Foundation
import StoreKit
import Observation

@MainActor @Observable final class StoreManager {
    private let defaults: UserDefaults
    private(set) var product: Product?
    private(set) var unlocked = false
    private(set) var busy = false
    private(set) var exported: Set<String>
    var price: String { product?.displayPrice ?? "$19.99" }
    var used: Int { min(exported.count, 3) }
    init(defaults: UserDefaults = .standard) {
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
        var active = false
        for await event in Transaction.currentEntitlements {
            if case let .verified(t) = event, t.productID == AppConfig.productID, t.revocationDate == nil {
                active = true
            }
        }
        unlocked = active
    }
    func load() async {
        if product == nil { product = try? await Product.products(for: [AppConfig.productID]).first }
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
            unlocked = true
            await transaction.finish()
        case .userCancelled: return
        case .pending: throw LedgerError.pending
        default: throw LedgerError.unavailable
        }
    }
    func restore() async throws {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        try await AppStore.sync()
        await refresh()
        if !unlocked { throw LedgerError.missing }
    }
}
