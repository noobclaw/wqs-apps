import SwiftUI
import UniformTypeIdentifiers
import StoreKit

let pine = Color(red: 0.06, green: 0.4, blue: 0.29)
let amber = Color(red: 0.86, green: 0.37, blue: 0.12)
let modes = ["elev", "grade", "speed"]
let metricKeys = ["distance", "ascent", "duration", "steep"]

@main
struct TrackFolioApp: App {
    @StateObject private var s = Studio()
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase
    private var previewTheme: ColorScheme? {
        #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-ui") { return args.contains("-night") ? .dark : .light }
        #endif
        return nil
    }
    var body: some Scene {
        WindowGroup {
            Workspace().environmentObject(s).environmentObject(store)
                .preferredColorScheme(previewTheme)
                .environment(\.locale, Locale(identifier: s.language))
                .onChange(of: phase, initial: true) { _, v in
                    s.active(v == .active)
                    if v == .active {
                        Task {
                            await store.refresh()
                            if store.product == nil && !store.loading { await store.load() }
                        }
                    }
                }
        }
    }
}
struct Workspace: View {
    @EnvironmentObject var s: Studio
    @EnvironmentObject var store: Store
    @Environment(\.requestReview) var requestReview
    @Environment(\.colorScheme) var scheme
    @State private var zoom = 1.0
    @State private var pan: CGSize = .zero
    @GestureState private var pinch = 1.0
    @GestureState private var drag: CGSize = .zero
    @GestureState private var lift: CGFloat = 0
    private var dark: Bool { scheme == .dark }
    private var glassInk: Color { dark ? .white : .primary }
    private func fit() { zoom = 1; pan = .zero }
    var body: some View {
        Group {
            if let a = s.stats {
                GeometryReader { geo in stage(a, geo) }
            } else if s.busy {
                ProgressView()
            } else {
                VStack(spacing: 22) {
                    Button("+ " + s.l("add_file") + " GPX / KML / TCX") { s.pick() }.buttonStyle(
                        .borderedProminent)
                    Button(s.l("restore_zip")) { s.pick(true) }.accessibilityIdentifier("restoreZip")
                    Button(s.l("settings")) { s.page = .settings }
                }
            }
        }
        .tint(dark ? .mint : pine)
        .overlay { if s.busy { ProgressView().padding().background(.regularMaterial, in: Capsule()) } }
        .disabled(s.busy)
        .onChange(of: s.stats?.track.id) { _, _ in fit() }
        .onChange(of: s.focus) { _, value in if value != nil { fit() } }
        .sheet(item: $s.page, onDismiss: s.dismissed) { page in Sheets(page: page) }
        .fileImporter(isPresented: $s.picking, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): s.receive(url)
            case .failure(let error): s.handleFileError(error)
            }
        }
        .fileExporter(
            isPresented: $s.writing, document: s.output, contentType: .data,
            defaultFilename: s.output?.url.lastPathComponent
        ) {
            s.completed($0, pro: store.pro)
        }
        .alert(
            s.l(s.message),
            isPresented: Binding(get: { !s.message.isEmpty }, set: { if !$0 { s.message = "" } })
        ) {
            Button(s.l("done")) { s.message = "" }
        }
        .confirmationDialog(s.l("rate"), isPresented: $s.review, titleVisibility: .visible) {
            Button(s.l("rate")) { requestReview() }
            Button(s.l("feedback")) {
                UIApplication.shared.open(URL(string: "mailto:lineascription@gmail.com")!)
            }
            Button(s.l("cancel"), role: .cancel) {}
        }
    }
    private func stage(_ a: Analysis, _ geo: GeometryProxy) -> some View {
        let h = geo.size.height
        let heights: [CGFloat] = [94, min(314, h * 0.44), h * (s.tab == 2 ? 0.58 : 0.71)]
        let height = min(heights[2], max(94, heights[s.detent] - lift))
        let offset = CGSize(width: pan.width + drag.width, height: pan.height + drag.height)
        let ratio = min(40, max(0.6, zoom * pinch))
        return ZStack(alignment: .bottom) {
            if let img = bundleJPG(dark ? "night" : "paper") {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: h + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom)
                    .scaleEffect(1 + (ratio - 0.6) * 0.13)
                    .offset(x: offset.width * 0.1, y: offset.height * 0.1)
                    .clipped().allowsHitTesting(false)
                    .frame(width: geo.size.width, height: h).ignoresSafeArea()
            }
            VStack(spacing: 0) {
                ZStack(alignment: .bottom) {
                    Topography(
                        a: a, units: s.unit, mode: s.mode, index: s.index,
                        trim: s.tab == 2 ? s.from...s.to : nil, focus: s.focus,
                        zoom: ratio, offset: offset, dark: dark
                    )
                    .gesture(transform)
                    .onTapGesture(count: 2) { fit() }
                    legend(a).padding(.bottom, 19).allowsHitTesting(false)
                }.frame(height: max(1, h - height))
                Spacer(minLength: 0)
            }
            VStack {
                HStack(alignment: .top) {
                    Button {
                        s.page = .library
                    } label: {
                        HStack(spacing: 5) {
                            Text(verbatim: a.track.name).font(
                                .system(.subheadline, design: .serif, weight: .bold)
                            ).lineLimit(2).minimumScaleFactor(0.85)
                            Text(verbatim: "· " + s.unit.length(a.total)).font(
                                .system(.caption, design: .monospaced)
                            ).monospacedDigit().fixedSize()
                            Image(systemName: "chevron.down").font(.caption)
                        }.foregroundStyle(glassInk).padding(.horizontal, 14).frame(minHeight: 46).background(
                            .ultraThinMaterial, in: Capsule())
                    }.accessibilityIdentifier("library")
                    Spacer(minLength: 5)
                    rail
                }
                Spacer()
            }.padding(.horizontal, 12).padding(.top, 9)
            Inspector(a: a, handle: AnyView(handle(heights)))
                .frame(height: height, alignment: .top).clipped()
                .background(
                    (dark
                        ? Color(red: 0.08, green: 0.16, blue: 0.14)
                        : Color(red: 0.989, green: 0.984, blue: 0.96))
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 29, topTrailingRadius: 29))
                        .ignoresSafeArea(edges: .bottom)
                )
                .shadow(color: .black.opacity(0.08), radius: 8)
        }.animation(.snappy, value: s.detent)
    }
    private var transform: some Gesture {
        let move = DragGesture().updating($drag) { v, state, _ in state = v.translation }
            .onEnded { v in
                pan.width += v.translation.width; pan.height += v.translation.height
            }
        let scale = MagnifyGesture().updating($pinch) { v, state, _ in state = v.magnification }
            .onEnded { v in zoom = min(40, max(0.6, zoom * v.magnification)) }
        return move.simultaneously(with: scale)
    }
    private func handle(_ heights: [CGFloat]) -> some View {
        Capsule().fill(.secondary.opacity(0.35)).frame(width: 42, height: 5)
            .frame(maxWidth: .infinity).frame(height: 26).contentShape(Rectangle())
            .onTapGesture { s.detent = (s.detent + 1) % 3 }
            .gesture(
                DragGesture().updating($lift) { v, x, _ in x = v.translation.height }
                    .onEnded { v in
                        let end = heights[s.detent] - v.predictedEndTranslation.height
                        s.detent = heights.indices.min { abs(heights[$0] - end) < abs(heights[$1] - end) } ?? 1
                    })
    }
    private var rail: some View {
        VStack(spacing: 0) {
            control("plus", "add_file") { s.pick() }
            control("circle.hexagongrid.fill", modes[s.mode]) { s.mode = (s.mode + 1) % 3 }
            control("scope", "fit") { fit() }
            control("square.and.arrow.up", "card") { s.page = .card }
            control("gearshape", "settings") { s.page = .settings }
        }.frame(width: 64).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 31))
            .shadow(color: .black.opacity(0.12), radius: 7)
    }
    private func control(_ icon: String, _ key: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.title3).symbolRenderingMode(dark ? .monochrome : .multicolor)
                Text(verbatim: s.l(key)).font(.system(size: 10, weight: .semibold)).lineLimit(2)
                    .minimumScaleFactor(0.73)
            }.foregroundStyle(glassInk).frame(width: 62, height: 52).contentShape(Rectangle())
        }.accessibilityIdentifier(key)
    }
    private func legend(_ a: Analysis) -> some View {
        let labels = [
            [s.unit.altitude(a.low), s.unit.altitude(a.high)],
            [String(format: "−%.1f%%", a.steep), String(format: "+%.1f%%", a.steep)],
            ["0", s.unit.velocity(a.fastest)],
        ][s.mode]
        return HStack(spacing: 5) {
            Text(verbatim: labels[0])
            LinearGradient(
                colors: [.mint, .green, .yellow, .orange, .red], startPoint: .leading, endPoint: .trailing
            )
            .frame(width: 55, height: 6)
            Text(verbatim: labels[1])
        }.font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(glassInk).padding(9).background(.regularMaterial, in: Capsule())
    }
}

