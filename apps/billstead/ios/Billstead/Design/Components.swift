import SwiftUI
import SafariServices

struct Hairline: View {
    @Environment(\.displayScale) var scale
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1 / scale) }
}
struct StatusBadge: View {
    let status: DocumentStatus
    var color: Color {
        switch status {
        case .paid, .receipt: Theme.paid
        case .partial, .pending: Theme.pending
        case .overdue: Theme.overdue
        case .draft: Theme.secondary
        default: Theme.accent
        }
    }
    var body: some View {
        Text(tr(status.rawValue)).font(.caption2.weight(.semibold)).foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: Theme.badge))
    }
}
struct LedgerButton: ButtonStyle {
    var secondary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).multilineTextAlignment(.center)
            .foregroundStyle(secondary ? Theme.accent : Theme.inverse)
            .padding(.horizontal, 8).padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: 54)
            .background(secondary ? Theme.subtle : Theme.accent, in: RoundedRectangle(cornerRadius: Theme.control))
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
struct NumberField: View {
    let title: String
    @Binding var value: Decimal
    var scale = 2
    @State private var input = ""
    @FocusState private var editing: Bool
    var body: some View {
        LabeledContent(tr(title)) {
            TextField(tr(title), text: Binding(get: { editing ? input : value.digits }, set: { newValue in
                if newValue.isEmpty { input = ""; value = 0 }
                else if let number = MoneyCalculator.parse(newValue, scale: scale) { input = newValue; value = number }
            }))
            .multilineTextAlignment(.trailing).monospacedDigit().keyboardType(.decimalPad)
            .focused($editing).onChange(of: editing) { _, active in if active { input = value == 0 ? "" : value.digits } }
            .accessibilityIdentifier(title)
        }
    }
}
struct PolicyView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: AppConfig.privacyPolicyURL)
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
struct ActivitySheet: UIViewControllerRepresentable {
    let item: Any
    var completion: (Bool) -> Void = { _ in }
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        vc.completionWithItemsHandler = { _, success, _, error in
            DispatchQueue.main.async { completion(success && error == nil) }
        }
        return vc
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
struct SharedFile: Identifiable {
    let id = UUID()
    let url: URL
    init(_ data: Data, name: String) throws {
        let dir = URL.temporaryDirectory.appendingPathComponent(id.uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
    }
}
extension View {
    func report(_ error: Binding<LedgerError?>) -> some View {
        alert("Billstead", isPresented: Binding(get: { error.wrappedValue != nil }, set: { if !$0 { error.wrappedValue = nil } })) {
            Button(tr("OK"), role: .cancel) {}
        } message: { Text(error.wrappedValue?.localizedDescription ?? "") }
    }
    func panel() -> some View {
        padding(.horizontal, 14).background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.control))
    }
}
