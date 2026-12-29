import Foundation
import Combine
import StoreKit

@MainActor
final class Store: ObservableObject {
    nonisolated static let productID = "com.qunsheng.trackfolio.pro_yearly"
    @Published var product: Product?
    @Published var loading = true
    @Published private(set) var pro = false
    @Published var processing = false
    @Published var status = ""
    private var listener: Task<Void, Never>?
    private var expirationCheck: Task<Void, Never>?
    private var revision = 0
    private var appliedRevision = 0

    init() {
        listener = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let tx) = update, tx.productID == Store.productID {
                    await tx.finish()
                    await self?.refresh()
                }
            }
        }
        Task {
            await refresh(); await load()
        }
    }
    deinit {
        listener?.cancel()
        expirationCheck?.cancel()
    }

    nonisolated static func grantsPro(
        productID: String, revocationDate: Date?, expirationDate: Date?, now: Date
    ) -> Bool {
        productID == Self.productID && revocationDate == nil && (expirationDate.map { $0 > now } ?? true)
    }

    func refresh() async {
        revision += 1
        let request = revision
        var owned = false
        var expiry: Date?
        for await item in Transaction.currentEntitlements {
            guard case .verified(let tx) = item,
                Self.grantsPro(productID: tx.productID, revocationDate: tx.revocationDate,
                               expirationDate: tx.expirationDate, now: Date()) else { continue }
            owned = true
            expiry = tx.expirationDate
            break
        }
        // A restore must observe its result even if a newer listener refresh is still in flight.
        guard request > appliedRevision, !Task.isCancelled else { return }
        appliedRevision = request
        pro = owned
        if owned && (status == "pending" || status == "none_found") { status = "owned" }
        if !owned && status == "owned" { status = "" }
        expirationCheck?.cancel()
        // A canceled plan can expire while the app stays in the foreground.
        if let expiry {
            expirationCheck = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSinceNow))) }
                catch { return }
                await self?.refresh()
            }
        }
    }

    func load() async {
        loading = true
        defer { loading = false }
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-noPrice") { product = nil; return }
        #endif
        product = try? await Product.products(for: [Self.productID]).first { item in
            guard let period = item.subscription?.subscriptionPeriod else { return false }
            return item.id == Self.productID && item.type == .autoRenewable
                && period.unit == .year && period.value == 1 && !item.displayPrice.isEmpty
        }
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
                case .success(.verified(let t)) where t.productID == Self.productID: await t.finish()
                case .userCancelled: return
                case .pending: status = "pending"; return
                default: throw Failure.invalid
                }
            } else {
                status = "unavailable"
                return
            }
            await refresh()
            status = pro ? "owned" : "none_found"
        } catch { status = "unavailable" }
    }
}