struct Inspector: View {
    @EnvironmentObject var s: Studio
    @EnvironmentObject var store: Store
    let a: Analysis
    let handle: AnyView
    private var t: Track { a.track }
    var body: some View {
        VStack(spacing: 8) {
            handle
            let values = [
                s.unit.length(a.total), "+" + s.unit.altitude(a.gain), a.clock,
                String(format: "%.1f%%", a.steep),
            ]
            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { i in
                    VStack(spacing: 6) {
                        Text(verbatim: s.l(metricKeys[i])).font(.caption).foregroundStyle(.secondary)
                        Text(verbatim: values[i]).font(
                            .system(.subheadline, design: .monospaced, weight: .bold)
                        ).monospacedDigit()
                    }.lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity)
                }
            }.padding(.bottom, 6)
            Picker("", selection: $s.tab) {
                Text(verbatim: s.l("profile")).tag(0)
                Text(verbatim: s.l("marks")).tag(1)
                Text(verbatim: s.l("edit")).tag(2)
            }.pickerStyle(.segmented).onChange(of: s.tab) { _, tab in
                if tab == 2 { s.detent = 2 }
                if tab != 1 { s.focus = nil }
            }
            if s.tab == 0 { profile } else if s.tab == 1 { marks } else { editor }
            Spacer(minLength: 0)
        }.padding(.horizontal, 17)
    }
    private var profile: some View {
        ScrollView {
            HStack {
                Text(verbatim: s.l("chart")).bold()
                Spacer()
                Text(verbatim: s.unit.length(a.distance[s.index], digits: 2)).monospacedDigit()
            }
            HStack {
                Text(verbatim: "● " + s.unit.altitude(t.points[s.index].ele ?? 0)).foregroundStyle(.teal)
                Text(verbatim: String(format: "● %+.1f%%", a.grade[s.index])).foregroundStyle(amber)
                Spacer()
                Text(verbatim: s.unit.velocity(a.speed[s.index]))
            }.font(.system(.caption, design: .monospaced))
            ProfileGraph(a: a).frame(height: s.detent == 2 ? 162 : 91)
            HStack {
                Text("0"); Spacer(); Text(verbatim: s.unit.length(a.total / 2)); Spacer();
                Text(verbatim: s.unit.length(a.total))
            }.foregroundStyle(.secondary).font(.caption.monospacedDigit())
            Text(verbatim: s.l("descent") + "  " + s.unit.altitude(a.loss))
            let p = t.points[s.index]
            Text(verbatim: String(format: "%.6f   %.6f", p.lat, p.lon)).font(
                .system(.callout, design: .monospaced))
        }.font(.subheadline).scrollIndicators(.hidden)
    }
    private var marks: some View {
        ScrollView {
            Button("+ " + s.l("add_mark")) {
                s.focus = nil; s.page = .mark
            }.padding(6)
            ForEach(t.marks.indices, id: \.self) { i in
                let m = t.marks[i]
                HStack {
                    Button {
                        s.focus = i; s.index = t.nearest(m.point); s.detent = 1
                    } label: {
                        Image(systemName: "mappin.circle.fill").font(.title2)
                        VStack(alignment: .leading) {
                            Text(verbatim: m.name).bold()
                            Text(verbatim: m.note.isEmpty ? s.unit.altitude(m.point.ele ?? 0) : m.note).font(
                                .caption)
                        }
                        Spacer()
                    }
                    Button {
                        s.focus = i; s.page = .mark
                    } label: {
                        Image(systemName: "pencil").padding(10)
                    }
                }
                Divider()
            }
        }
    }
    private var editor: some View {
        ScrollView {
            VStack(spacing: 9) {
                HStack {
                    Button(s.l("split")) { s.save(t.split(s.index)) }.disabled(
                        s.index == 0 || s.index == t.points.count - 1)
                    Button(s.l("reverse")) { s.save([t.reverse()]) }
                    Button(s.l("merge")) { s.page = .merge }.disabled(s.items.count < 2)
                }.buttonStyle(.bordered)
                HStack {
                    Text(verbatim: s.l("trim")).font(.headline)
                    Spacer()
                    Text(
                        verbatim: s.unit.length(a.distance[s.from], digits: 2) + " – "
                            + s.unit.length(a.distance[s.to], digits: 2)
                    )
                    .monospacedDigit().foregroundStyle(amber)
                }
                ProfileGraph(a: a).frame(height: 65)
                slider("A", $s.from, 0, s.to - 1)
                slider("B", $s.to, s.from + 1, t.points.count - 1)
                Toggle(s.l("keep"), isOn: $s.keep)
                Button {
                    s.save([t.trim(s.from...s.to, keep: s.keep)])
                } label: {
                    Text(
                        verbatim: s.l("copy_track") + " · "
                            + s.unit.length(a.distance[s.to] - a.distance[s.from])
                    ).frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).tint(pine)
                HStack {
                    ForEach(["gpx", "kml"], id: \.self) { f in
                        Button(s.l("export_file") + (f == "gpx" ? " GPX 1.1" : " KML")) {
                            s.export(f, pro: store.pro)
                        }
                    }
                }.buttonStyle(.bordered)
                if !store.pro {
                    Text(
                        verbatim: t.isSample
                            ? s.l("sample") : s.l("free_count") + " · " + String(max(0, 2 - s.limits.used)))
                }
            }.font(.subheadline)
        }
    }
    private func slider(_ label: String, _ bound: Binding<Int>, _ lo: Int, _ hi: Int) -> some View {
        HStack {
            Text(verbatim: label)
            Slider(
                value: Binding(
                    get: { Double(bound.wrappedValue) }, set: { bound.wrappedValue = min(hi, max(lo, Int($0))) }
                ),
                in: 0...Double(t.points.count - 1), step: 1
            ).tint(amber)
        }
    }
}
struct ProfileGraph: View {
    @EnvironmentObject var s: Studio
    let a: Analysis
    var body: some View {
        GeometryReader { g in
            Canvas { ctx, size in draw(&ctx, size) }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { v in
                        s.index = a.index(v.location.x / max(1, g.size.width)); s.focus = nil
                    })
        }.accessibilityIdentifier("chart")
    }
    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        var elevation = Path(), grade = Path()
        for i in a.visible {
            let x = a.fraction(i) * w
            let p = CGPoint(x: x, y: h * (0.95 - 0.86 * a.colorValue(i, 0)))
            let q = CGPoint(x: x, y: h * (0.95 - 0.8 * a.colorValue(i, 1)))
            if i == 0 {
                elevation.move(to: p); grade.move(to: q)
            } else {
                elevation.addLine(to: p); grade.addLine(to: q)
            }
        }
        ctx.stroke(elevation, with: .color(.teal), lineWidth: 2)
        elevation.addLine(to: CGPoint(x: w, y: h)); elevation.addLine(to: CGPoint(x: 0, y: h))
        ctx.fill(elevation, with: .color(.mint.opacity(0.26)))
        ctx.stroke(grade, with: .color(amber), lineWidth: 1)
        let pins = s.tab == 2 ? [s.from, s.to] : [s.index]
        for i in pins {
            let x = w * a.fraction(i), y = h * (0.95 - 0.86 * a.colorValue(i, 0))
            ctx.fill(Path(CGRect(x: x - 1, y: 0, width: 2, height: h)), with: .color(.primary))
            ctx.fill(Path(ellipseIn: CGRect(x: x - 5, y: y - 5, width: 10, height: 10)), with: .color(amber))
        }
    }
}
