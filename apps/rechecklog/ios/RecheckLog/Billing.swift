import SwiftUI
import StoreKit

func verifiedValue<Value>(_ result: VerificationResult<Value>) -> Value? {
    guard case .verified(let value) = result else { return nil }
    return value
}

let privacyURL = URL(string:"https://bigpump.cc/privacy/")!
let termsURL = URL(string:"https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

@MainActor final class Billing: ObservableObject {
    @Published private(set) var product: Product?
    @Published private(set) var isPro = false
    @Published var busy = false
    @Published var message = ""
    private let fetch: () async throws -> [Product]
    init(fetch: @escaping () async throws -> [Product] = {
        try await Product.products(for:["com.qunsheng.rechecklog.pro_yearly"])
    }) { self.fetch = fetch }

    func noticeBinding(active: Bool) -> Binding<Bool> {
        Binding(get:{ active && !self.message.isEmpty },set:{ shown in
            if active && !shown { self.message = "" }
        })
    }

    var unavailable: Bool { !busy && product == nil }
    private var listener: Task<Void,Never>?
    private var expiry: Task<Void,Never>?

    func start() async {
        if listener == nil {
            listener = Task { [weak self] in
                for await result in StoreKit.Transaction.updates {
                    guard let transaction = verifiedValue(result), transaction.productID == annualID else { continue }
                    await self?.refresh()
                    await transaction.finish()
                }
            }
        }
        await refresh()
        await load()
    }
    func refresh() async {
        // StoreKit maintains the signed on-device entitlement cache offline.
        var active = false
        var end: Date?
        for await result in StoreKit.Transaction.currentEntitlements {
            guard let tx = verifiedValue(result),
                  entitled(productID:tx.productID,revocationDate:tx.revocationDate,
                           expirationDate:tx.expirationDate,now:Date()) else { continue }
            active = true
            end = tx.expirationDate
        }
        expiry?.cancel()
        isPro = active
        if let end {
            expiry = Task { [weak self] in
                try? await Task.sleep(for:.seconds(max(0.1,end.timeIntervalSinceNow)))
                if !Task.isCancelled { await self?.refresh() }
            }
        }
    }
    func load() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do { product = try await fetch().first { $0.id == annualID } }
        catch { product = nil }
    }
    func purchase() async {
        guard let product, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await refresh()
                await transaction.finish()
            case .pending: message = "pending"
            case .userCancelled: break
            default: message = "failed"
            }
        } catch { message = "failed" }
    }
    func restore() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            message = isPro ? "active" : "noneFound"
        } catch { message = "failed" }
    }
    func manage() async {
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) {
            do { try await AppStore.showManageSubscriptions(in:scene); return } catch {}
        }
        await UIApplication.shared.open(URL(string:"https://apps.apple.com/account/subscriptions")!)
    }
}
