import SwiftUI
import SafariServices
import Photos
import StoreKit

struct Sheets: View {
    @EnvironmentObject var s: Studio
    @EnvironmentObject var store: Store
    let page: Page
    @State private var deleting: Track?
    @State private var web = false
    @State private var thumbnail: UIImage?
    var body: some View {
        NavigationStack {
            Group {
                switch page {
                case .library, .merge: library
                case .settings: settings
                case .card: ShareCard()
                case .pro: Paywall(web: $web)
                case .mark, .rename: FormSheet(rename: page == .rename)
                case .privacy: Browser()
                }
            }
            .navigationTitle(page == .pro ? "" : s.l(page.rawValue == "mark" ? "marks" : page.rawValue))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(s.l("done")) { s.page = nil }.accessibilityIdentifier("done")
                }
            }
            .toolbar(page == .pro ? .hidden : .visible, for: .navigationBar)
        }
        .sheet(isPresented: $web) { Browser().ignoresSafeArea() }
        .presentationDetents(page == .library ? [.medium, .large] : [.large])
        .presentationDragIndicator(.visible)
    }
    private var library: some View {
        List {
            if page == .library {
                Button("+ " + s.l("add_file") + " GPX / KML / TCX") { s.pick() }
                Button(s.l("merge")) { s.page = .merge }.disabled(s.items.count < 2)
            }
            ForEach(s.items) { t in
                if page != .merge || t.id != s.items.first?.id {
                    HStack {
                        Button {
                            if page == .merge, let current = s.items.first {
                                s.save([current.merge(t)])
                            } else {
                                s.select(t)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(verbatim: t.name).font(.system(.headline, design: .serif))
                                if t.isSample { Text(verbatim: s.l("sample")).font(.caption) }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.plain)
                        if page == .library {
                            Menu {
                                Button(s.l("rename")) {
                                    s.target = t; s.page = .rename
                                }
                                Button(s.l("remove_item"), role: .destructive) { deleting = t }
                            } label: {
                                Image(systemName: "ellipsis.circle").padding(6)
                            }
                        }
                    }
                }
            }
        }
        .confirmationDialog(
            s.l("confirm"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { t in
            Button(s.l("remove_item"), role: .destructive) { s.delete(t) }
            Button(s.l("cancel"), role: .cancel) {}
        } message: { t in
            Text(verbatim: t.name)
        }
    }
    @MainActor
    private func manageSubscription() async {
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) {
            do {
                try await AppStore.showManageSubscriptions(in: scene)
                await store.refresh()
                return
            } catch {
                // The web account page also works when the native sheet is unavailable.
            }
        }
        await UIApplication.shared.open(URL(string: "https://apps.apple.com/account/subscriptions")!)
    }

    private var settings: some View {
        List {
            Section {
                Picker(selection: $s.language) {
                    ForEach(languages.indices, id: \.self) { i in
                        Text(verbatim: languageNames[i]).tag(languages[i])
                    }
                } label: {
                    Label(s.l("language"), systemImage: "globe")
                }.accessibilityIdentifier("language")
                Button {
                    web = true
                } label: {
                    Label(s.l("privacy"), systemImage: "lock.fill")
                }.accessibilityIdentifier("privacy")
                Link(destination: terms) {
                    Label(s.l("terms"), systemImage: "doc.text")
                }.accessibilityIdentifier("terms")
                Picker(selection: $s.imperial) {
                    Text(verbatim: s.l("metric") + " km/m").tag(false)
                    Text(verbatim: s.l("imperial") + " mi/ft").tag(true)
                } label: {
                    Label(s.l("units"), systemImage: "ruler")
                }.accessibilityIdentifier("units")
            }
            Section {
                Menu {
                    Button(s.l("export_file") + " ZIP") { s.export("zip", pro: store.pro) }
                    Button(s.l("restore_zip")) { s.pick(true) }
                } label: {
                    Label(s.l("zip"), systemImage: "archivebox")
                }
                Link(
                    destination: URL(
                        string: "itms-apps://itunes.apple.com/app/id6853163537?action=write-review")!
                ) {
                    Label(s.l("rate"), systemImage: "star.fill")
                }
            }
            Section {
                Button {
                    s.page = .pro
                } label: {
                    HStack {
                        Label(s.l("annual_title"), systemImage: "mountain.2.fill")
                        Spacer()
                        if store.pro {
                            Text(verbatim: s.l("owned"))
                        } else if let product = store.product {
                            Text(verbatim: product.displayPrice + " " + s.l("per_year")).bold()
                        }
                    }
                }.accessibilityIdentifier("unlock")
                Button {
                    Task { await manageSubscription() }
                } label: {
                    Label(s.l("manage_subscription"), systemImage: "calendar")
                }.accessibilityIdentifier("manageSubscription")
            } footer: {
                Text(verbatim: s.l("renewal"))
            }
            if s.stats != nil {
                Section(s.l("card")) {
                    Button {
                        s.page = .card
                    } label: {
                        HStack {
                            Group {
                                if let thumbnail {
                                    Image(uiImage: thumbnail).resizable().scaledToFit()
                                } else {
                                    ProgressView()
                                }
                            }.frame(width: 68, height: 85).clipShape(RoundedRectangle(cornerRadius: 10))
                                .task(id: s.language + String(s.imperial)) {
                                    guard let a = s.stats else { return }
                                    let labels = ["distance", "ascent", "steep", "made"].map(s.l)
                                    let art = CardArt(a: a, units: s.unit, hide: true, captions: labels)
                                    if let path = try? await Task.detached(
                                        priority: .utility, operation: { try art.render() }
                                    ).value {
                                        if !Task.isCancelled { thumbnail = UIImage(contentsOfFile: path.path) }
                                    }
                                }
                            Text("1080 × 1350 PNG").font(.caption)
                            Spacer()
                            Label(s.l("share"), systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
        }.listStyle(.insetGrouped)
    }
}

struct FormSheet: View {
    @EnvironmentObject var s: Studio
    let rename: Bool
    @State private var title = ""
    @State private var note = ""
    @State private var confirm = false
    var body: some View {
        Form {
            TextField(s.l("name_field"), text: $title)
            if !rename { TextField(s.l("note"), text: $note, axis: .vertical) }
            Button(s.l("save")) {
                if rename, var track = s.target {
                    track.name = title; s.save([track])
                } else if var t = s.items.first {
                    if let i = s.focus {
                        t.marks[i].name = title; t.marks[i].note = note
                    } else {
                        t.marks.append(Mark(point: t.points[s.index], name: title, note: note))
                    }
                    s.save([t])
                }
            }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if !rename, let i = s.focus {
                Button(s.l("remove_item"), role: .destructive) { confirm = true }
                    .confirmationDialog(s.l("confirm"), isPresented: $confirm, titleVisibility: .visible) {
                        Button(s.l("remove_item"), role: .destructive) {
                            if var t = s.items.first { t.marks.remove(at: i); s.save([t]) }
                        }
                    }
            }
        }.onAppear {
            if rename {
                title = s.target?.name ?? ""
            } else if let i = s.focus, let mark = s.items.first?.marks[i] {
                title = mark.name; note = mark.note
            }
        }
    }
}
struct Browser: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: policy)
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
struct ShareCard: View {
    @EnvironmentObject var s: Studio
    @State private var hide = true
    @State private var rendered: (URL, UIImage)?
    @State private var notice = ""
    var body: some View {
        ScrollView {
            if let (_, image) = rendered {
                Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 350)
                    .clipShape(RoundedRectangle(cornerRadius: 20)).accessibilityLabel(s.l("card"))
                    .accessibilityIdentifier("preview")
            } else {
                ProgressView().frame(height: 310)
            }
            Toggle(s.l("hide"), isOn: $hide).accessibilityIdentifier("hide")
            if let (url, _) = rendered {
                HStack {
                    Button(s.l("photos")) { save(url) }
                    ShareLink(item: url) { Label(s.l("share"), systemImage: "square.and.arrow.up") }
                }.buttonStyle(.borderedProminent).tint(pine)
            }
        }.padding().navigationBarTitleDisplayMode(.inline)
            .onChange(of: hide) { _, _ in rendered = nil }
            .task(id: hide) {
                guard let a = s.stats else { return }
                let art = CardArt(
                    a: a, units: s.unit, hide: hide, captions: ["distance", "ascent", "steep", "made"].map(s.l))
                do {
                    let preview = try await Task.detached(priority: .userInitiated) {
                        let url = try art.render()
                        guard let image = UIImage(contentsOfFile: url.path)?.preparingForDisplay() else {
                            throw Failure.invalid
                        }
                        return (url, image)
                    }.value
                    if !Task.isCancelled { rendered = preview }
                } catch {
                    if !Task.isCancelled { notice = "error_file" }
                }
            }
            .alert(s.l(notice), isPresented: Binding(get: { !notice.isEmpty }, set: { if !$0 { notice = "" } }))
        {
            if notice == "denied" {
                Button(s.l("open_settings")) {
                    UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
                }
            }
            Button(s.l("done"), role: .cancel) {}
        }
    }
    static func canSave(_ status: PHAuthorizationStatus) -> Bool {
        status == .authorized || status == .limited
    }
    private func save(_ url: URL) {
        Task {
            let state = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard Self.canSave(state) else { notice = "denied"; return }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
                }
                notice = "saved"
            } catch { notice = "error_file" }
        }
    }
}
struct Paywall: View {
    @EnvironmentObject var s: Studio
    @EnvironmentObject var store: Store
    @Binding var web: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    private var actions: AnyLayout {
        textSize >= .xxLarge ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
    }

    private var benefits: some View {
        VStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                Spacer(minLength: 112)
                Text(verbatim: s.l("annual_title")).font(.system(.largeTitle, design: .serif, weight: .bold))
                    .multilineTextAlignment(.leading)
                Text(verbatim: s.l("tagline")).font(.headline)
                Text(verbatim: s.l("purchase")).foregroundStyle(.white.opacity(0.84))
            }.foregroundStyle(.white).padding(23).frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    ZStack {
                        if let img = bundleJPG("summit") {
                            Image(uiImage: img).resizable().scaledToFill()
                        }
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.5), Color(red: 0.02, green: 0.14, blue: 0.11)],
                            startPoint: .top, endPoint: .bottom)
                    }
                }.clipped()
            HStack(alignment: .top) {
                ForEach(0..<3, id: \.self) { i in
                    VStack(spacing: 12) {
                        Image(systemName: ["square.3.layers.3d", "chart.xyaxis.line", "crop"][i]).font(
                            .title2)
                        Text(verbatim: s.l(["unlimited", "analytics", "editor"][i])).font(
                            .subheadline.bold())
                    }.frame(maxWidth: .infinity, minHeight: 100).padding(5)
                        .background(
                            (i == 1 ? amber : pine).opacity(0.11), in: RoundedRectangle(cornerRadius: 18))
                }
            }.padding(.horizontal, 12).padding(.top, 12)
            Text(verbatim: s.l("offer")).font(.footnote).padding(.horizontal)
            Label(s.l("local"), systemImage: "lock").font(.footnote.bold()).padding(10)
        }.multilineTextAlignment(.center)
    }

    private var checkout: some View {
        VStack(spacing: 10) {
            Text(verbatim: s.l("renewal")).font(.footnote).fixedSize(horizontal: false, vertical: true)
            if store.processing || store.loading {
                ProgressView()
            } else if store.pro {
                Text(verbatim: s.l("owned")).bold()
            } else if let product = store.product {
                actions {
                    Text(verbatim: product.displayPrice + " " + s.l("per_year")).font(.title2.bold())
                    Spacer()
                    Button(s.l("unlock")) { Task { await store.transact(restore: false) } }
                        .buttonStyle(.borderedProminent).tint(pine)
                }
            } else {
                actions {
                    Text(verbatim: s.l("unavailable"))
                    Button(s.l("retry")) { Task { await store.load() } }.accessibilityIdentifier("retry")
                }
            }
            if !store.status.isEmpty && store.status != "owned" {
                Text(verbatim: s.l(store.status))
            }
            Button(s.l("restore")) { Task { await store.transact(restore: true) } }
                .disabled(store.processing).font(.subheadline)
            actions {
                Button(s.l("privacy")) { web = true }.accessibilityIdentifier("privacy")
                Spacer()
                Link(s.l("terms"), destination: terms).accessibilityIdentifier("terms")
            }.font(.footnote.bold()).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }.padding().background(.thickMaterial)
    }

    var body: some View {
        Group {
            if textSize >= .xxLarge {
                ScrollView {
                    benefits
                    checkout
                }
            } else {
                VStack(spacing: 0) {
                    ScrollView { benefits }
                    checkout
                }
            }
        }.overlay(alignment: .topTrailing) {
            Button {
                s.page = nil
            } label: {
                Image(systemName: "xmark").padding(13).background(.regularMaterial, in: Circle())
            }.padding()
        }.task {
            store.status = ""
            await store.refresh()
            if store.product == nil && !store.loading { await store.load() }
        }
    }
}
