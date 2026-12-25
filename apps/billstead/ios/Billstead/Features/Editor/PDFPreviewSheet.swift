import SwiftUI
import PDFKit

private struct PDFPageView: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(data:data)
        view.autoScales = true
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = true
        view.accessibilityIdentifier = "pdf.document"
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}
struct PDFPreviewSheet: View {
    @Binding var document: InvoiceDocument
    @Environment(DocumentStore.self) private var repo
    @Environment(StoreManager.self) private var store
    @Environment(ReviewPromptManager.self) private var review
    @Environment(\.dismiss) private var dismiss
    @State private var bytes: Data?
    @State private var file: SharedFile?
    @State private var payment = false
    @State private var paywall = false
    @State private var problem: LedgerError?
    @State private var pendingPrint: Bool?
    var body: some View {
        NavigationStack {
            VStack(spacing:12) {
                Picker(tr("Paper size"),selection:$document.paper) {
                    ForEach(PaperSize.allCases,id:\.self) { Text(tr($0.rawValue)).tag($0) }
                }.pickerStyle(.segmented)
                if let bytes {
                    PDFPageView(data:bytes).id(bytes).clipShape(RoundedRectangle(cornerRadius:Theme.sheet))
                } else { Spacer() }
                ConversionButton(document:document)
                if document.kind == .invoice && document.totals.balanceDue > 0 {
                    Button(tr("Record payment")) { payment = true }
                }
                HStack {
                    Button { export(printing:false) } label: { Label(tr("Share PDF"),systemImage:"square.and.arrow.up") }
                        .buttonStyle(LedgerButton()).accessibilityIdentifier("pdf.share")
                    Button { export(printing:true) } label: { Label(tr("Print"),systemImage:"printer") }
                        .buttonStyle(LedgerButton(secondary:true)).accessibilityIdentifier("pdf.print")
                }.disabled(bytes == nil)
            }.padding().background(Theme.canvas).navigationTitle(document.number).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button(tr("Done")) { dismiss() }.accessibilityIdentifier("pdf.done") }
        }
        .onChange(of:document,initial:true) { _, d in
            do { bytes = try PDFInvoiceRenderer.render(d,profile:repo.data.profile) }
            catch { bytes = nil; problem = error as? LedgerError ?? .pdf; review.suppress() }
        }
        .sheet(item:$file) { url in ActivitySheet(item:url.url,completion:finished) }
        .sheet(isPresented:$payment) { PaymentView(document:$document) }
        .sheet(isPresented:$paywall,onDismiss:{
            if let printing = pendingPrint, store.unlocked { export(printing:printing) }
            pendingPrint = nil
        }) { PaywallView() }
        .report($problem)
    }
    private func export(printing: Bool) {
        guard let bytes else { return }
        guard store.allows(document.id) else { pendingPrint = printing; paywall = true; return }
        if printing { PDFInvoiceRenderer.printPDF(bytes,name:document.number,completion:finished) }
        else {
            do { file = try SharedFile(bytes,name:document.number.replacingOccurrences(of:"/",with:"-") + ".pdf") }
            catch { problem = .storage; review.suppress() }
        }
    }
    private func finished(_ success: Bool) {
        file = nil
        guard success, let bytes else { return }
        do {
            try repo.completed(document,pdf:bytes)
            if store.finishExport(document.id, success:true) { review.achieved(.exported, deferPresentation:true) }
            dismiss()
        } catch { problem = .storage; review.suppress() }
    }
}
