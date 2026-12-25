import SwiftUI

struct ShareCardSheet: View {
    let documents: [InvoiceDocument]
    let currency: String
    @Environment(DocumentStore.self) private var repo
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(ReviewPromptManager.self) private var review
    @State private var masked = true
    @State private var file: SharedFile?
    @State private var denied = false
    @State private var saved = false
    @State private var problem: LedgerError?
    var image: UIImage {
        var p = repo.data.profile
        p.currency = currency
        return ShareCardRenderer.image(ShareSummary(documents,profile:p,masked:masked))
    }
    var body: some View {
        NavigationStack {
            VStack(spacing:16) {
                Image(uiImage:image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:Theme.sheet))
                    .shadow(color:Theme.ink.opacity(0.12),radius:10,y:4).accessibilityIdentifier("card")
                Toggle(tr("Hide details"),isOn:$masked).accessibilityIdentifier("mask")
                Button { share() } label: { Label(tr("Share"),systemImage:"square.and.arrow.up") }.buttonStyle(LedgerButton())
                Button {
                    Task {
                        do { try await ShareCardRenderer.save(image); saved = true }
                        catch LedgerError.photos { denied = true; review.suppress() }
                        catch { problem = .image; review.suppress() }
                    }
                } label: { Label(tr(saved ? "Saved" : "Save to Photos"),systemImage:saved ? "checkmark" : "photo") }
                .frame(minHeight:44)
            }.padding(20).background(Theme.canvas).navigationTitle(tr("Business summary")).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(tr("Done")) { dismiss() }.accessibilityIdentifier("card.done") }
        }
        .sheet(item:$file) { ActivitySheet(item:$0.url) }
        .alert(tr(LedgerError.photos.rawValue),isPresented:$denied) {
            Button(tr("Settings")) { if let url = URL(string:UIApplication.openSettingsURLString) { openURL(url) } }
            Button(tr("Cancel"),role:.cancel) {}
        }.report($problem).onChange(of:masked) { _,_ in saved = false }
    }
    private func share() {
        do {
            guard let png = image.pngData() else { throw LedgerError.image }
            file = try SharedFile(png,name:"Billstead.png")
        } catch { problem = .image; review.suppress() }
    }
}
