import Foundation
import Observation

@Observable final class LanguageManager {
    static let shared = LanguageManager()
    static let codes = ["en","zh-Hant","zh-Hans","ja","ko","de","fr","es","pt-BR","it"]
    static let names = ["English","繁體中文","简体中文","日本語","한국어","Deutsch","Français","Español","Português (Brasil)","Italiano"]
    private let defaults: UserDefaults
    var code: String { didSet { defaults.set(code, forKey: "language") } }
    // Detached artwork tasks use one immutable language for text, dates and amounts.
    @TaskLocal static var renderingCode: String?
    private var activeCode: String { Self.renderingCode ?? code }
    var locale: Locale { Locale(identifier: activeCode == "en" ? "en_US" : activeCode) }
    var cjk: Bool { ["zh-Hans","zh-Hant","ja","ko"].contains(activeCode) }
    init() {
        let storage = AppConfig.testing ? UserDefaults(suiteName: "Billstead.LanguageTests")! : .standard
        defaults = storage
        let preferred = AppConfig.option("lang") ?? storage.string(forKey: "language") ?? Bundle.main.preferredLocalizations.first
        code = preferred.flatMap { Self.codes.contains($0) ? $0 : nil } ?? "en"
    }
    private static let bundles = Dictionary(uniqueKeysWithValues: codes.compactMap { code -> (String,Bundle)? in
        bundle(code).map { (code,$0) }
    })
    static func bundle(_ language: String) -> Bundle? {
        Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:))
    }
    func translate(_ key: String) -> String {
        Self.bundles[activeCode]?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
}
func tr(_ key: String) -> String { LanguageManager.shared.translate(key) }
extension Date {
    func stamp(year: Bool = false) -> String {
        let f = DateFormatter()
        f.locale = LanguageManager.shared.locale
        f.setLocalizedDateFormatFromTemplate(year ? "yMMMd" : "MMMd")
        return f.string(from: self)
    }
}
