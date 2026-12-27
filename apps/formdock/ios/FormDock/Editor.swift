import PDFKit
import StoreKit
import SwiftUI

private enum Tool: Int, Identifiable {
    case vault, sign, text, range, review, pro
    var id: Int { rawValue }
}

struct Editor: View {
    let id: UUID
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @Environment(\.requestReview) var requestReview
    @Environment(\.openURL) var openURL
    @State private var doc: PDFDocument?
    @State private var selected: UUID?
    @State private var undo: [[Field]] = []
    @State private var redo: [[Field]] = []
    @State private var tool: Tool?
    @State private var text = ""
    @State private var editing: UUID?
    @State private var certificate = false
    @State private var success = false
    @State private var rating = false
    @State private var resumeReview = false
    @State private var targets: Set<Int> = []
    @State private var message: String?

    var draft: Draft? { model.draft(id) }
    var chosen: Field? { draft?.fields.first { $0.id == selected } }

    var body: some View {
        VStack(spacing: 0) {
            if let draft {
                header(draft)
                if let page = doc?.page(at: draft.page) {
                    VStack(spacing: 4) {
                        PageCanvas(
                            page: page, fields: draft.fields.filter { $0.page == draft.page }, selection: selected,
                            select: { selected = $0 },
                            change: { item in
                                guard var next = self.draft,
                                    let i = next.fields.firstIndex(where: { $0.id == item.id })
                                else { return }
                                next.fields[i] = item
                                apply(next)
                            }
                        ).id(draft.page).padding(.horizontal, 18).padding(.top, 12)
                        ZStack {
                            Color.clear
                            if let chosen { actions(draft, chosen) }
                        }.frame(height: 48)
                    }.padding(.bottom, 10).background { GridPaper().background(Color.subtle) }
                } else {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                toolbarItems
            }
        }.background(Color.paper).foregroundStyle(Color.ink).buttonStyle(.plain).toolbar(
            .hidden, for: .navigationBar
        )
        .task {
            guard let draft, doc == nil else { return }
            let source = model.source(id)
            do {
                let data = try await Task.detached(priority: .userInitiated) { try Disk.source(source, draft) }
                    .value
                guard let pdf = PDFDocument(data: data), pdf.pageCount == draft.count else {
                    throw Failure.damaged
                }
                doc = pdf
                certificate = draft.hasDigitalSignature
            } catch { message = localized("damaged") }
        }
        .sheet(item: $tool, onDismiss: sheetClosed) { route in
            switch route {
            case .vault, .sign:
                VaultView(
                    signing: route == .sign,
                    insert: {
                        insert($0)
                        tool = nil
                    })
            case .text: textSheet
            case .range: rangeSheet
            case .review:
                if let draft {
                    Checklist(
                        draft: draft,
                        jump: {
                            jump($0)
                            tool = nil
                        }, completed: { success = true })
                }
            case .pro: PaywallView()
            }
        }
        .alert(localized("cert"), isPresented: $certificate) {
            Button("OK") {}
        } message: {
            Text(localized("warning"))
        }
        .alert(localized("enjoy"), isPresented: $rating) {
            Button(localized("yes")) { requestReview() }
            Button(localized("notYet")) { openURL(feedback) }
            Button(localized("cancel"), role: .cancel) {}
        }
        .notice($message)
        .onChange(of: model.error) { _, error in
            if let error {
                message = error
                model.error = nil
            }
        }
    }

    private func sheetClosed() {
        if resumeReview {
            resumeReview = false
            if store.pro { tool = .review }
        } else if success {
            success = false
            rating = message == nil && model.error == nil && model.requestRating()
        }
    }

    func header(_ draft: Draft) -> some View {
        VStack(spacing: 8) {
            HStack {
                Image(systemName: "lock.fill").foregroundStyle(Color.muted)
                Text(draft.name).fixedSize(horizontal: false, vertical: true)
                Text("· \(draft.page+1)/\(draft.count)").monospacedDigit().fixedSize()
            }.font(.subheadline.weight(.semibold)).accessibilityIdentifier("document")
            if draft.hasDigitalSignature {
                Button {
                    certificate = true
                } label: {
                    Certificate()
                }
            }
            HStack(spacing: 4) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left").frame(width: 38, height: 44)
                }.accessibilityIdentifier("back")
                Button {
                    history(back: true)
                } label: {
                    Image(systemName: "arrow.uturn.backward").frame(width: 40, height: 44)
                }.disabled(undo.isEmpty).opacity(undo.isEmpty ? 0.4 : 1)
                Button {
                    history(back: false)
                } label: {
                    Image(systemName: "arrow.uturn.forward").frame(width: 40, height: 44)
                }.disabled(redo.isEmpty).opacity(redo.isEmpty ? 0.4 : 1)
                Spacer()
                Button {
                    if model.ledger.allowed(id, pro: store.pro) {
                        tool = .review
                    } else {
                        resumeReview = true
                        tool = .pro
                    }
                } label: {
                    Text(localized("export")).slab(height: 42)
                }.fixedSize(horizontal: false, vertical: true)
                    .disabled(doc == nil).accessibilityIdentifier("export")
            }
            DocumentInspectionBar(inspection: draft.inspection, page: draft.page, jump: jump)
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }

    func actions(_ draft: Draft, _ item: Field) -> some View {
        HStack(spacing: 4) {
            Button {
                duplicate(Array(0..<draft.count))
            } label: {
                Label(localized("allPages"), systemImage: "square.on.square").font(.subheadline.bold())
                    .padding(.horizontal, 14).frame(minHeight: 44).foregroundStyle(Color.paper).background(
                        Color.ink, in: Capsule())
            }.accessibilityIdentifier("duplicate")
            Button {
                targets = []
                tool = .range
            } label: {
                Image(systemName: "square.stack.3d.up").frame(width: 38, height: 44)
            }
            .accessibilityLabel(localized("choose")).accessibilityIdentifier("range")
            if item.kind == .text || item.kind == .date {
                Button {
                    editing = item.id
                    text = item.value
                    tool = .text
                } label: {
                    Image(systemName: "pencil").frame(width: 38, height: 44)
                }
                .accessibilityIdentifier("edit")
            }
            Button {
                var next = draft
                next.fields.removeAll { $0.id == item.id }
                apply(next)
                selected = nil
            } label: {
                Image(systemName: "trash").foregroundStyle(Color.danger).frame(width: 38, height: 44)
            }
            .accessibilityIdentifier("deleteField")
        }.padding(.horizontal, 8)
    }

    var toolbarItems: some View {
        HStack(alignment: .top, spacing: 1) {
            button("shortVault", "tray") { tool = .vault }
            button("sign", "signature") { tool = .sign }
            button("text", "textformat") {
                editing = nil
                text = ""
                tool = .text
            }
            button("check", "checkmark.square") { insert(Field(page: 0, kind: .check, wNorm: 0.055, hNorm: 0.04)) }
            button("date", "calendar") { insert(Field(page: 0, kind: .date, value: today(), wNorm: 0.3)) }
        }.padding(7).background(Color.panel)
    }

