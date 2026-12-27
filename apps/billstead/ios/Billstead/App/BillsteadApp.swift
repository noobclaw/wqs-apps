import SwiftUI

@main
struct BillsteadApp: App {
    @State private var language = LanguageManager.shared
    @State private var repository: DocumentStore
    @State private var purchases: StoreManager
    @State private var reviews: ReviewPromptManager
    @Environment(\.scenePhase) private var phase
    init() {
        Task.detached(priority:.utility) { SharedFile.pruneStale() }
        let test = AppConfig.testing
        let defaults = test ? UserDefaults(suiteName: "Billstead.UITests")! : UserDefaults.standard
        if test {
            defaults.removePersistentDomain(forName: "Billstead.UITests")
            UIView.setAnimationsEnabled(false)
        }
        let repo = test ? DocumentStore(root: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)) : DocumentStore()
        let manager = StoreManager(defaults: defaults)
        if test && AppConfig.arguments.contains("-billstead-seed-demo") { repo.seed() }
        if test && AppConfig.arguments.contains("-billstead-exhaust-free") {
            manager.includeHistory((1...3).map { _ in UUID().uuidString })
        }
        manager.includeHistory(Array(repo.data.exports.keys))
        _repository = State(initialValue: repo)
        _purchases = State(initialValue: manager)
        _reviews = State(initialValue: ReviewPromptManager(defaults: defaults))
    }
    private var appearance: ColorScheme? {
        switch AppConfig.option("appearance") { case "dark": .dark; case "light": .light; default: nil }
    }
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(repository).environment(language).environment(purchases).environment(reviews)
                .environment(\.locale, language.locale).preferredColorScheme(appearance).tint(Theme.accent)
                .task { await purchases.load() }
                .task { if !AppConfig.testing { await purchases.listen() } }
                .task(id: phase) { if phase == .active && !AppConfig.testing { await purchases.refresh() } }
        }
    }
}
