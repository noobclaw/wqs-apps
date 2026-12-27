import SwiftUI
import StoreKit

let productID = "com.qunsheng.turnindex.pro_unlock"
let privacyURL = URL(string:"https://bigpump.cc/privacy/")!
let languages = ["en","zh-Hant","zh-Hans","ja","ko","de","fr","es","pt-BR","it"]
let nativeNames = ["English","繁體中文","简体中文","日本語","한국어","Deutsch","Français","Español","Português (Brasil)","Italiano"]

@MainActor final class Store: ObservableObject {
    @Published var pro = false
    @Published var product: Product?
    @Published var message: String?
    @Published var loading = false
    @Published var busy = false
    private var observer: Task<Void,Never>?

    func start() async {
        guard observer == nil else { return }
        observer = Task { [weak self] in
            for await result in StoreKit.Transaction.updates {
                if case .verified(let t) = result, t.productID == productID {
                    await self?.refresh()
                    await t.finish()
                }
            }
        }
        await refresh()
        await reload()
    }
    func reload() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        product = try? await Product.products(for:[productID]).first
    }
    func refresh() async {
        var owned = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == productID, t.revocationDate == nil { owned = true }
        }
        pro = owned
    }
    func purchase(restore: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            if restore {
                try await AppStore.sync()
                await refresh()
                message = pro ? "restored" : "nothing_restore"
                return
            }
            if product == nil { product = try await Product.products(for:[productID]).first }
            guard let product else { throw CocoaError(.fileReadUnknown) }
            switch try await product.purchase() {
            case .success(.verified(let t)) where t.productID == productID && t.revocationDate == nil:
                pro = true
                await t.finish()
            case .userCancelled: break
            case .pending: message = "pending"
            default: message = "error_message"
            }
        } catch { message = "error_message" }
    }
}
