import SwiftUI
import PhotosUI
import AVFoundation

struct Camera: UIViewControllerRepresentable {
    var result: (Data?) -> Void
    func makeCoordinator() -> Delegate { Delegate(result) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController,context: Context) {}
    final class Delegate: NSObject,UINavigationControllerDelegate,UIImagePickerControllerDelegate {
        let result: (Data?) -> Void
        init(_ callback: @escaping (Data?) -> Void) { result = callback }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { result(nil) }
        func imagePickerController(_ picker: UIImagePickerController,didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey:Any]) {
            result((info[.originalImage] as? UIImage)?.jpegData(compressionQuality:0.96) ?? Data())
        }
    }
}

struct PhotoTools: View {
    let job: UUID
    let photos: [Photo]
    var readOnly = false
    var prepare: () -> Bool = { true }
    var save: ([Photo]) throws -> Void = { _ in }
    @EnvironmentObject var store: Journal
    @EnvironmentObject var prefs: Preferences
    @State var open: Photo?
    @State var camera = false
    @State var files = false
    @State var picker = false
    @State var denied = false
    @State var working = false
    @State var failed = false
    @State var selection = [PhotosPickerItem]()
    var t: Catalog { prefs.t }
    var body: some View {
        VStack(alignment:.leading) {
            if !photos.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(photos) { p in
                            Button { open = p } label: {
                                Evidence(url:store.disk.url(job,p),marks:p.marks)
                                    .frame(width:74,height:74).clipShape(RoundedRectangle(cornerRadius:10))
                            }
                        }
                    }
                }
            }
            if !readOnly && photos.count < 8 {
                if denied {
                    Text(t("denied")).font(.subheadline)
                    Button(t("openSettings")) { UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!) }
                }
                HStack {
                    Button { launchCamera() } label: { Label(t("camera"),systemImage:"camera") }
                    Spacer()
                    Button { if prepare() { picker = true } } label: { Label(t("library"),systemImage:"photo") }
                    Spacer()
                    Button { if prepare() { files = true } } label: { Label(t("files"),systemImage:"folder") }
                    if working { ProgressView() }
                }.disabled(working).font(.subheadline).lineLimit(1).minimumScaleFactor(0.75).frame(minHeight:44)
            }
        }.buttonStyle(.borderless)
        .photosPicker(isPresented:$picker,selection:$selection,maxSelectionCount:max(1,8-photos.count),
                      matching:.images,preferredItemEncoding:.current)
        .onChange(of:selection) { _,items in
            guard !items.isEmpty else { return }
            selection = []
            ingest(items) { item in
                guard let data = try await item.loadTransferable(type:Data.self) else { throw FieldError.media }
                return data
            }
        }
        .fileImporter(isPresented:$files,allowedContentTypes:[.image],allowsMultipleSelection:true) { result in
            do {
                let urls = try result.get()
                guard urls.count <= 8-photos.count else { throw FieldError.invalid }
                ingest(urls) { url in
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    return try Data(contentsOf:url,options:.mappedIfSafe)
                }
            } catch { failed = true }
        }
        .fullScreenCover(isPresented:$camera) {
            Camera { data in
                camera = false
                if let data { ingest([data]) { $0 } }
            }.ignoresSafeArea()
        }
        .sheet(item:$open) { photo in
            Markup(url:store.disk.url(job,photo),photo:photo,initialMarks:photo.marks,readOnly:readOnly) { updated in
                try save(photos.map { $0.id == updated.id ? updated : $0 })
            }
        }
        .alert(t("failed"),isPresented:$failed) { Button(t("ok")) {} } message: { Text(t("photoError")) }
    }
    func launchCamera() {
        guard prepare() else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-denyCamera") { denied = true; return }
        #endif
        Task {
            guard UIImagePickerController.isSourceTypeAvailable(.camera),
                  await AVCaptureDevice.requestAccess(for:.video) else { denied = true; return }
            denied = false
            camera = true
        }
    }
    func ingest<A>(_ input: [A], read: @escaping (A) async throws -> Data) {
        working = true
        Task {
            defer { working = false }
            var updated = photos
            do {
                for source in input {
                    let raw = try await read(source)
                    let photo = Photo(), disk = store.disk, id = job
                    try await Task.detached(priority:.userInitiated) {
                        try autoreleasepool {
                            try disk.put(Media.original(raw),job:id,photo:photo)
                        }
                    }.value
                    updated.append(photo)
                    do { try save(updated) }
                    catch { try? FileManager.default.removeItem(at:disk.url(id,photo)); throw error }
                }
            } catch { failed = true }
        }
    }
}
struct Markup: View {
    let url: URL
    @State var photo: Photo
    let initialMarks: [Mark]
    let readOnly: Bool
    let save: (Photo) throws -> Void
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var prefs: Preferences
    @State var tool = Tool.pin
    @State var frame = CGRect.zero
    @State var drawing: Mark?
    @State var failed = false
    func local(_ p: CGPoint) -> CGPoint {
        CGPoint(x:(p.x-frame.minX)/max(1,frame.width),y:(p.y-frame.minY)/max(1,frame.height))
    }
    var body: some View {
        let t = prefs.t
        NavigationStack {
            VStack {
                Evidence(url:url,marks:photo.marks+[drawing].compactMap { $0 },limit:2048,onFrame:{ frame = $0 })
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance:0).onChanged { value in
                        if !readOnly && frame.contains(value.startLocation) {
                            drawing = Mark(tool,local(value.startLocation),local(value.location))
                        }
                    }.onEnded { _ in
                        if let drawing { photo.marks.append(drawing) }
                        drawing = nil
                    })
                Text(utc(photo.time)).font(.mono(12))
                if !readOnly {
                    Picker("",selection:$tool) {
                        ForEach(Tool.allCases,id:\.self) { Text(t($0.rawValue)).tag($0) }
                    }.pickerStyle(.segmented)
                    Button(t("undo")) { _ = photo.marks.popLast() }.disabled(photo.marks.isEmpty)
                }
                ShareLink(item:url) { Label(t("original"),systemImage:"square.and.arrow.up") }
            }.padding().toolbar {
                Button(t("done")) {
                    do { if !readOnly { try save(photo) }; dismiss() } catch { failed = true }
                }
            }.alert(t("failed"),isPresented:$failed) { Button(t("ok")) {} }
        }
        .interactiveDismissDisabled(!readOnly && (drawing != nil || photo.marks != initialMarks))
    }
}

