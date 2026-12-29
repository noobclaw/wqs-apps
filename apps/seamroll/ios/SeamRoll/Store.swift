import StoreKit
import SwiftUI

@MainActor
final class Store: ObservableObject {
    static let sku = "com.qunsheng.seamroll.pro_unlock"
    @Published private(set) var product: Product?
    @Published var loading = false
    @Published var pro = false
    @Published var message: String?
    private var listener: Task<Void,Never>?

    init() {
        listener = Task { [weak self] in
            for await change in StoreKit.Transaction.updates {
                await self?.receive(change)
            }
        }
        Task { await refresh() }
    }
    deinit { listener?.cancel() }
    func refresh() async {
        var owns = false
        for await item in StoreKit.Transaction.currentEntitlements {
            if case .verified(let value) = item, value.productID == Self.sku, value.revocationDate == nil {
                owns = true
            }
        }
        pro = owns
    }
    private func receive(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let value) = result, value.productID == Self.sku else {
            message = "failure"
            return
        }
        pro = value.revocationDate == nil
        await value.finish()
    }
    func price() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-nilPrice") { product = nil; return }
        #endif
        do {
            let products = try await Product.products(for:[Self.sku])
            product = products.first
        } catch { product = nil }
    }
    func buy(_ product: Product) async {
        loading = true
        defer { loading = false }
        do {
            switch try await product.purchase() {
            case .success(let result): await receive(result)
            case .pending: message = "pending"
            case .userCancelled: break
            @unknown default: message = "failure"
            }
        } catch { message = "failure" }
    }
    func restore() async {
        loading = true
        defer { loading = false }
        do {
            try await AppStore.sync()
            await refresh()
            message = pro ? "active" : "none"
        } catch { message = "failure" }
    }
}
