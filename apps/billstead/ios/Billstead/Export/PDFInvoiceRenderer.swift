import UIKit
import PDFKit

enum Artwork {
    @MainActor static func render<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        let code = LanguageManager.shared.code
        let task = Task.detached(priority:.userInitiated) {
            try Task.checkCancellation()
            return try LanguageManager.$renderingCode.withValue(code) { try work() }
        }
        return try await withTaskCancellationHandler {
            let result = try await task.value
            try Task.checkCancellation()
            return result
        } onCancel: { task.cancel() }
    }

    static let ink = UIColor(rgb: 0x12171D), teal = UIColor(rgb: 0x0F5E70), gray = UIColor(rgb: 0x5B6570)
    static func line(_ text: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ font: UIFont,
                     _ color: UIColor = ink, right: Bool = false) {
        let string = text.replacingOccurrences(of: "\n", with: " ") as NSString
        let measured = string.size(withAttributes: [.font:font]).width
        let fitted = font.withSize(font.pointSize * min(1, width / max(1, measured)))
        let dx = right ? width - string.size(withAttributes: [.font:fitted]).width : 0
        string.draw(at: CGPoint(x: x + dx, y: y), withAttributes: [.font:fitted, .foregroundColor:color])
    }
    static func signature(_ strokes: [[CGPoint]], frame: CGRect) {
        ink.setStroke()
        for points in strokes {
            func projected(_ p: CGPoint) -> CGPoint {
                CGPoint(x: frame.minX + frame.width * p.x, y: frame.minY + frame.height * p.y)
            }
            guard let first = points.first else { continue }
            let path = UIBezierPath()
            path.lineWidth = 1.6
            path.lineCapStyle = .round
            path.move(to: projected(first))
            var last = first
            for p in points.dropFirst() {
                path.addQuadCurve(to: projected(CGPoint(x: (last.x+p.x)/2, y: (last.y+p.y)/2)), controlPoint: projected(last))
                last = p
            }
            path.addLine(to: projected(last))
            path.stroke()
        }
    }
}