struct Editor: View {
    let job: Job
    @State var item: Issue
    @EnvironmentObject var store: Journal
    @EnvironmentObject var prefs: Preferences
    @Environment(\.dismiss) var dismiss
    @State var custom = ""
    @State var adding = ""
    @State private var showCustom = false
    @State private var writer = DraftWriter()
    @Environment(\.scenePhase) private var phase
    var t: Catalog { prefs.t }
    var locked: Bool { job.archived || item.locked || item.first.visit < job.visit }
    var rooms: [String] { store.job?.rooms ?? job.rooms }
    var trades: [String] { store.job?.trades ?? job.trades }
    private func draftSave() -> () -> Bool {
        { [store, id = job.id, snapshot = item] in
            store.run { try store.edit(id) { try $0.save(snapshot) } }
        }
    }
    func commit() -> Bool {
        guard !locked else { return true }
        return writer.flush(replacingWith:draftSave())
    }
    func text(_ path: WritableKeyPath<Issue,String>) -> Binding<String> {
        Binding(get:{ item[keyPath:path] },set:{ value in
            item[keyPath:path] = value
            writer.schedule(draftSave())
        })
    }
    func options(_ key: String, _ list: [String], _ selection: Binding<String>) -> some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack {
                ForEach(list,id:\.self) { v in
                    Button { selection.wrappedValue = v; _ = commit() } label: { Text(t.field(v)).chip(selection.wrappedValue == v) }
                }
                Button("+ "+t(key)) { custom = ""; adding = key; showCustom = true }
            }.buttonStyle(.borderless)
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                if !locked {
                    Section {
                        TextField(t("title"),text:text(\.title))
                        options("room",rooms,$item.room)
                        options("trade",trades,$item.trade)
                        TextField(t("note"),text:text(\.first.note),axis:.vertical).lineLimit(2...12)
                        PhotoTools(job:job.id,photos:item.first.photos,prepare:commit) { list in
                            var updated = item
                            updated.first.photos = list
                            try store.edit(job.id) { try $0.save(updated) }
                            writer.cancel()
                            item = updated
                        }
                    }
                } else {
                    Section { Text(t.field(item.title)).bold(); Text(t.field(item.room)+" / "+t.field(item.trade)) }
                    ForEach(Array((item.rounds+[item.pending].compactMap { $0 }).enumerated()),id:\.offset) { i,r in
                        Section("V\(r.visit) · "+t(i >= item.rounds.count ? "draft" : r.state.rawValue)) {
                            Text(utc(r.time)).font(.mono(13))
                            if !r.note.isEmpty { Text(t.field(r.note)) }
                            PhotoTools(job:job.id,photos:r.photos,readOnly:true)
                        }
                    }
                }
                if !job.archived {
                    Button(t(item.state == .verified ? "reopen" : "verify")) {
                        if commit(), store.run({ try store.resolve(item.id,job:job.id,
                            state:item.state == .verified ? .reopened : .verified,recheck:false,pro:false) }) { dismiss() }
                    }
                }
            }
            .navigationTitle(item.tag+" · V\(item.latest.visit)").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button(t("done")) {
                    if !locked && !item.title.isEmpty { item.draft = false }
                    if locked || commit() { dismiss() }
                }
            }
            .onDisappear { writer.flush() }
            .onChange(of:phase) { _,value in if value != .active { writer.flush() } }
            .alert(t(adding),isPresented:$showCustom) {
                TextField(t(adding),text:$custom)
                Button(t("save")) {
                    let original = item
                    item.applyCustom(custom,adding:adding)
                    if item != original { _ = commit() }
                    adding = ""
                    custom = ""
                }
                Button(t("cancel"),role:.cancel) {
                    adding = ""
                    custom = ""
                }
            }.diskNotice(store,t)
        }
    }
}
