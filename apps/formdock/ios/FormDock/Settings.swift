import StoreKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var store: Store
    @Environment(\.openURL) var openURL
    @Environment(\.dismiss) var dismiss
    @AppStorage("ink") var ink = Ink.black.rawValue
    @AppStorage("dateFormat") var format = "MM/dd/yyyy"
    @State private var privacy = false
    @State private var vault = false
    @State private var pro = false
    @State private var backup = false
    @State private var languages = false

    static func rate(using openURL: OpenURLAction) {
        let id = Bundle.main.object(forInfoDictionaryKey: "APP_STORE_ID") as? String ?? "6852371761"
        if let url = URL(string: "https://apps.apple.com/app/id\(id)?action=write-review") { openURL(url) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        pro = true
                    } label: {
                        HStack {
                            Image(uiImage: UIImage(named: "Nib") ?? UIImage(systemName: "signature")!)
                                .resizable().frame(width: 48, height: 48).clipShape(
                                    RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading) {
                                Text(verbatim: "FormDock Pro").font(.display(23))
                                Text(localized(store.pro ? "unlocked" : "lifetime")).font(.subheadline)
                            }
                            Spacer()
                            Image(systemName: store.pro ? "checkmark.seal.fill" : "chevron.right")
                        }.padding(.vertical, 8)
                    }.disabled(store.pro).accessibilityIdentifier("pro")
                }
                Section {
                    Button {
                        languages = true
                    } label: {
                        LabeledContent(localized("language"), value: Languages.title(model.language))
                    }.accessibilityIdentifier("language")
                    Button(localized("privacy"), systemImage: "hand.raised") { privacy = true }
                        .accessibilityIdentifier(
                            "privacy")
                }
                Section {
                    Picker(localized("ink"), selection: $ink) {
                        ForEach(Ink.allCases, id: \.rawValue) { color in
                            Text(localized(color.rawValue)).tag(color.rawValue)
                        }
                    }
                    Picker(localized("format"), selection: $format) {
                        ForEach(["MM/dd/yyyy", "dd/MM/yyyy", "yyyy-MM-dd", "dd.MM.yyyy"], id: \.self) { pattern in
                            Text(pattern).tag(pattern)
                        }
                    }
                    Button(localized("vault"), systemImage: "tray") { vault = true }
                    Button(localized("backup"), systemImage: "arrow.triangle.2.circlepath") { backup = true }
                }
                Section {
                    Button(localized("rate"), systemImage: "star") { Self.rate(using: openURL) }
                    Link(destination: feedback) { Label(localized("feedback"), systemImage: "envelope") }
                    NavigationLink(localized("licenses")) {
                        ScrollView {
                            Text(verbatim: license).font(.footnote).padding().textSelection(.enabled)
                        }.navigationTitle(localized("licenses"))
                    }
                }
            }.id(model.language).scrollContentBackground(.hidden).background(Color.paper)
                .navigationTitle(localized("settings")).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(localized("done")) { dismiss() }.accessibilityIdentifier("done") }
                .navigationDestination(isPresented: $languages) {
                    List(Languages.codes, id: \.self) { code in
                        Button {
                            model.language = code
                            languages = false
                        } label: {
                            HStack {
                                Text(Languages.title(code))
                                Spacer()
                                if model.language == code { Image(systemName: "checkmark") }
                            }
                        }.accessibilityIdentifier("lang-" + code)
                    }.navigationTitle(localized("language"))
                }
                .sheet(isPresented: $privacy) { Privacy() }
                .sheet(isPresented: $vault) { VaultView() }
                .sheet(isPresented: $backup) { BackupView() }
                .fullScreenCover(isPresented: $pro) { PaywallView() }
        }
    }
    private var license: String {
        guard let url = Bundle.main.url(forResource: "OFL-BricolageGrotesque", withExtension: "txt"),
            let contents = try? String(contentsOf: url, encoding: .utf8)
        else { return localized("damaged") }
        return contents
    }
}

