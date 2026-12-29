import SwiftUI
import UIKit

func bundleJPG(_ name: String) -> UIImage? {
    if let img = UIImage(named: name + ".jpg") { return img }
    return Bundle.main.path(forResource: name, ofType: "jpg").flatMap(UIImage.init(contentsOfFile:))
}

private let mint = UIColor(red: 0.22, green: 0.84, blue: 0.67, alpha: 1)
private let ember = UIColor(red: 0.94, green: 0.34, blue: 0.1, alpha: 1)
private let ink = UIColor(red: 0.03, green: 0.18, blue: 0.15, alpha: 1)

struct Projection {
    let a: Analysis
    let center: CGPoint
    let scale: Double
    init(_ a: Analysis, _ box: CGRect, zoom: Double = 1, offset: CGSize = .zero) {
        self.a = a
        scale = min(box.width / a.width, box.height / a.height) * zoom
        center = CGPoint(x: box.midX + offset.width, y: box.midY + offset.height)
    }
    func point(_ i: Int) -> CGPoint {
        let x = (a.x[i] - a.minX - a.width / 2) * scale
        let y = (a.y[i] - a.minY - a.height / 2) * scale
        return CGPoint(x: center.x + x, y: center.y + y)
    }
    func mark(_ p: Point) -> CGPoint {
        let first = a.track.points[0]
        let start = point(0)
        var delta = p.lon - first.lon
        if abs(delta) > 180 { delta += delta > 0 ? -360 : 360 }
        let dx = delta * cos(first.lat * .pi / 180) * 111195
        return CGPoint(x: start.x + dx * scale, y: start.y + (first.lat - p.lat) * 111195 * scale)
    }
}
private func label(
    _ text: String, at p: CGPoint, size: CGFloat, color: UIColor,
    width: CGFloat = 180, mono: Bool = true, halo: UIColor? = nil
) {
    let font =
        mono
        ? UIFont.monospacedSystemFont(ofSize: size, weight: .semibold)
        : UIFont.systemFont(ofSize: size, weight: .bold)
    var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    let rect = CGRect(origin: p, size: CGSize(width: width, height: size * 1.45))
    if let halo {
        attributes[.strokeColor] = halo; attributes[.strokeWidth] = 24
        (text as NSString).draw(in: rect, withAttributes: attributes)
        attributes[.strokeWidth] = 0
    }
    (text as NSString).draw(in: rect, withAttributes: attributes)
}
private func disk(_ c: CGContext, _ p: CGPoint, _ r: CGFloat, _ color: UIColor) {
    c.setFillColor(color.cgColor)
    c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
}
private func shade(_ f: Double) -> UIColor {
    let t = min(1, max(0, f))
    return UIColor(hue: (1 - t) * 0.47, saturation: 0.82, brightness: 0.82 + 0.17 * t, alpha: 1)
}
private func route(_ c: CGContext, _ map: Projection, mode: Int, range: ClosedRange<Int>?, card: Bool) {
    let a = map.a
    c.setLineCap(.round); c.setLineJoin(.round)
    for pass in 0...1 {
        c.setLineWidth(card ? (pass == 0 ? 23 : 13) : (pass == 0 ? 8 : 5))
        var last = map.point(0)
        for i in a.visible.dropFirst() {
            let p = map.point(i)
            if !a.track.points[i].start {
                var color: UIColor = card ? .systemOrange : shade(a.colorValue(i, mode))
                if let range, !range.contains(i) { color = .systemGray3 }
                if pass == 0 { color = card ? ink : .white.withAlphaComponent(0.84) }
                c.setStrokeColor(color.cgColor)
                c.move(to: last); c.addLine(to: p); c.strokePath()
            }
            last = p
        }
    }
    for i in [0, a.distance.count - 1] {
        let p = map.point(i)
        disk(c, p, card ? 21 : 9, .white); disk(c, p, card ? 13 : 7, i == 0 ? ink : ember)
        if !card { label(i == 0 ? "▶" : "■", at: CGPoint(x: p.x - 4, y: p.y - 6), size: 9, color: .white) }
    }
}
private func contours(_ c: CGContext, _ map: Projection) {
    let a = map.a
    for part in [0.16, 0.57, 0.84] {
        let i = a.index(part)
        let p = map.point(i)
        let height = a.colorValue(i, 0)
        let radius = min(720, max(52, map.scale * max(a.width, a.height) * 0.48))
        c.saveGState()
        c.translateBy(x: p.x, y: p.y); c.rotate(by: part * 4)
        c.scaleBy(x: 1, y: 0.65)
        for ring in 1...14 {
            let r = radius * Double(ring) / 14
            for j in 0...96 {
                let angle = Double(j) * Double.pi / 48
                let d = r * (1 + 0.09 * sin(4 * angle + part) + 0.05 * cos(7 * angle + r / 60))
                let q = CGPoint(x: d * cos(angle), y: d * sin(angle))
                if j == 0 { c.move(to: q) } else { c.addLine(to: q) }
            }
            c.setFillColor((height > 0.5 ? UIColor.white : mint).withAlphaComponent(0.012).cgColor)
            c.setStrokeColor(ink.withAlphaComponent(0.16).cgColor)
            c.setLineWidth(0.6); c.drawPath(using: .fillStroke)
        }
        c.restoreGState()
    }
}

