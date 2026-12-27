import SwiftUI
import StoreKit

enum Route: Hashable { case settings, directory, editor(UUID) }
struct RootView: View {
    @Environment(DocumentStore.self) private var repo
    @Environment(ReviewPromptManager.self) private var review
    @Environment(\.requestReview) private var requestReview
    @Environment(\.openURL) private var openURL
    @State private var path: [Route] = []
    @State private var rate = false
    var body: some View {
        @Bindable var repo = repo
        @Bindable var review = review
        NavigationStack(path: $path) {
            LedgerView(path: $path)
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .settings: SettingsView()
                    case .directory: DirectoryView()
                    case .editor(let id): DocumentEditorView(id: id)
                    }
                }
        }
        .disabled(repo.transferring)
        .overlay { if repo.transferring { ProgressView() } }
        .report($repo.problem)
        .onChange(of: repo.problem) { _, error in if error != nil { review.suppress() } }
        .sheet(isPresented: $review.showing, onDismiss: {
            if rate { rate = false; requestReview() }
        }) {
            VStack(spacing: 16) {
                Text(tr("Enjoying Billstead?")).font(Theme.display(28))
                Button(tr("Yes")) { rate = true; review.showing = false }.buttonStyle(LedgerButton())
                Button(tr("Not yet")) { review.showing = false; openURL(AppConfig.feedback) }
            }.padding(24).presentationDetents([.height(244),.medium])
        }
    }
}
