import PDFKit
import SwiftUI

@main struct FormDockApp: App {
    @StateObject private var workspace: Workspace
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase
    private var appearance: ColorScheme? {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-uitest") {
                return ProcessInfo.processInfo.arguments.contains("-dark") ? .dark : .light
            }
        #endif
        return nil
    }

    init() {
        Task.detached(priority: .utility) { Disk.sweepTemporaryFiles() }
        var folder = URL.applicationSupportDirectory.appendingPathComponent("FormDock")
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-uitest") {
                folder = folder.appendingPathComponent("UITests")
                if ProcessInfo.processInfo.arguments.contains("-reset") {
                    try? FileManager.default.removeItem(at: folder)
                    UserDefaults.standard.set("en", forKey: "language")
                }
            }
        #endif
        _workspace = StateObject(wrappedValue: Workspace(directory: folder))
    }

    var body: some Scene {
        WindowGroup {
            Dock().environmentObject(workspace).environmentObject(store)
                .environment(\.locale, Locale(identifier: workspace.language))
                .tint(Color.brass).preferredColorScheme(appearance)
                .task { await store.refresh() }
                .onChange(of: phase) { _, phase in if phase == .active { Task { await store.refresh() } } }
        }
    }
}

private enum DockSheet: Int, Identifiable {
    case picker, settings, share, vault, original
    var id: Int { rawValue }
}

struct Certificate: View {
    var body: some View {
        Label(localized("cert"), systemImage: "exclamationmark.shield")
            .font(.caption.bold()).foregroundStyle(Color.danger).padding(4)
            .background(Color.danger.opacity(0.07), in: RoundedRectangle(cornerRadius: 2))
    }
}

