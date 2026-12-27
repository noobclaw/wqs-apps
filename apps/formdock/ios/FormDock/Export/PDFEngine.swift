import PDFKit
import UIKit

enum PDFEngine {
    static func inspect(_ data: Data, name: String) throws -> Draft {
        guard let pdf = PDFDocument(data: data) else { throw Failure.invalid }
        guard !pdf.isLocked else { throw Failure.locked }
        guard pdf.pageCount > 0,
            pdf.allowsPrinting, pdf.allowsCommenting || pdf.allowsFormFieldEntry
        else { throw Failure.invalid }
        var certificate =
            data.range(of: Data("/Sig".utf8)) != nil && data.range(of: Data("/ByteRange".utf8)) != nil
        for index in 0..<pdf.pageCount {
            guard let page = pdf.page(at: index), let ref = page.pageRef else { throw Failure.invalid }
            let size = self.size(ref)
            guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite else {
                throw Failure.invalid
            }
            if !certificate {
                certificate = page.annotations.contains { annotation in
                    annotation.widgetFieldType == .signature
                        || (annotation.type == "Widget"
                            && String(describing: annotation.value(forAnnotationKey: .widgetFieldType) ?? "")
                                .contains("Sig"))
                }
            }
        }
        return Draft(name: name, count: pdf.pageCount, sha256: Disk.digest(data), hasDigitalSignature: certificate)
    }

    static func size(_ page: CGPDFPage) -> CGSize {
        let crop = page.getBoxRect(.cropBox).intersection(page.getBoxRect(.mediaBox))
        return page.rotationAngle % 180 == 0 ? crop.size : CGSize(width: crop.height, height: crop.width)
    }

    // Both screen and export use an upright, top-left origin in the displayed crop.
    static func drawPage(_ page: PDFPage, in context: CGContext) {
        guard let ref = page.pageRef else { return }
        let bounds = CGRect(origin: .zero, size: size(ref))
        context.saveGState()
        context.clip(to: bounds)
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.saveGState()
        context.concatenate(ref.getDrawingTransform(.cropBox, rect: bounds, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(ref)
        context.restoreGState()
        // PDFKit applies the page transform itself when drawing annotations.
        for annotation in page.annotations where annotation.shouldPrint || annotation.shouldDisplay {
            annotation.draw(with: .cropBox, in: context)
        }
        context.restoreGState()
    }

    static func stroke(_ autograph: Autograph, rect: CGRect) {
        let color: UIColor
        switch autograph.ink {
        case .black: color = UIColor(white: 0.08, alpha: 1)
        case .blue: color = UIColor(red: 0.07, green: 0.23, blue: 0.52, alpha: 1)
        case .slate: color = UIColor(red: 0.12, green: 0.26, blue: 0.30, alpha: 1)
        }
        color.setStroke()
        let width = min(rect.width, rect.height * autograph.aspect)
        let height = width / autograph.aspect
        func point(_ sample: Sample) -> CGPoint {
            CGPoint(x: rect.midX + (sample.x - 0.5) * width, y: rect.midY + (sample.y - 0.5) * height)
        }
        let path = UIBezierPath()
        path.lineWidth = max(0.65, min(width / 105, height / 22))
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        for line in autograph.strokes {
            guard let first = line.first else { continue }
            var previous = point(first)
            path.move(to: previous)
            for sample in line.dropFirst() {
                let p = point(sample)
                path.addQuadCurve(
                    to: CGPoint(x: (p.x + previous.x) / 2, y: (p.y + previous.y) / 2), controlPoint: previous)
                previous = p
            }
            path.addLine(to: previous)
        }
        path.stroke()
    }

    static func drawField(_ item: Field, size: CGSize) {
        let rect = item.rect(in: size)
        if let signature = item.autograph {
            stroke(signature, rect: rect.insetBy(dx: rect.width * 0.025, dy: rect.height * 0.04))
        } else if item.kind == .check {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: rect.minX + rect.width * 0.1, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.4, y: rect.maxY - rect.height * 0.12))
            path.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.08, y: rect.minY + rect.height * 0.12))
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.lineWidth = min(rect.width, rect.height) * 0.12
            UIColor(white: 0.1, alpha: 1).setStroke()
            path.stroke()
        } else {
            let value = item.value as NSString
            let base = UIFont.systemFont(ofSize: rect.height * 0.72, weight: .medium)
            let measure = value.size(withAttributes: [.font: base])
            let scale = min(1, rect.width * 0.95 / max(1, measure.width), rect.height / max(1, measure.height))
            let font = base.withSize(base.pointSize * scale)
            value.draw(
                at: CGPoint(x: rect.minX + rect.width * 0.025, y: rect.midY - measure.height * scale / 2),
                withAttributes: [.font: font, .foregroundColor: UIColor(white: 0.1, alpha: 1)])
        }
    }

    static func flatten(_ draft: Draft, source: URL, to destination: URL) throws {
        guard source.standardizedFileURL != destination.standardizedFileURL,
            !FileManager.default.fileExists(atPath: destination.path),
            let pdf = PDFDocument(data: try Disk.source(source, draft)), pdf.pageCount == draft.count
        else { throw Failure.damaged }
        let grouped = Dictionary(grouping: draft.fields, by: \.page)
        var requiresText = draft.fields.contains {
            ($0.kind == .text || $0.kind == .date) && !$0.value.trimmed.isEmpty
        }
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        do {
            try renderer.writePDF(to: destination) { renderer in
                for index in 0..<draft.count {
                    autoreleasepool {
                        guard let page = pdf.page(at: index), let ref = page.pageRef else { return }
                        if !requiresText { requiresText = !(page.string ?? "").trimmed.isEmpty }
                        let pageSize = size(ref)
                        renderer.beginPage(withBounds: CGRect(origin: .zero, size: pageSize), pageInfo: [:])
                        renderer.cgContext.setShouldAntialias(true)
                        drawPage(page, in: renderer.cgContext)
                        for item in grouped[index] ?? [] { drawField(item, size: pageSize) }
                    }
                }
            }
            try verify(destination, count: draft.count, requiresText: requiresText)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    static func verify(_ url: URL, count: Int, requiresText: Bool = true) throws {
        guard count > 0, try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 > 2048,
            let readback = PDFDocument(url: url), readback.pageCount == count
        else { throw Failure.verification }
        var needsText = requiresText
        for index in 0..<count {
            guard let page = readback.page(at: index), let ref = page.pageRef else { throw Failure.verification }
            let bounds = size(ref)
            guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0
            else { throw Failure.verification }
            if needsText && !(page.string ?? "").trimmed.isEmpty { needsText = false }
        }
        if needsText { throw Failure.verification }
    }
}
