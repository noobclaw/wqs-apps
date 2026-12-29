import SwiftUI
import StoreKit

@MainActor final class Store: ObservableObject {
    static let productID = "com.qunsheng.tilegrid.pro_yearly"
    @Published private(set) var product: Product?
    @Published private(set) var pro = false
    @Published private(set) var loading = true
    @Published private(set) var status: String?
    private var updates: Task<Void,Never>?
    private var expiration: Task<Void,Never>?
    private var refreshVersion = 0

    init() {
        updates=Task { [weak self] in
            for await state in Transaction.updates {
                guard case .verified(let tx)=state, tx.productID==Self.productID else { continue }
                await tx.finish()
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }
    deinit { updates?.cancel(); expiration?.cancel() }

    func refresh() async {
        refreshVersion += 1
        let version=refreshVersion
        var active=false
        var expires:Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let tx)=result, tx.productID==Self.productID,
                  SubscriptionTerm.isActive(revocationDate:tx.revocationDate,
                                            expirationDate:tx.expirationDate, now:Date()) else { continue }
            active=true
            expires=tx.expirationDate
            break
        }
        guard version==refreshVersion else { return }
        pro=active
        expiration?.cancel()
        // An expired term may leave currentEntitlements without emitting an update.
        if let expires {
            expiration=Task { [weak self] in
                do { try await Task.sleep(for:.seconds(max(0,expires.timeIntervalSinceNow))) }
                catch { return }
                await self?.refresh()
            }
        }
    }

    func load() async {
        loading=true; status=nil
        defer { loading=false }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-offline-test") { product=nil; return }
        #endif
        await refresh()
        product=try? await Product.products(for:[Self.productID]).first {
            $0.id==Self.productID && $0.type == .autoRenewable &&
            $0.subscription?.subscriptionPeriod.unit == .year && $0.subscription?.subscriptionPeriod.value == 1
        }
    }

    func buy(restore:Bool=false) async {
        guard !loading else { return }
        loading=true; status=nil
        defer { loading=false }
        do {
            if restore { try await AppStore.sync() }
            else if let product {
                switch try await product.purchase() {
                case .success(.verified(let tx)): await tx.finish()
                case .userCancelled,.pending: return
                default: status="error"; return
                }
            }
            await refresh()
            if restore { status=pro ? "restored" : "inactive" }
            else if !pro { status="error" }
        } catch { status=restore ? "restore_error" : "error" }
    }

    func manageSubscriptions() async {
        if let scene=UIApplication.shared.connectedScenes.first(where:{ $0.activationState == .foregroundActive }) as? UIWindowScene {
            do {
                try await AppStore.showManageSubscriptions(in: scene)
                await refresh()
                return
            } catch { /* Fall back to the account page. */ }
        }
        await UIApplication.shared.open(URL(string:"https://apps.apple.com/account/subscriptions")!)
    }
}