struct Dock: View {
    @EnvironmentObject var model: Workspace
    @State private var sheet: DockSheet?
    @State private var selected: UUID?
    @State private var original: URL?
    @State private var deleting: Draft?
    @State private var filter = "all"
    @State private var pending: URL?
    @State private var importing = false
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Text(verbatim: "FormDock").font(.display(36)).lineLimit(1).minimumScaleFactor(0.55)
                    Spacer()
                    Button {
                        sheet = .share
                    } label: {
                        Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44)
                    }
                    .accessibilityIdentifier("share").accessibilityLabel(localized("share"))
                    Button {
                        sheet = .settings
                    } label: {
                        Image(systemName: "gearshape").frame(width: 44, height: 44)
                    }
                    .accessibilityIdentifier("settings").accessibilityLabel(localized("settings"))
                }.font(.title2).padding(.horizontal, 18).padding(.vertical, 12)
                ScrollView {
                    VStack(spacing: 22) {
                        if let draft = model.drafts.first {
                            active(draft)
                            filters
                            LazyVStack(spacing: 0) {
                                ForEach(model.drafts.filter { filter == "all" || $0.status == filter }) { draft in
                                    row(draft)
                                }
                            }
                        } else {
                            ContentUnavailableView(localized("empty"), systemImage: "doc.badge.plus")
                            Button(localized("sample")) {
                                do {
                                    let demo = try model.add(Demo.pdf(), name: Demo.name, demo: true)
                                    open(demo, demo.page)
                                } catch { model.error = localized("saveError") }
                            }
                        }
                    }.padding(.horizontal, 18).padding(.vertical, 8).id(model.language)
                }
                Divider()
                let layout =
                    type.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    Button {
                        sheet = .picker
                    } label: {
                        Label(localized("import"), systemImage: "plus").slab(height: 54)
                    }
                    .accessibilityIdentifier("import")
                    Button {
                        sheet = .vault
                    } label: {
                        Label(localized("vault"), systemImage: "tray").slab(.subtle, .ink, height: 54)
                    }
                    .accessibilityIdentifier("vault")
                }.padding(.horizontal, 18).padding(.vertical, 12).background(Color.panel)
            }.foregroundStyle(Color.ink).buttonStyle(.plain).background(Color.paper)
                .disabled(importing || !model.available)
                .overlay { if importing { ProgressView().plate() } }
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(item: $selected) { id in Editor(id: id) }
                .sheet(
                    item: $sheet,
                    onDismiss: {
                        guard let url = pending else { return }
                        pending = nil
                        importing = true
                        Task {
                            defer {
                                Disk.removeInboxCopy(url)
                                importing = false
                            }
                            do { open(try await model.importPDF(url), 0) } catch Failure.locked {
                                model.error = localized("locked_pdf")
                            } catch {
                                model.error = localized("invalidPDF")
                            }
                        }
                    }
                ) { route in
                    switch route {
                    case .picker:
                        PickerController { url in
                            pending = url
                            sheet = nil
                        }
                    case .vault: VaultView()
                    case .settings: SettingsView()
                    case .share: ShareCardView()
                    case .original: if let original { Activity(items: [original]) }
                    }
                }
                .confirmationDialog(
                    deleting?.name ?? "",
                    isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                    titleVisibility: .visible
                ) {
                    if let deleting { Button(localized("delete"), role: .destructive) { model.remove(deleting) } }
                }
                .notice($model.error)
        }
    }

    func open(_ draft: Draft, _ index: Int) {
        var next = draft
        next.page = index
        if model.commit(next) { selected = draft.id }
    }

    func active(_ draft: Draft) -> some View {
        let check = draft.inspection
        let target = check.blankPages.first.map { $0 - 1 } ?? draft.page
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(localized("inspection").uppercased(), systemImage: "scope").font(
                    .system(.caption, design: .monospaced).bold()
                ).tracking(0.7).foregroundStyle(Color.brass)
                Spacer()
                Circle().fill(draft.verified ? Color.success : .warn).frame(width: 6, height: 6)
                Text(localized(draft.verified ? "signed" : "draft")).font(.caption.bold()).foregroundStyle(
                    Color.muted)
            }
            Text(draft.name).font(.display(21)).fixedSize(horizontal: false, vertical: true)
            DocumentInspectionBar(inspection: check) { open(draft, $0) }
            let info = "\(check.filledPages)/\(draft.count) " + localized("filled")
            let warning =
                check.ready ? localized(draft.status) : localized("page") + " \(target+1) · " + localized("needs")
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(info)
                    Spacer()
                    Text(warning).foregroundStyle(check.ready ? Color.success : .warn)
                }.fixedSize()
                VStack(alignment: .leading) {
                    Text(info)
                    Text(warning).foregroundStyle(check.ready ? Color.success : .warn)
                }
            }.font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Color.muted)
            Button {
                open(draft, draft.page)
            } label: {
                HStack {
                    Text(localized("continue"))
                    Image(systemName: "arrow.right")
                }.slab(.ink, .paper, height: 45)
            }.accessibilityIdentifier("continue")
        }.plate()
    }

    var filters: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(["all", "needs", "signed", "ready"], id: \.self) { key in
                    let count = model.drafts.filter { key == "all" || $0.status == key }.count
                    Button {
                        filter = key
                    } label: {
                        Text(localized(key) + " \(count)").font(.subheadline.weight(.semibold)).monospacedDigit()
                            .padding(.vertical, 9).padding(.horizontal, 15)
                            .foregroundStyle(filter == key ? Color.paper : Color.ink)
                            .background(filter == key ? Color.ink : Color.subtle, in: Capsule())
                    }
                }
            }
        }.scrollIndicators(.hidden)
    }

    func row(_ draft: Draft) -> some View {
        let color: Color = draft.status == "needs" ? .warn : .success
        return Button {
            open(draft, draft.page)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: draft.verified ? "checkmark.seal.fill" : "signature").font(.title3)
                    .foregroundStyle(color).frame(width: 36, height: 36).background(
                        color.opacity(0.09), in: Circle())
                VStack(alignment: .leading, spacing: 6) {
                    Text(draft.name).font(.headline)
                    let layout =
                        type.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                    layout {
                        Text(
                            "\(draft.count) " + localized("pages") + "  ·  \(draft.fields.count) "
                                + localized("fields")
                        )
                        .foregroundStyle(Color.muted)
                        Spacer(minLength: 0)
                        if draft.hasDigitalSignature {
                            Certificate()
                        } else {
                            Text(localized(draft.status)).foregroundStyle(color)
                        }
                    }.font(.caption.weight(.semibold)).monospacedDigit()
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.muted)
            }.padding(.vertical, 16).contentShape(Rectangle())
        }.overlay(alignment: .bottom) { Divider().padding(.leading, 48) }
            .accessibilityIdentifier("documentRow")
            .contextMenu {
                Button(localized("original"), systemImage: "square.and.arrow.up") {
                    do {
                        let src = model.source(draft.id)
                        let data = try Disk.source(src, draft)
                        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
                            UUID().uuidString)
                        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        let copy = folder.appendingPathComponent(draft.name)
                        try data.write(to: copy, options: [.atomic, .completeFileProtection])
                        original = copy
                        sheet = .original
                    } catch { model.error = localized("damaged") }
                }
                Button(localized("copy"), systemImage: "doc.on.doc") {
                    do { _ = try model.add(Disk.source(model.source(draft.id), draft), name: draft.name) } catch {
                        model.error = localized("saveError")
                    }
                }
                Button(localized("delete"), systemImage: "trash", role: .destructive) { deleting = draft }
            }
    }
}