enum PDFInvoiceRenderer {
    static func render(_ d: InvoiceDocument, profile: BusinessProfile) throws -> Data {
        try d.validate()
        let size = d.paper.size, w = size.width, h = size.height
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size))
        let total = d.totals.total.money(d.currency)
        let data = renderer.pdfData { context in
            let label = UIFont.systemFont(ofSize: 11, weight: .medium)
            let number = UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            let line = Artwork.line
            var y: CGFloat = 0, page = 0
            func rule() {
                UIColor(rgb: 0xE3DFD7).setFill()
                UIRectFill(CGRect(x: 40, y: y, width: w-80, height: 0.7))
            }
            let bottom = h - 54
            let left: CGFloat = profile.logo == nil ? 40 : 98
            var tableVisible = false
            func begin() {
                context.beginPage()
                page += 1
                tableVisible = false
                if let logo = profile.logo.flatMap({ UIImage(data: $0) }) {
                    let scale = 48 / max(1, max(logo.size.width,logo.size.height))
                    logo.draw(in: CGRect(x: 40, y: 34, width: logo.size.width*scale, height: logo.size.height*scale))
                }
                line(profile.name, left, 32, w-left-240, Theme.printFont(23), Artwork.ink, false)
                line(tr(d.kind.rawValue), w-220, 30, 180, Theme.printFont(26), Artwork.teal, true)
                line(d.number, w-220, 65, 180, number, Artwork.ink, true)
                line(d.number, 40, h-34, 220, label, Artwork.gray, false)
                line("\(page)", w-95, h-34, 55, number, Artwork.gray, true)
                y = 92
            }
            func tableHeader() {
                Artwork.teal.setFill()
                UIRectFill(CGRect(x: 40, y: y, width: w-80, height: 28))
                line(tr("Description"), 48, y+7, w-360, label, .white, false)
                line(tr("Quantity"), w-304, y+7, 62, label, .white, true)
                line(tr("Rate"), w-235, y+7, 85, label, .white, true)
                line(tr("Amount"), w-142, y+7, 94, label, .white, true)
                y += 28
                tableVisible = true
            }

            func flow(_ text: String, x: CGFloat, width: CGFloat, item: LineItem? = nil) {
                guard !text.blank else { return }
                let value = NSAttributedString(string:text, attributes:[
                    .font:label, .foregroundColor:item == nil ? Artwork.gray : Artwork.ink
                ])
                let limit = CGSize(width:width, height:.greatestFiniteMagnitude)
                let padding: CGFloat = item == nil ? 0 : 9
                var first = true
                func measure(_ part: NSAttributedString) -> CGFloat {
                    let bounds = part.boundingRect(with:limit, options:[.usesLineFragmentOrigin, .usesFontLeading], context:nil)
                    return max(ceil(label.lineHeight), ceil(bounds.height))
                }
                func draw(_ part: NSAttributedString, height: CGFloat) {
                    let rowHeight = max(item == nil ? 0 : 34, height + padding * 2)
                    let header: CGFloat = item != nil && !tableVisible ? 28 : 0
                    if y + header + rowHeight > bottom { begin() }
                    if let item {
                        if !tableVisible { tableHeader() }
                        if first {
                            line(item.quantity.digits + " " + item.unit, w-304, y+9, 62, number, Artwork.ink, true)
                            line(item.rate.money(d.currency), w-235, y+9, 85, number, Artwork.ink, true)
                            line(item.amount.money(d.currency), w-142, y+9, 94, number, Artwork.ink, true)
                        }
                    }
                    part.draw(with:CGRect(x:x, y:y+padding, width:width, height:height),
                              options:[.usesLineFragmentOrigin, .usesFontLeading], context:nil)
                    y += rowHeight
                    first = false
                }

                // Keep ordinary rows together. For a block taller than a page,
                // split only at the actual line breaks chosen by TextKit.
                let capacity = bottom - 92 - (item == nil ? 0 : 28 + 2 * padding)
                let height = measure(value)
                if height <= capacity {
                    draw(value, height:height)
                } else {
                    let storage = NSTextStorage(attributedString:value)
                    let layout = NSLayoutManager()
                    let container = NSTextContainer(size:limit)
                    container.lineFragmentPadding = 0
                    storage.addLayoutManager(layout)
                    layout.addTextContainer(container)
                    var offsets = [Int]()
                    layout.enumerateLineFragments(forGlyphRange:layout.glyphRange(for:container)) { _, _, _, glyphs, _ in
                        offsets.append(layout.characterIndexForGlyph(at:glyphs.location))
                    }
                    offsets.append(value.length)
                    var start = 0
                    while start + 1 < offsets.count {
                        let header: CGFloat = item != nil && !tableVisible ? 28 : 0
                        let remaining = bottom - y - 2 * padding - header
                        let available = remaining >= 2 * label.lineHeight ? remaining : capacity
                        func fragment(to end: Int) -> NSAttributedString {
                            value.attributedSubstring(from:NSRange(location:offsets[start], length:offsets[end]-offsets[start]))
                        }
                        // TextKit and NSString drawing can round line heights differently.
                        // Fit whole lines using the same measurement used for drawing.
                        var low = start + 1
                        var high = min(offsets.count - 1, start + Int(ceil(available / label.lineHeight)))
                        while low < high {
                            let mid = (low + high + 1) / 2
                            if measure(fragment(to:mid)) <= available { low = mid }
                            else { high = mid - 1 }
                        }
                        let part = fragment(to:low)
                        draw(part, height:measure(part))
                        start = low
                    }
                }
            }

            begin()
            y = 65
            flow(profile.address, x:left, width:w-left-230)
            y = max(92, y + 10)
            if y + 75 > bottom { begin() }
            rule()
            y += 10
            line(tr("Bill to").uppercased(), 40, y, 250, label, Artwork.gray, false)
            line(d.client.name, 40, y+17, w-310, .boldSystemFont(ofSize:14), Artwork.ink, false)
            line(tr("Issued"), w-257, y, 101, label, Artwork.gray, false)
            line(d.issued.stamp(year:true), w-150, y, 110, number, Artwork.ink, true)
            if d.kind != .receipt {
                line(tr("Due date"), w-257, y+18, 101, label, Artwork.gray, false)
                line(d.due.stamp(year:true), w-150, y+18, 110, number, Artwork.ink, true)
            }
            if let source = d.source { line(source, w-257, y+38, 217, label, Artwork.gray, true) }
            y += 38
            let addressTop = y, addressPage = page
            flow([d.client.address,d.client.email].filter { !$0.blank }.joined(separator:"\n"), x:40, width:w-310)
            if page == addressPage { y = max(y, addressTop + 16) }
            y += 12
            for item in d.items {
                flow(item.name, x:48, width:w-360, item:item)
                rule()
            }
            if y + (d.signature.isEmpty ? 168 : 264) > bottom { begin() }
            y += 12
            let t = d.totals
            func row(_ key: String, _ amount: Decimal, highlight: Bool = false) {
                let color = highlight ? Artwork.teal : Artwork.ink
                let font = highlight ? UIFont.monospacedDigitSystemFont(ofSize: 16, weight: .bold) : number
                line(key, w-340, y, 140, label, color, false)
                line(amount.money(d.currency), w-195, y, 147, font, color, true)
                y += highlight ? 28 : 21
            }
            row(tr("Subtotal"), t.subtotal)
            if t.discount > 0 { row(tr("Discount"), -t.discount) }
            row("\(tr("Tax")) \(d.taxRate.digits)% · \(tr(d.taxMode.rawValue))", t.tax)
            row(tr("Total"), t.total, highlight: true)
            if d.kind != .estimate {
                row(tr("Amount paid"), t.amountPaid)
                row(tr("Balance due"), t.balanceDue)
            }
            for note in [d.notes,d.terms] where !note.blank {
                flow(note, x:40, width:w-80)
                y += 8
            }
            if !d.signature.isEmpty {
                if y + 96 > bottom { begin() }
                Artwork.signature(d.signature, frame: CGRect(x: 40, y: y, width: 165, height: 75))
                line(tr("Signature"), 40, y+76, 165, label, Artwork.gray, false)
            }
        }
        guard verify(data, number: d.number, total: total) else { throw LedgerError.pdf }
        return data
    }
    static func verify(_ data: Data, number: String, total: String) -> Bool {
        func clean(_ s: String) -> String { s.filter { !$0.isWhitespace && !$0.isNewline } }
        guard data.count > 2048, let pdf = PDFDocument(data: data), pdf.pageCount >= 1,
              let text = pdf.string.map(clean) else { return false }
        return text.contains(clean(number)) && text.contains(clean(total))
    }
    @MainActor static func printPDF(_ bytes: Data, name: String, completion: @escaping (Bool) -> Void) {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.jobName = name
        info.outputType = .general
        controller.printInfo = info
        controller.printingItem = bytes
        if !controller.present(animated: true, completionHandler: { _, done, error in completion(done && error == nil) }) {
            completion(false)
        }
    }
}
