import Foundation

enum AppConfig {
    static let bundleID = "com.qunsheng.billstead"
    static let productID = "com.qunsheng.billstead.pro_unlock"
    static let privacyPolicyURL = URL(string: "https://billstead-privacy.pending.invalid/privacy/")!
    static let supportEmail = "lineascription@gmail.com"
    static let feedback = URL(string: "mailto:\(supportEmail)")!
    static var arguments: [String] {
        #if DEBUG
        ProcessInfo.processInfo.arguments
        #else
        []
        #endif
    }
    static var testing: Bool { arguments.contains("-billstead-reset") }
    static func option(_ name: String) -> String? {
        guard testing, let i = arguments.firstIndex(of: "-billstead-" + name), i+1 < arguments.count else { return nil }
        return arguments[i+1]
    }
}
