import StoreKit
import SwiftUI

@MainActor
final class Store: ObservableObject {
    nonisolated static let productID = "com.qunsheng.seamroll.pro_yearly"
    @Published private(set) var product: Product?
    @Published private(set) var loading = false
    @Published private var validUntil: Date?
    // Recheck the clock even if the workspace stays open past expiration.
    var pro: Bool { validUntil.map { $0 > Date() } ?? false }
    @Published var message: String?
    private var listener: Task<Void,Never>?
    private var revision = 0

    init() {
        listener = Task { [weak self] in
            for await change in StoreKit.Transaction.updates {
                await self?.receive(change)
            }
        }
        Task { await refresh() }
    }
    deinit { listener?.cancel() }

    nonisolated static func grantsPro(productID: String, revocationDate: Date?,
                                      expirationDate: Date?, now: Date) -> Bool {
        productID == Self.productID && revocationDate == nil && (expirationDate.map { $0 > now } ?? true)
    }

    func refresh() async {
        revision += 1
        let request = revision
        var latest: Date?
        for await item in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let tx) = item,
                  Self.grantsPro(productID:tx.productID, revocationDate:tx.revocationDate,
                                 expirationDate:tx.expirationDate, now:Date()) else { continue }
            latest = max(latest ?? .distantPast, tx.expirationDate ?? .distantFuture)
        }
        guard request == revision else { return }
        validUntil = latest
        if message == "active" && !pro { message = nil }
    }
    private func receive(_ result: VerificationResult<StoreKit.Transaction>) async {
        guard case .verified(let tx) = result, tx.productID == Self.productID else {
            message = "failure"
            return
        }
        // A delayed update for an older period must not override a newer renewal.
        await refresh()
        await tx.finish()
        if message == "pending" || message == "none" { message = nil }
    }
    func price() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-nilPrice") { product = nil; return }
        #endif
        do {
            let products = try await Product.products(for:[Self.productID])
            product = products.first { item in
                guard let period = item.subscription?.subscriptionPeriod else { return false }
                return item.id == Self.productID && period.unit == .year && period.value == 1
            }
        } catch { product = nil }
    }
    func buy(_ product: Product) async {
        guard !loading else { return }
        message = nil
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
        guard !loading else { return }
        message = nil
        loading = true
        defer { loading = false }
        do {
            try await AppStore.sync()
            await refresh()
            message = pro ? "active" : "none"
        } catch { message = "failure" }
    }
}
