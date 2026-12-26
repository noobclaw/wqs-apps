import SafariServices
import SwiftUI
import UniformTypeIdentifiers

enum Languages {
    static let codes = ["en", "zh-Hant", "zh-Hans", "ja", "ko", "de", "fr", "es", "pt-BR", "it"]
    static let names = [
        "English", "繁體中文", "简体中文", "日本語", "한국어", "Deutsch", "Français", "Español", "Português (Brasil)",
        "Italiano",
    ]
    static var current: String {
        if let code = UserDefaults.standard.string(forKey: "language"), codes.contains(code) { return code }
        return Bundle.preferredLocalizations(from: codes).first ?? "en"
    }
    static let bundles = Dictionary(
        uniqueKeysWithValues: codes.compactMap { code -> (String, Bundle)? in
            guard let folder = Bundle.main.path(forResource: code, ofType: "lproj"),
                let bundle = Bundle(path: folder)
            else { return nil }
            return (code, bundle)
        })
    static func title(_ code: String) -> String { names[codes.firstIndex(of: code) ?? 0] }
}

func localized(_ key: String) -> String {
    (Languages.bundles[Languages.current] ?? .main).localizedString(forKey: key, value: nil, table: nil)
}

func today() -> String {
    let format = DateFormatter()
    format.locale = Locale(identifier: Languages.current)
    format.dateFormat = UserDefaults.standard.string(forKey: "dateFormat") ?? "MM/dd/yyyy"
    return format.string(from: Date())
}

extension UIColor {
    convenience init(rgb: Int) {
        self.init(
            red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255,
            alpha: 1)
    }
}
extension Color {
    static func pair(_ light: Int, _ dark: Int) -> Color {
        Color(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) })
    }
    static let paper = pair(0xF8F7F4, 0x121417)
    static let panel = pair(0xFFFFFF, 0x1B1F25)
    static let subtle = pair(0xEFECE5, 0x242A32)
    static let ink = pair(0x171A1F, 0xF3F4F6)
    static let muted = pair(0x5E6570, 0x9CA3AF)
    static let hair = pair(0xDFDCD4, 0x2E3540)
    static let brass = pair(0x9A6B10, 0xE3AF3C)
    static let success = pair(0x1D6F42, 0x34D399)
    static let warn = pair(0xB45309, 0xFBBF24)
    static let danger = pair(0xB91C1C, 0xF87171)
    static let onBrass = pair(0xFFFFFF, 0x121417)
}

extension Font {
    static func display(_ size: CGFloat) -> Font {
        if ["ja", "ko", "zh-Hans", "zh-Hant"].contains(Languages.current) {
            return .system(size: size, weight: .semibold, design: .rounded)
        }
        return .custom("BricolageGrotesque-SemiBold", size: size, relativeTo: .body)
    }
}

extension View {
    func slab(_ bg: Color = .brass, _ fg: Color = .onBrass, height: CGFloat = 50) -> some View {
        self.font(.headline).multilineTextAlignment(.center).foregroundStyle(fg)
            .padding(.horizontal, 10).padding(.vertical, 5).frame(maxWidth: .infinity, minHeight: height)
            .background(bg, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
    }
    func plate(_ border: Color = .hair) -> some View {
        self.padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(border, lineWidth: 0.7))
            .shadow(color: Color.ink.opacity(0.07), radius: 4, y: 2)
    }
    func notice(_ message: Binding<String?>) -> some View {
        alert(
            "FormDock",
            isPresented: Binding(
                get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })
        ) {
            Button("OK", role: .cancel) { message.wrappedValue = nil }
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

struct GridPaper: View {
    var body: some View {
        Canvas { context, size in
            var dots = Path()
            for x in stride(from: 5.0, to: Double(size.width), by: 11) {
                for y in stride(from: 5.0, to: Double(size.height), by: 11) {
                    dots.addEllipse(in: CGRect(x: x, y: y, width: 1.1, height: 1.1))
                }
            }
            context.fill(dots, with: .color(.muted.opacity(0.34)))
        }.allowsHitTesting(false)
    }
}

struct DocumentInspectionBar: View {
    let inspection: Inspection
    var page: Int?
    let jump: (Int) -> Void

    var body: some View {
        GeometryReader { geometry in
            let count = max(1, inspection.states.count)
            let width = max(count > 99 ? 87 : 66, (geometry.size.width - CGFloat(count - 1) * 6) / CGFloat(count))
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 6) {
                        ForEach(inspection.states.indices, id: \.self) { index in
                            let state = inspection.states[index]
                            Button {
                                jump(index)
                            } label: {
                                block(index, state).frame(width: width)
                            }
                            .buttonStyle(.plain).id(index).accessibilityIdentifier("page-\(index+1)")
                            .accessibilityLabel("\(index+1) " + localized(state.rawValue))
                        }
                    }
                }.scrollIndicators(.hidden)
                    .onChange(of: page, initial: true) { _, value in
                        if let value { proxy.scrollTo(value, anchor: .center) }
                    }
            }
        }.frame(height: page == nil ? 44 : 36)
    }

    func block(_ index: Int, _ state: PageState) -> some View {
        let blank = state == .blank
        let color: Color = blank ? .warn : state == .signed ? .onBrass : .white
        let bg: Color = blank ? .warn.opacity(0.065) : state == .signed ? .brass : .pair(0x29303A, 0x394351)
        return ZStack {
            bg
            Canvas { ctx, s in
                var p = Path()
                if blank {
                    for x in stride(from: -s.height, to: s.width, by: 6) {
                        p.move(to: CGPoint(x: x, y: s.height))
                        p.addLine(to: CGPoint(x: x + s.height, y: 0))
                    }
                } else {
                    for i in 1...16 {
                        let x = CGFloat(i) * s.width / 17
                        p.move(to: CGPoint(x: x, y: s.height))
                        p.addLine(to: CGPoint(x: x, y: s.height - (i % 4 == 0 ? 5 : 2)))
                    }
                }
                ctx.stroke(p, with: .color(color.opacity(blank ? 0.2 : 0.65)), lineWidth: 0.6)
            }
            HStack(spacing: 5) {
                Text(String(format: "%02d", index + 1)).font(.system(size: 14, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                if state == .filled {
                    Text(verbatim: "Aa")
                } else {
                    Image(systemName: blank ? "exclamationmark.circle" : "signature")
                }
            }.font(.system(size: 13, weight: .medium)).foregroundStyle(color)
        }.clipShape(RoundedRectangle(cornerRadius: 2))
            .overlay(
                RoundedRectangle(cornerRadius: 2).stroke(
                    Color.warn, style: StrokeStyle(lineWidth: 1, dash: [3, 2])
                ).opacity(blank ? 1 : 0)
            )
            .padding(2).overlay(
                RoundedRectangle(cornerRadius: 2).stroke(page == index ? Color.brass : .clear, lineWidth: 1.3))
    }
}

struct PickerController: UIViewControllerRepresentable {
    var type: UTType = .pdf
    var picked: (URL) -> Void
    class Handler: NSObject, UIDocumentPickerDelegate {
        let picked: (URL) -> Void
        init(_ picked: @escaping (URL) -> Void) { self.picked = picked }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { picked(url) }
        }
    }
    func makeCoordinator() -> Handler { Handler(picked) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [type], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}
struct Privacy: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: URL(string: "https://bigpump.cc/privacy/")!)
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
struct Activity: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
let feedback = URL(string: "mailto:lineascription@gmail.com")!
