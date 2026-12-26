import SwiftUI

struct VaultView: View {
    var signing = false
    var insert: ((Field) -> Void)?
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var profileID: UUID?
    @State private var edit: Profile?
    @State private var pad = false
    @State private var pending: Autograph?
    @State private var pro = false
    @State private var message: String?

    var profile: Profile {
        model.vault.profiles.first(where: { $0.id == profileID }) ?? model.vault.profiles[0]
    }

    var body: some View {
        NavigationStack {
            List {
                if signing { signatures }
                Section {
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(model.vault.profiles) { item in
                                Button {
                                    profileID = item.id
                                } label: {
                                    Text(item.name).padding(10).background(
                                        item.id == profile.id ? Color.brass.opacity(0.15) : Color.subtle,
                                        in: Capsule())
                                }
                            }
                        }
                    }.scrollIndicators(.hidden)
                    Button(localized("edit"), systemImage: "pencil") { edit = profile }.accessibilityIdentifier(
                        "editProfile")
                    Button(localized("business"), systemImage: "plus") {
                        if store.pro { edit = Profile(name: localized("businessName")) } else { pro = true }
                    }
                }
                Section(localized("vault")) {
                    ForEach(Profile.keys, id: \.self) { key in
                        chip(
                            localized(key), key == "today" ? today() : profile.values[key] ?? "",
                            date: key == "today"
                        )
                        .accessibilityIdentifier("chip-" + key)
                    }
                    ForEach(profile.custom.keys.sorted(), id: \.self) { key in chip(key, profile.custom[key] ?? "")
                    }
                }
                if !signing { signatures }
            }.navigationTitle(localized(signing ? "sign" : "vault")).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(localized("done")) { dismiss() }.accessibilityIdentifier("done") }
                .scrollContentBackground(.hidden).background(Color.paper)
                .sheet(item: $edit) { item in
                    ProfileEditor(profile: item) { next in
                        var vault = model.vault
                        vault.profiles.removeAll { $0.id == item.id }
                        if let next { vault.profiles.insert(next, at: 0) }
                        try model.save(vault)
                        profileID = next?.id
                        edit = nil
                    }
                }
                .sheet(
                    isPresented: $pad,
                    onDismiss: {
                        if let signature = pending {
                            pending = nil
                            insert?(Field(page: 0, kind: signature.kind, autograph: signature))
                        }
                    }
                ) {
                    SignaturePadView { signature in
                        var vault = model.vault
                        vault.signatures.append(signature)
                        try model.save(vault)
                        pending = signature
                        pad = false
                    }
                }
                .fullScreenCover(isPresented: $pro) { PaywallView() }
                .notice($message)
        }
    }

    func chip(_ title: String, _ value: String, date: Bool = false) -> some View {
        Button {
            if value.trimmed.isEmpty || insert == nil {
                edit = profile
            } else {
                insert?(Field(page: 0, kind: date ? .date : .text, value: value, reused: true))
            }
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(title).font(.subheadline.bold()).foregroundStyle(Color.ink)
                    if !value.isEmpty { Text(value).foregroundStyle(Color.muted) }
                }
                Spacer()
                Image(systemName: value.trimmed.isEmpty || insert == nil ? "pencil" : "plus.circle")
            }
        }
    }

    var signatures: some View {
        Section(localized("sign")) {
            ForEach(model.vault.signatures) { signature in
                Button {
                    insert?(Field(page: 0, kind: signature.kind, autograph: signature, reused: true))
                } label: {
                    HStack {
                        Text(localized(signature.kind.rawValue))
                        Spacer()
                        Image(uiImage: SignaturePadView.thumbnail(signature)).resizable().scaledToFit()
                            .frame(width: 135, height: 56).background(
                                .white, in: RoundedRectangle(cornerRadius: 8))
                    }
                }.swipeActions {
                    Button(role: .destructive) {
                        var vault = model.vault
                        vault.signatures.removeAll { $0.id == signature.id }
                        do { try model.save(vault) } catch { message = localized("saveError") }
                    } label: {
                        Label(localized("delete"), systemImage: "trash")
                    }
                }
            }
            Button(localized("newSign"), systemImage: "signature") {
                if !store.pro && !model.vault.signatures.isEmpty { pro = true } else { pad = true }
            }.accessibilityIdentifier("newSign")
        }
    }
}

struct ProfileEditor: View {
    @State var profile: Profile
    let save: (Profile?) throws -> Void
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var custom = ""
    @State private var message: String?
    @State private var pro = false
    @State private var deleting = false