struct BackupView: View {
    private struct Snapshot: Identifiable {
        let url: URL
        var id: URL { url }
    }

    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    @State private var backup: Snapshot?
    @State private var picker = false
    @State private var picked: URL?
    @State private var candidate: Data?
    @State private var message: String?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(localized("backupExport"), systemImage: "square.and.arrow.up") {
                        do {
                            backup = Snapshot(url: try model.backupCopy())
                        } catch { message = localized("saveError") }
                    }
                    Button(localized("backupImport"), systemImage: "square.and.arrow.down") { picker = true }
                } footer: {
                    Text(localized("sensitive"))
                }
            }.navigationTitle(localized("backup")).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(localized("done")) { dismiss() } }
                .sheet(item: $backup) { snapshot in
                    Activity(items: [snapshot.url]).onDisappear {
                        try? FileManager.default.removeItem(at: snapshot.url.deletingLastPathComponent())
                    }
                }
                .sheet(isPresented: $picker, onDismiss: prepareRestore) {
                    PickerController(type: .json) { file in
                        picked = file
                        picker = false
                    }
                }
                .confirmationDialog(
                    localized("replace"),
                    isPresented: Binding(get: { candidate != nil }, set: { if !$0 { candidate = nil } }),
                    titleVisibility: .visible
                ) {
                    if let candidate {
                        Button(localized("backupImport"), role: .destructive) {
                            do {
                                try model.restore(candidate)
                                message = localized("restored")
                            } catch { message = localized("invalidBackup") }
                        }
                    }
                }.notice($message)
        }
    }
    private func prepareRestore() {
        guard let file = picked else { return }
        picked = nil
        defer { Disk.removeInboxCopy(file) }
        do {
            let bytes = try Data(contentsOf: file)
            try JSONDecoder().decode(Vault.self, from: bytes).validate()
            candidate = bytes
        } catch { message = localized("invalidBackup") }
    }
}

struct PaywallView: View {
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var privacy = false
    let icons = ["infinity", "tray.full", "square.3.layers.3d", "lock.shield"]

    var body: some View {
        VStack(spacing: 8) {
            ScrollView {
                VStack(spacing: 15) {
                    GridPaper().frame(height: 86).overlay {
                        if let icon = UIImage(named: "Nib") {
                            Image(uiImage: icon).resizable().frame(width: 72, height: 72)
                                .clipShape(RoundedRectangle(cornerRadius: 14)).shadow(radius: 4, y: 3)
                        }
                    }
                    Text("\(min(2,model.ledger.exports.count))/2 " + localized("used"))
                        .font(.footnote.bold()).monospacedDigit().foregroundStyle(Color.brass)
                    Text(localized("headline")).font(.display(35)).multilineTextAlignment(.center).fixedSize(
                        horizontal: false, vertical: true)
                    VStack(spacing: 16) {
                        ForEach(icons.indices, id: \.self) { i in
                            HStack(spacing: 12) {
                                Image(systemName: icons[i]).font(.title3).foregroundStyle(Color.brass)
                                    .frame(width: 38, height: 38).background(
                                        Color.brass.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(localized("benefit\(i)")).font(.subheadline.bold())
                                    Text(localized("detail\(i)")).font(.footnote).foregroundStyle(Color.muted)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }.fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(verbatim: "FormDock Pro").font(.display(20))
                            Text(localized("lifetime")).font(.footnote).foregroundStyle(Color.muted)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            Text(store.product?.displayPrice ?? "—").font(.display(26)).monospacedDigit()
                                .accessibilityIdentifier("price")
                            Text(localized("once")).font(.footnote.bold()).foregroundStyle(Color.brass)
                        }
                    }.plate(.brass)
                }.padding(.horizontal, 18).padding(.vertical, 6)
            }.scrollBounceBehavior(.basedOnSize)
                .overlay(alignment: .topTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark").frame(width: 38, height: 38).background(
                            Color.subtle, in: Circle())
                    }.accessibilityIdentifier("closePro").padding(.trailing, 16).padding(.top, 6)
                }
            VStack(spacing: 12) {
                Text(localized("promise")).font(.subheadline).foregroundStyle(Color.muted).fixedSize(
                    horizontal: false, vertical: true
                )
                .accessibilityIdentifier("promise")
                Button {
                    Task { await store.purchase() }
                } label: {
                    if store.working { ProgressView().slab() } else { Text(localized("unlock")).slab(height: 54) }
                }.disabled(store.working).accessibilityIdentifier("unlock")
                HStack(spacing: 14) {
                    Button(localized("restore")) { Task { await store.restore() } }.disabled(store.working)
                        .accessibilityIdentifier("restore")
                    Text(verbatim: "·")
                    Button(localized("privacy")) { privacy = true }.accessibilityIdentifier("privacy")
                }.font(.subheadline.bold()).foregroundStyle(Color.brass).frame(minHeight: 36)
            }.padding(.horizontal, 18).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }.foregroundStyle(Color.ink).background(Color.paper).buttonStyle(.plain)
            .sheet(isPresented: $privacy) { Privacy() }
            .task { await store.load() }
            .onChange(of: store.pro) { _, value in if value { dismiss() } }
            .notice($store.message)
    }
}