struct Topography: UIViewRepresentable {
    var a: Analysis
    var units: Units
    var mode: Int
    var index: Int
    var trim: ClosedRange<Int>?
    var focus: Int?
    var zoom: Double
    var offset: CGSize
    var dark: Bool
    func makeUIView(context: Context) -> Surface { Surface() }
    func updateUIView(_ view: Surface, context: Context) {
        view.isOpaque = false; view.backgroundColor = .clear; view.model = self; view.setNeedsDisplay()
    }
    final class Surface: UIView {
        var model: Topography?
        override func draw(_ rect: CGRect) {
            guard let m = model, let c = UIGraphicsGetCurrentContext() else { return }
            let w = bounds.width, h = bounds.height
            let box = CGRect(x: 44, y: 82, width: max(40, w - 134), height: max(30, h - 166))
            let map = Projection(m.a, box, zoom: m.zoom, offset: m.offset)
            let fg: UIColor = m.dark ? .white : ink
            let bg: UIColor = m.dark ? ink : .white
            contours(c, map)
            route(c, map, mode: m.mode, range: m.trim, card: false)
            for (i, mark) in m.a.track.marks.enumerated() {
                let p = map.mark(mark.point)
                disk(c, p, 6, .white); disk(c, p, 4, m.focus == i ? ember : ink)
                let x = min(w - 160, max(6, p.x - 25))
                label(
                    mark.name, at: CGPoint(x: x, y: p.y - 23), size: 11, color: fg, width: 144, mono: false,
                    halo: bg)
            }
            if let range = m.trim {
                for i in [range.lowerBound, range.upperBound] {
                    let p = map.point(i)
                    disk(c, p, 13, .white); disk(c, p, 11, ember)
                    label(
                        i == range.lowerBound ? "A" : "B", at: CGPoint(x: p.x - 4, y: p.y - 8), size: 13,
                        color: .white)
                }
            } else {
                var p = map.point(m.index)
                if let i = m.focus, m.a.track.marks.indices.contains(i) {
                    p = map.mark(m.a.track.marks[i].point)
                }
                disk(c, p, 10, .white); disk(c, p, 7, ember)
                let x = min(w - 96, max(6, p.x - 91))
                let y = p.y - 14
                ink.setFill()
                UIBezierPath(roundedRect: CGRect(x: x, y: y, width: 78, height: 26), cornerRadius: 13).fill()
                let value = m.units.altitude(m.a.track.points[m.index].ele ?? 0)
                label(value, at: CGPoint(x: x + 9, y: y + 5), size: 12, color: .white)
            }
            let metres = 54 / map.scale
            let digits = min(6, max(1, Int(ceil(log10(1609 / metres))) + 1))
            label(
                m.units.length(metres, digits: digits), at: CGPoint(x: 13, y: h - 47), size: 10, color: fg,
                halo: bg)
            c.setStrokeColor(fg.cgColor); c.setLineWidth(1.5)
            c.strokeLineSegments(between: [CGPoint(x: 14, y: h - 28), CGPoint(x: 68, y: h - 28)])
            disk(c, CGPoint(x: w - 35, y: h - 37), 21, bg.withAlphaComponent(0.9))
            label("N", at: CGPoint(x: w - 38, y: h - 56), size: 9, color: fg)
            label("▲", at: CGPoint(x: w - 41, y: h - 46), size: 12, color: ember)
            label("▼", at: CGPoint(x: w - 41, y: h - 36), size: 12, color: fg)
        }
    }
}
struct CardArt {
    let a: Analysis
    let units: Units
    let hide: Bool
    let captions: [String]
    func render() throws -> URL {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = true
        let size = CGSize(width: 1080, height: 1350)
        let png = UIGraphicsImageRenderer(size: size, format: format).pngData { ctx in
            let c = ctx.cgContext
            let rect = CGRect(origin: .zero, size: size)
            ink.setFill(); c.fill(rect)
            bundleJPG("printmap")?.draw(in: rect)
            label(a.track.name, at: CGPoint(x: 52, y: 45), size: 54, color: .white, width: 980, mono: false)
            let map = Projection(a, CGRect(x: 95, y: 205, width: 890, height: 640))
            route(c, map, mode: 0, range: nil, card: true)
            if !hide {
                let p = a.track.points[0]
                label(
                    String(format: "%.6f   %.6f", p.lat, p.lon), at: CGPoint(x: 55, y: 126), size: 29,
                    color: mint, width: 960)
                for mark in a.track.marks {
                    let q = map.mark(mark.point)
                    disk(c, q, 12, mint)
                    label(
                        mark.name, at: CGPoint(x: q.x - 30, y: q.y - 44), size: 25, color: .white, width: 300,
                        halo: ink)
                }
            }
            ink.withAlphaComponent(0.9).setFill()
            UIBezierPath(roundedRect: CGRect(x: 32, y: 912, width: 1016, height: 410), cornerRadius: 44).fill()
            c.setStrokeColor(mint.cgColor); c.setLineWidth(6)
            c.move(to: CGPoint(x: 80, y: 1060))
            for i in a.visible {
                let h = a.colorValue(i, 0)
                c.addLine(to: CGPoint(x: 80 + 920 * a.fraction(i), y: 1060 - 110 * h))
            }
            c.strokePath()
            let values = [
                units.length(a.total), "+" + units.altitude(a.gain), String(format: "%.1f%%", a.steep),
            ]
            for i in 0..<3 {
                let x = CGFloat(79 + 322 * i)
                label(captions[i], at: CGPoint(x: x, y: 1105), size: 27, color: mint, width: 305, mono: false)
                label(values[i], at: CGPoint(x: x, y: 1154), size: 42, color: .white, width: 315)
            }
            label(captions[3], at: CGPoint(x: 80, y: 1243), size: 26, color: .white, width: 940, mono: false)
        }
        let url = URL.cachesDirectory.appendingPathComponent("Cards").appendingPathComponent(
            "TrackFolio-" + UUID().uuidString + ".png")
        try Vault.atomicWrite(png, to: url); try Vault.exclude(url)
        return url
    }
}