    var body: some View {
        NavigationStack {
            Form {
                TextField(localized("profile"), text: $profile.name)
                Section(localized("vault")) {
                    ForEach(Array(Profile.keys.dropLast()), id: \.self) { key in
                        TextField(
                            localized(key),
                            text: Binding(get: { profile.values[key] ?? "" }, set: { profile.values[key] = $0 })
                        ).accessibilityIdentifier(key)
                    }
                    LabeledContent(localized("today"), value: today())
                }
                Section {
                    ForEach(profile.custom.keys.sorted(), id: \.self) { key in
                        LabeledContent(key) {
                            TextField(
                                key,
                                text: Binding(
                                    get: { profile.custom[key] ?? "" }, set: { profile.custom[key] = $0 }))
                        }
                        .swipeActions {
                            Button(localized("delete"), role: .destructive) { profile.custom[key] = nil }
                        }
                    }
                    TextField(localized("custom"), text: $custom)
                    Button(localized("add")) {
                        if store.pro {
                            profile.custom[custom.trimmed] = ""
                            custom = ""
                        } else {
                            pro = true
                        }
                    }.disabled(custom.trimmed.isEmpty || profile.custom[custom.trimmed] != nil)
                }
                if model.vault.profiles.count > 1 && model.vault.profiles.contains(where: { $0.id == profile.id })
                {
                    Button(localized("delete"), role: .destructive) { deleting = true }
                }
            }.navigationTitle(localized("profile")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(localized("cancel")) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(localized("save")) { commit(profile) }.disabled(profile.name.trimmed.isEmpty)
                            .accessibilityIdentifier("save")
                    }
                }.confirmationDialog(profile.name, isPresented: $deleting) {
                    Button(localized("delete"), role: .destructive) { commit(nil) }
                }.notice($message).fullScreenCover(isPresented: $pro) { PaywallView() }
        }
    }

    func commit(_ next: Profile?) {
        do { try save(next) } catch { message = localized("saveError") }
    }
}

struct SignaturePadView: View {
    let save: (Autograph) throws -> Void
    @Environment(\.dismiss) var dismiss
    @State private var kind: Kind = .signature
    @State private var ink = Ink(rawValue: UserDefaults.standard.string(forKey: "ink") ?? "") ?? .black
    @State private var strokes: [[Sample]] = []
    @State private var message: String?
    var signature: Autograph { Autograph(kind: kind, ink: ink, strokes: strokes) }

    static func thumbnail(_ signature: Autograph) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 250, height: 100)).image { _ in
            PDFEngine.stroke(signature, rect: CGRect(x: 5, y: 2, width: 240, height: 96))
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Picker(localized("sign"), selection: $kind) {
                    Text(localized("signature")).tag(Kind.signature)
                    Text(localized("initials")).tag(Kind.initials)
                }.pickerStyle(.segmented)
                Pad(signature: signature, strokes: $strokes).aspectRatio(2.5, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.hair).allowsHitTesting(false))
                    .accessibilityIdentifier("pad")
                Picker(localized("ink"), selection: $ink) {
                    ForEach(Ink.allCases, id: \.self) { color in Text(localized(color.rawValue)).tag(color) }
                }.pickerStyle(.segmented)
                HStack {
                    Button {
                        _ = strokes.popLast()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    Spacer()
                    Button(localized("clear")) { strokes.removeAll() }
                }
                Button {
                    do { try save(signature) } catch { message = localized("saveError") }
                } label: {
                    Text(localized("save")).slab()
                }.disabled(!signature.valid).opacity(signature.valid ? 1 : 0.45)
                    .accessibilityIdentifier("saveSignature")
                Spacer()
            }.padding().background(Color.paper).navigationTitle(localized("newSign"))
                .toolbar { Button(localized("cancel")) { dismiss() } }.notice($message)
        }
    }
}

private struct Pad: UIViewRepresentable {
    var signature: Autograph
    @Binding var strokes: [[Sample]]
    func makeUIView(context: Context) -> DrawingSurface {
        let view = DrawingSurface()
        view.backgroundColor = .white
        view.isAccessibilityElement = true
        view.accessibilityLabel = localized("signature")
        return view
    }
    func updateUIView(_ view: DrawingSurface, context: Context) {
        view.signature = signature
        view.persist = { strokes = $0 }
        view.setNeedsDisplay()
    }
}

private final class DrawingSurface: UIView {
    var signature = Autograph(kind: .signature, ink: .black, strokes: [])
    var persist: (([[Sample]]) -> Void)?
    override func draw(_ rect: CGRect) { PDFEngine.stroke(signature, rect: bounds) }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        signature.strokes.append([])
        capture(touches, event)
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { capture(touches, event) }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { capture(touches, event) }
    func capture(_ touches: Set<UITouch>, _ event: UIEvent?) {
        guard let touch = touches.first, !signature.strokes.isEmpty else { return }
        let i = signature.strokes.count - 1
        for sample in event?.coalescedTouches(for: touch) ?? [touch] {
            let point = sample.location(in: self)
            signature.strokes[i].append(
                Sample(x: min(1, max(0, point.x / bounds.width)), y: min(1, max(0, point.y / bounds.height))))
        }
        persist?(signature.strokes)
        setNeedsDisplay()
    }
}
