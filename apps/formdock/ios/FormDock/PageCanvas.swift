import PDFKit
import SwiftUI

struct PageCanvas: UIViewRepresentable {
    let page: PDFPage
    let fields: [Field]
    let selection: UUID?
    let select: (UUID?) -> Void
    let change: (Field) -> Void

    func makeUIView(context: Context) -> ScrollPage { ScrollPage(page: page) }
    func updateUIView(_ view: ScrollPage, context: Context) {
        view.sheet.fields = fields
        view.sheet.selection = selection
        view.sheet.select = select
        view.sheet.change = change
        view.sheet.setNeedsDisplay()
    }
}

final class ScrollPage: UIScrollView, UIScrollViewDelegate {
    let sheet: PaperView
    private var lastSize = CGSize.zero
    init(page: PDFPage) {
        sheet = PaperView(page: page)
        super.init(frame: .zero)
        addSubview(sheet)
        delegate = self
        maximumZoomScale = 6
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        panGestureRecognizer.require(toFail: sheet.drag)
    }
    required init?(coder: NSCoder) { nil }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, bounds.size != lastSize else { return }
        let heightOnly = bounds.width == lastSize.width
        lastSize = bounds.size
        if heightOnly && zoomScale > minimumZoomScale {
            centerSheet()
            return
        }
        let size = sheet.logical
        let ratio = min(bounds.width / size.width, bounds.height / size.height)
        zoomScale = 1
        sheet.frame = CGRect(origin: .zero, size: CGSize(width: size.width * ratio, height: size.height * ratio))
        contentSize = sheet.frame.size
        centerSheet()
    }
    func centerSheet() {
        sheet.center = CGPoint(
            x: max(contentSize.width, bounds.width) / 2, y: max(contentSize.height, bounds.height) / 2)
    }
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { sheet }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerSheet() }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        sheet.contentScaleFactor = min(8, scale * traitCollection.displayScale)
        sheet.setNeedsDisplay()
    }
}

final class PaperView: UIView, UIGestureRecognizerDelegate {
    let page: PDFPage
    let logical: CGSize
    let drag = UIPanGestureRecognizer()
    var fields: [Field] = []
    var selection: UUID?
    var select: ((UUID?) -> Void)?
    var change: ((Field) -> Void)?
    private var initial: Field?
    private var preview: Field?
    private var resizing = false
    init(page: PDFPage) {
        self.page = page
        logical = page.pageRef.map(PDFEngine.size) ?? Demo.size
        super.init(frame: .zero)
        backgroundColor = .white
        contentMode = .redraw
        layer.shadowOpacity = 0.13
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 2)
        drag.maximumNumberOfTouches = 1
        drag.addTarget(self, action: #selector(moveField))
        drag.delegate = self
        addGestureRecognizer(drag)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
    }
    required init?(coder: NSCoder) { nil }

    private func hit(_ point: CGPoint) -> Field? {
        fields.last { $0.rect(in: bounds.size).insetBy(dx: -5, dy: -6).contains(point) }
    }
    @objc private func tap(_ gesture: UITapGestureRecognizer) { select?(hit(gesture.location(in: self))?.id) }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard gesture === drag else { return true }
        let p = gesture.location(in: self)
        let translation = drag.translation(in: self)
        let start = CGPoint(x: p.x - translation.x, y: p.y - translation.y)
        initial = hit(start)
        resizing = false
        if let item = fields.first(where: { $0.id == selection }) {
            let r = item.rect(in: bounds.size)
            if abs(start.x - r.maxX) < 12 && abs(start.y - r.maxY) < 12 {
                initial = item
                resizing = true
            }
        }
        return initial != nil
    }
    @objc private func moveField() {
        guard var item = initial else { return }
        if drag.state == .began { select?(item.id) }
        let delta = drag.translation(in: self)
        item.move(dx: delta.x / bounds.width, dy: delta.y / bounds.height, resize: resizing)
        switch drag.state {
        case .ended, .cancelled:
            let final = drag.state == .cancelled ? (preview ?? item) : item
            if final != initial { change?(final) }
            initial = nil
            preview = nil
        case .failed:
            initial = nil
            preview = nil
        default:
            preview = item
        }
        setNeedsDisplay()
    }
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let scale = bounds.width / logical.width
        ctx.scaleBy(x: scale, y: scale)
        PDFEngine.drawPage(page, in: ctx)
        let color = UIColor(rgb: 0x9A6B10)
        for saved in fields {
            let field = preview.flatMap { $0.id == saved.id ? $0 : nil } ?? saved
            let area = field.rect(in: logical)
            let active = selection == field.id
            ctx.setFillColor(color.withAlphaComponent(0.055).cgColor)
            ctx.fill(area)
            ctx.setStrokeColor(color.cgColor)
            ctx.stroke(area, width: (active ? 1.3 : 0.5) / scale)
            PDFEngine.drawField(field, size: logical)
            if active {
                for x in [area.minX, area.maxX] {
                    for y in [area.minY, area.maxY] {
                        let radius = (x == area.maxX && y == area.maxY ? 5.0 : 3.0) / scale
                        let handle = CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)
                        ctx.setFillColor(UIColor.white.cgColor)
                        ctx.fillEllipse(in: handle)
                        ctx.setLineWidth(1.5 / scale)
                        ctx.strokeEllipse(in: handle)
                    }
                }
            }
        }
    }
}
