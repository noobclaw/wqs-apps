import SwiftUI
import StoreKit

@MainActor final class Store: ObservableObject {
    @Published private(set) var product: Product?
    @Published private(set) var pro = false
    @Published var loading = true
    @Published var failed = false
    private var updates: Task<Void,Never>?
    init() {
        updates=Task { [weak self] in
            for await state in Transaction.updates {
                guard case .verified(let transaction)=state, transaction.productID==productID else { continue }
                await transaction.finish()
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }
    deinit { updates?.cancel() }
    func refresh() async {
        var active=false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t)=result,t.productID==productID,t.revocationDate==nil { active=true }
        }
        pro=active
    }
    func load() async {
        loading=true; failed=false
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-offline-test") { product=nil; loading=false; return }
        #endif
        await refresh()
        product=try? await Product.products(for:[productID]).first
        loading=false
    }
    func buy(restore:Bool=false) async {
        loading=true; failed=false
        defer { loading=false }
        do {
            if restore { try await AppStore.sync() }
            else if let product {
                switch try await product.purchase() {
                case .success(.verified(let t)): await t.finish()
                case .userCancelled,.pending: return
                default: failed=true; return
                }
            }
            await refresh()
            failed = !pro
        } catch { failed=true }
    }
}
