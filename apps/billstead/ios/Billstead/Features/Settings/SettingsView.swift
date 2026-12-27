import SwiftUI
import PhotosUI
import StoreKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(LanguageManager.self) private var language
    @Environment(DocumentStore.self) private var repo
    @Environment(StoreManager.self) private var store
    @Environment(\.requestReview) private var requestReview
    @Environment(\.openURL) private var openURL
    @State private var policy = false
    @State private var paywall = false
    @State private var languages = false
    @State private var importing = false
    @State private var file: SharedFile?
    @State private var restoreURL: URL?
    var body: some View {
        List {
            Section {
                Button { if !store.unlocked { paywall = true } } label: {
                    HStack {
                        VStack(alignment:.leading,spacing:5) {
                            Text("Billstead Pro").font(Theme.display(25,latin:true))
                            Text(store.unlocked ? tr("Unlocked forever") : tr("Pay once.") + " " + tr("Own forever.")).font(.subheadline)
                        }
                        Spacer()
                        Image(systemName:store.unlocked ? "checkmark.seal" : "arrow.up.right")
                    }.padding(.vertical,6)
                }.accessibilityIdentifier("settings.pro")
            }
            Section {
                Button { languages = true } label: {
                    HStack {
                        Label(tr("Language"),systemImage:"globe")
                        Spacer()
                        Text(LanguageManager.names[LanguageManager.codes.firstIndex(of:language.code) ?? 0]).foregroundStyle(Theme.secondary)
                    }
                }.accessibilityIdentifier("settings.language")
                Button { policy = true } label: { Label(tr("Privacy policy"),systemImage:"hand.raised") }
                    .accessibilityIdentifier("settings.privacy")
            }
            Section {
                NavigationLink { ProfileView() } label: { Label(tr("Business profile"),systemImage:"building.2") }
                NavigationLink { DirectoryView() } label: { Label(tr("Clients & items"),systemImage:"person.2") }
            }
            Section(tr("Backup & restore")) {
                Button {
                    Task {
                        do { file = try await repo.backupFile() }
                        catch { repo.problem = .storage }
                    }
                } label: { Label(tr("Export ZIP"),systemImage:"archivebox") }
                Button { if store.unlocked { importing = true } else { paywall = true } } label: {
                    Label(tr("Restore from ZIP"),systemImage:"arrow.counterclockwise")
                }
            }
            Section {
                Button { rate() } label: { Label(tr("Rate Billstead"),systemImage:"star") }
                Link(destination:AppConfig.feedback) { Label(tr("Send feedback"),systemImage:"envelope") }
                NavigationLink {
                    ScrollView { Text(license).font(.footnote).padding() }.navigationTitle(tr("Fonts & licenses"))
                } label: { Label(tr("Fonts & licenses"),systemImage:"textformat") }
            }
        }
        .scrollContentBackground(.hidden).background(Theme.canvas)
        .navigationTitle(tr("Settings")).navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented:$languages) {
            NavigationStack {
                List(LanguageManager.codes.indices,id:\.self) { i in
                    let code = LanguageManager.codes[i]
                    Button {
                        language.code = code
                        languages = false
                    } label: {
                        HStack {
                            Text(LanguageManager.names[i])
                            Spacer()
                            if code == language.code { Image(systemName:"checkmark") }
                        }
                    }.accessibilityIdentifier("language." + code)
                }.navigationTitle(tr("Language")).navigationBarTitleDisplayMode(.inline)
            }
        }
        .sheet(isPresented:$policy) { PolicyView() }
        .sheet(isPresented:$paywall) { PaywallView() }
        .sheet(item:$file) { ActivitySheet(file:$0) }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.zip]) { result in
            if case .success(let url) = result { restoreURL = url }
        }
        .confirmationDialog(tr("Replace all local records with this backup?"),
                            isPresented:Binding(get:{ restoreURL != nil },set:{ if !$0 { restoreURL = nil } }),
                            titleVisibility:.visible,presenting:restoreURL) { url in
            Button(tr("Restore from ZIP"),role:.destructive) {
                Task {
                    do {
                        try await repo.restore(from:url)
                        store.includeHistory(Array(repo.data.exports.keys))
                    } catch { repo.problem = error as? LedgerError ?? .damaged }
                }
            }
        }
    }
    var license: String {
        guard let url = Bundle.main.url(forResource:"OFL-SourceSerif4",withExtension:"txt"),
              let text = try? String(contentsOf:url,encoding:.utf8) else { return tr(LedgerError.damaged.rawValue) }
        return text
    }
    private func rate() {
        if let id = Bundle.main.object(forInfoDictionaryKey:"AppStoreID") as? String,
           !id.isEmpty, id.allSatisfy(\.isNumber), let url = URL(string:"https://apps.apple.com/app/id\(id)?action=write-review") {
            openURL(url)
        } else { requestReview() }
    }
}
func readExternal(_ url: URL) throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    return try Data(contentsOf:url)
}
private struct ProfileView: View {
    @Environment(DocumentStore.self) private var repo
    @State private var picker = false
    var body: some View {
        let p = Binding(get:{ repo.data.profile },set:{ value in repo.update { $0.profile = value } })
        Form {
            Section {
                TextField(tr("Company name"),text:p.name)
                TextField(tr("Address"),text:p.address,axis:.vertical)
                if let data = p.wrappedValue.logo, let logo = UIImage(data:data) {
                    Image(uiImage:logo).resizable().scaledToFit().frame(height:64)
                    Button(tr("Delete"),role:.destructive) { p.wrappedValue.logo = nil }
                }
                Button(tr("Choose logo")) { picker = true }
            }
            Section {
                CurrencyPicker(code:p.currency)
                LabeledContent(tr("Invoice prefix")) {
                    TextField(tr("Invoice prefix"),text:p.prefix).textInputAutocapitalization(.characters)
                        .multilineTextAlignment(.trailing)
                }
                TaxFields(rate:p.taxRate,mode:p.taxMode)
                Picker(tr("Paper size"),selection:p.paper) {
                    ForEach(PaperSize.allCases,id:\.self) { Text(tr($0.rawValue)).tag($0) }
                }
            }
        }.navigationTitle(tr("Business profile"))
            .sheet(isPresented:$picker) {
                LogoPicker { data in
                    if let data { p.wrappedValue.logo = data } else { repo.problem = .image }
                }
            }
    }
}
func logoSize(_ size: CGSize) -> CGSize {
    let scale = min(1, 720 / max(1, max(size.width, size.height)))
    return CGSize(width:size.width * scale, height:size.height * scale)
}

private struct LogoPicker: UIViewControllerRepresentable {
    var picked: (Data?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(picked) }
    func makeUIViewController(context:Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let controller = PHPickerViewController(configuration:config)
        controller.delegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller:PHPickerViewController,context:Context) {}
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let picked: (Data?) -> Void
        init(_ picked: @escaping (Data?) -> Void) { self.picked = picked }
        func picker(_ picker:PHPickerViewController,didFinishPicking results:[PHPickerResult]) {
            picker.dismiss(animated:true)
            guard let provider = results.first?.itemProvider else { return }
            provider.loadObject(ofClass:UIImage.self) { image,_ in
                let data = (image as? UIImage).flatMap { source in
                    source.preparingThumbnail(of:logoSize(source.size))?.pngData()
                }
                DispatchQueue.main.async { self.picked(data) }
            }
        }
    }
}
