import Photos
import SwiftUI

struct CardStats: Equatable {
    let count: Int
    let rate: Int
    let reused: Int
    let names: [String]
    init(_ drafts: [Draft], hidden: Bool) {
        count = drafts.filter(\.verified).count
        let pages = drafts.reduce(0) { $0 + $1.count }
        let filled = drafts.reduce(0) { $0 + $1.inspection.filledPages }
        rate = pages == 0 ? 0 : filled * 100 / pages
        reused = drafts.flatMap(\.fields).filter(\.reused).count
        names = hidden ? [] : Array(drafts.prefix(3).map(\.name))
    }
}

struct SummaryCard: View {
    let stats: CardStats
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(verbatim: "FormDock").font(.display(32))
                Spacer()
                Image(systemName: "scope").font(.title).foregroundStyle(Color.brass)
            }
            Rectangle().fill(Color.ink).frame(height: 2)
            Text(localized("inspection").uppercased()).font(.system(size: 12, weight: .bold, design: .monospaced))
                .tracking(1.2)
            HStack(alignment: .firstTextBaseline) {
                Text("\(stats.count)").font(.display(76)).foregroundStyle(Color.brass)
                Text(localized("verified")).font(.headline)
            }
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(0..<30, id: \.self) { i in
                        Rectangle().fill(i * 100 < stats.rate * 30 ? Color.brass : Color.hair)
                    }
                }.frame(width: geo.size.width)
            }.frame(height: 26)
            HStack(alignment: .top) {
                stat("\(stats.rate)%", localized("coverage"))
                stat("\(stats.reused)", localized("reused"))
            }
            Spacer(minLength: 0)
            if stats.names.isEmpty {
                Label(localized("offline"), systemImage: "lock.shield").font(.footnote.bold()).foregroundStyle(
                    Color.muted)
            } else {
                ForEach(stats.names.indices, id: \.self) { i in Text(stats.names[i]).font(.caption).lineLimit(1) }
            }
        }.monospacedDigit().padding(26).frame(width: 360, height: 450).foregroundStyle(Color.ink)
            .background { GridPaper().background(Color.paper) }
            .environment(\.dynamicTypeSize, .medium).environment(\.colorScheme, .light)
    }
    func stat(_ value: String, _ title: String) -> some View {
        VStack(alignment: .leading) {
            Text(value).font(.display(30))
            Text(title).font(.footnote.weight(.medium))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @MainActor func render() -> UIImage? {
        let renderer = ImageRenderer(content: self)
        renderer.scale = 3
        renderer.isOpaque = true
        return renderer.uiImage
    }
}

struct ShareCardView: View {
    @EnvironmentObject var model: Workspace
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL
    @State private var hidden = true
    @State private var image: UIImage?
    @State private var share: SharedPNG?
    @State private var denied = false
    @State private var message: String?
    @State private var saving = false
    private struct SharedPNG: Identifiable {
        let id = UUID()
        let url: URL
    }
    var body: some View {
        let stats = CardStats(model.drafts, hidden: hidden)
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit().clipShape(
                            RoundedRectangle(cornerRadius: 14)
                        )
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.hair))
                    }
                    Toggle(localized("hide"), isOn: $hidden).accessibilityIdentifier("hide")
                    Button {
                        send()
                    } label: {
                        Label(localized("share"), systemImage: "square.and.arrow.up").slab()
                    }
                    Button(localized("photos"), systemImage: "photo") { Task { await save() } }.disabled(saving)
                }.padding(18)
            }.background(Color.subtle).navigationTitle(localized("share")).navigationBarTitleDisplayMode(.inline)
                .onChange(of: stats, initial: true) { _, current in
                    image = SummaryCard(stats: current).render()
                }
                .toolbar { Button(localized("done")) { dismiss() }.accessibilityIdentifier("done") }
                .sheet(item: $share) { Activity(items: [$0.url]) }
                .alert(localized("denied"), isPresented: $denied) {
                    Button(localized("settings")) { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                    Button(localized("cancel"), role: .cancel) {}
                }.notice($message)
        }
    }
    func send() {
        do {
            guard let bytes = image?.pngData() else { throw Failure.invalid }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent("FormDock.png")
            try bytes.write(to: url, options: [.atomic, .completeFileProtection])
            share = SharedPNG(url: url)
        } catch { message = localized("saveError") }
    }
    func save() async {
        saving = true
        defer { saving = false }
        guard let bytes = image?.pngData() else {
            message = localized("saveError")
            return
        }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            denied = true
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: bytes, options: nil)
            }
            message = localized("saved")
        } catch { message = localized("saveError") }
    }
}
