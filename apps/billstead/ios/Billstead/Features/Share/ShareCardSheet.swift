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
    @State private var card: (masked: Bool, image: UIImage)?
    private var image: UIImage? { card?.masked == masked ? card?.image : nil }
    var body: some View {
        NavigationStack {
            VStack(spacing:16) {
                Group {
                    if let image {
                        Image(uiImage:image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:Theme.sheet))
                            .shadow(color:Theme.ink.opacity(0.12),radius:10,y:4).accessibilityIdentifier("card")
                    } else { ProgressView() }
                }.aspectRatio(0.8, contentMode:.fit)
                Toggle(tr("Hide details"),isOn:$masked).accessibilityIdentifier("mask")
                Button { share() } label: { Label(tr("Share"),systemImage:"square.and.arrow.up") }.buttonStyle(LedgerButton()).disabled(image == nil)
                Button {
                    guard let image else { return }
                    Task {
                        do { try await ShareCardRenderer.save(image); saved = true }
                        catch LedgerError.photos { denied = true; review.suppress() }
                        catch { problem = .image; review.suppress() }
                    }
                } label: { Label(tr(saved ? "Saved" : "Save to Photos"),systemImage:saved ? "checkmark" : "photo") }
                .frame(minHeight:44).disabled(image == nil)
            }.padding(20).background(Theme.canvas).navigationTitle(tr("Business summary")).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(tr("Done")) { dismiss() }.accessibilityIdentifier("card.done") }
        }
        .task(id:masked) {
            let hidden = masked, docs = documents
            var business = repo.data.profile
            business.currency = currency
            let profile = business
            let output = try? await Artwork.render {
                ShareCardRenderer.image(ShareSummary(docs,profile:profile,masked:hidden))
            }
            if let output, !Task.isCancelled { card = (hidden,output) }
        }
        .sheet(item:$file) { ActivitySheet(file:$0) }
        .alert(tr(LedgerError.photos.rawValue),isPresented:$denied) {
            Button(tr("Settings")) { if let url = URL(string:UIApplication.openSettingsURLString) { openURL(url) } }
            Button(tr("Cancel"),role:.cancel) {}
        }.report($problem).onChange(of:masked) { _,_ in saved = false }
    }
    private func share() {
        do {
            guard let png = image?.pngData() else { throw LedgerError.image }
            file = try SharedFile(png,name:"Billstead.png")
        } catch { problem = .image; review.suppress() }
    }
}