    func button(_ key: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        let highlight = key == "sign" && chosen?.autograph != nil
        return Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: symbol).font(.title2)
                Text(localized(key)).font(.caption.weight(.semibold)).minimumScaleFactor(0.75)
                    .multilineTextAlignment(
                        .center)
            }.frame(maxWidth: .infinity, minHeight: 60).foregroundStyle(highlight ? Color.brass : Color.ink)
                .background(highlight ? Color.brass.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 8))
        }.accessibilityIdentifier(key)
    }

    var textSheet: some View {
        NavigationStack {
            Form { TextField(localized("text"), text: $text).accessibilityIdentifier("input") }
                .navigationTitle(localized("text")).toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(localized("cancel")) { tool = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(localized("save")) {
                            if var next = draft, let index = next.fields.firstIndex(where: { $0.id == editing }) {
                                next.fields[index].value = text.trimmed
                                apply(next)
                            } else {
                                insert(Field(page: 0, kind: .text, value: text.trimmed))
                            }
                            tool = nil
                        }.disabled(text.trimmed.isEmpty).accessibilityIdentifier("save")
                    }
                }
        }.presentationDetents([.medium, .large])
    }

    var rangeSheet: some View {
        NavigationStack {
            List(0..<(draft?.count ?? 0), id: \.self) { index in
                if index != draft?.page {
                    Button {
                        if !targets.insert(index).inserted { targets.remove(index) }
                    } label: {
                        Label(
                            localized("page") + " \(index+1)",
                            systemImage: targets.contains(index) ? "checkmark.circle.fill" : "circle")
                    }
                }
            }.navigationTitle(localized("choose")).toolbar {
                Button(localized("apply")) {
                    duplicate(Array(targets))
                    tool = nil
                }.disabled(targets.isEmpty)
            }
        }
    }

    func jump(_ index: Int) {
        guard var next = draft else { return }
        next.page = index
        if model.commit(next) { selected = nil }
    }

    func insert(_ new: Field) {
        guard var next = draft else { return }
        var item = new
        item.page = next.page
        let existing = next.fields.filter { $0.page == next.page }
        if item.autograph != nil {
            item.wNorm = 0.55
            item.hNorm = 0.14
        }
        item.yNorm = 0.3 + CGFloat(existing.count % 7) * 0.075
        if next.demo {
            let options: [Int]
            switch item.kind {
            case .signature, .initials: options = [4]
            case .date: options = [1]
            case .check: options = [3]
            case .text: options = [0, 2, 1]
            }
            for slot in options {
                let area = Demo.areas[slot]
                if existing.contains(where: { $0.rect(in: Demo.size).intersects(area) }) { continue }
                let sample = Demo.field(next.page, slot: slot)
                item.xNorm = sample.xNorm
                item.yNorm = sample.yNorm
                item.wNorm = sample.wNorm
                item.hNorm = sample.hNorm
                break
            }
        }
        next.fields.append(item)
        apply(next)
        selected = item.id
    }

    func duplicate(_ pages: [Int]) {
        guard var next = draft, let chosen else { return }
        next.duplicate(chosen, pages: pages)
        apply(next)
    }
    func apply(_ next: Draft) {
        guard let previous = draft, model.commit(next) else { return }
        undo.append(previous.fields)
        if undo.count > 60 { undo.removeFirst() }
        redo = []
    }
    func history(back: Bool) {
        guard var next = draft, let fields = back ? undo.last : redo.last else { return }
        let previous = next.fields
        next.fields = fields
        guard model.commit(next) else { return }
        if back {
            redo.append(previous)
            undo.removeLast()
        } else {
            undo.append(previous)
            redo.removeLast()
        }
        selected = nil
    }
}

struct Checklist: View {
    let draft: Draft
    let jump: (Int) -> Void
    let completed: () -> Void
    @EnvironmentObject var model: Workspace
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State private var file: URL?
    @State private var share = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(draft.name).font(.headline).textSelection(.enabled)
                    Text("\(draft.count) " + localized("pages")).monospacedDigit()
                    if draft.hasDigitalSignature { Text(localized("warning")).foregroundStyle(Color.danger) }
                }
                if let file {
                    Label(localized("verified"), systemImage: "checkmark.seal.fill").foregroundStyle(Color.success)
                        .accessibilityIdentifier("verified")
                    Button(localized("share"), systemImage: "square.and.arrow.up") { share = true }
                    Button(localized("print"), systemImage: "printer") {
                        let printer = UIPrintInteractionController.shared
                        printer.printingItem = file
                        printer.present(animated: true, completionHandler: nil)
                    }
                } else {
                    let inspection = draft.inspection
                    Section(localized("inspection")) {
                        ForEach(inspection.states.indices, id: \.self) { page in
                            let state = inspection.states[page]
                            Button {
                                jump(page)
                            } label: {
                                HStack {
                                    Text(localized("page") + " \(page+1)")
                                    Spacer()
                                    Text(localized(state == .filled ? "unsigned" : state.rawValue))
                                        .foregroundStyle(
                                            state == .signed ? Color.success : .warn)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(localized("export")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(localized("done")) { dismiss() }.accessibilityIdentifier("done") }
            .safeAreaInset(edge: .bottom) {
                if file == nil {
                    Button {
                        Task {
                            do {
                                file = try await model.export(draft, pro: store.pro)
                                completed()
                            } catch Failure.verification {
                                self.error = localized("verifyError")
                            } catch Failure.damaged {
                                self.error = localized("damaged")
                            } catch {
                                self.error = localized("saveError")
                            }
                        }
                    } label: {
                        Text(localized("confirm")).slab()
                    }.padding().accessibilityIdentifier("confirm")
                }
            }
            .disabled(model.busy).overlay { if model.busy { ProgressView().plate() } }
            .interactiveDismissDisabled(model.busy)
            .sheet(isPresented: $share) { if let file { Activity(items: [file]) } }
            .notice($error)
        }
    }
}
