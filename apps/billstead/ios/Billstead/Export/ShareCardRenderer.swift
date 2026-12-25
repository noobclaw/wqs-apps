import UIKit
import Photos

struct ShareSummary {
    let brand: String
    let paid: Int
    let punctual: String
    let details: [String]
    let bar: LedgerBreakdown
    init(_ docs: [InvoiceDocument], profile: BusinessProfile, masked: Bool = true) {
        brand = profile.name.blank ? "Billstead" : profile.name
        let invoices = docs.filter { $0.kind == .invoice && !$0.draft && $0.currency == profile.currency }
        bar = MoneyCalculator.ledgerBreakdown(invoices, currency: profile.currency)
        let settled = invoices.filter { $0.status == .paid }
        paid = settled.count
        let onTime = settled.filter { d in
            guard let last = d.payments.map(\.date).max() else { return false }
            return Calendar.current.compare(last, to: d.due, toGranularity: .day) != .orderedDescending
        }.count
        punctual = settled.isEmpty ? "—" : "\((100 * onTime + settled.count / 2) / settled.count)%"
        details = masked ? [] : settled.prefix(3).map { $0.client.name + "    " + $0.totals.total.money($0.currency) }
    }
}
enum ShareCardRenderer {
    static func image(_ summary: ShareSummary) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: 1080, height: 1350)
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIColor(rgb: 0xF7F6F2).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            let line = Artwork.line
            let small = UIFont.systemFont(ofSize: 32, weight: .medium)
            line(summary.brand, 76, 78, 928, Theme.printFont(74), Artwork.ink, false)
            Artwork.teal.setFill()
            UIRectFill(CGRect(x: 76, y: 208, width: 928, height: 4))
            line(tr("Settled invoices"), 76, 288, 928, small, Artwork.gray, false)
            line(String(summary.paid), 68, 324, 940, Theme.printFont(188, latin: true), Artwork.ink, false)
            line(tr("Paid on time"), 76, 592, 928, small, Artwork.gray, false)
            line(summary.punctual, 68, 632, 940, Theme.printFont(138, latin: true), Artwork.teal, false)
            UIColor(rgb: 0xE3DFD7).setFill()
            UIRectFill(CGRect(x: 76, y: 866, width: 928, height: 32))
            var x: CGFloat = 76
            for (i, fraction) in summary.bar.fractions.enumerated() where fraction > 0 {
                UIColor(rgb: [0x157A4B,0xB45309,0xB91C1C][i]).setFill()
                UIRectFill(CGRect(x: x, y: 866, width: max(1, 928*fraction-3), height: 32))
                x += 928*fraction
            }
            for (i, detail) in summary.details.enumerated() {
                line(detail, 76, 948+CGFloat(i)*56, 928, small, Artwork.ink, false)
            }
            Artwork.gray.setFill()
            UIRectFill(CGRect(x: 76, y: 1180, width: 928, height: 1))
            line(tr("Made with Billstead"), 76, 1222, 928, Theme.printFont(40), Artwork.teal, false)
        }
    }
    static func save(_ image: UIImage) async throws {
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else { throw LedgerError.photos }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }
}
