import Foundation
import libxml2

final class RouteReader {
    private var track = Track(name: "", points: [])
    private var buffer = "", title = "", note = ""
    private var point: Point?, parent: Point?, shapes = [Point]()
    private var times = [String](), cursor = 0
    private var sparseTimes = false
    private var boundary = true, pin = false, place = false, coordinates = false
    private var root = ""
    static func parse(_ data: Data, name: String = "TrackFolio") throws -> Track {
        var bytes = data
        if data.starts(with: [80, 75]) {
            guard let file = try Archive.read(data, kml: true).first?.value else { throw Failure.invalid }
            bytes = file
        }
        guard bytes.count <= 96 << 20, bytes.range(of: Data("<!DOCTYPE".utf8)) == nil else {
            throw Failure.invalid
        }
        let reader = RouteReader()
        reader.track.name = name
        try bytes.withUnsafeBytes { raw in
            let flags = XML_PARSE_NONET.rawValue | XML_PARSE_NOERROR.rawValue | XML_PARSE_NOWARNING.rawValue
            let input = raw.bindMemory(to: CChar.self)
            guard let ptr = input.baseAddress,
                let xml = xmlReaderForMemory(ptr, Int32(bytes.count), nil, nil, Int32(flags))
            else { throw Failure.invalid }
            defer { xmlFreeTextReader(xml) }
            try reader.consume(xml)
        }
        guard reader.track.valid else { throw Failure.invalid }
        return reader.track
    }
    // Each node is consumed before advancing the reader. No borrowed C string
    // survives a read, and no document tree is materialized.
    private func consume(_ xml: xmlTextReaderPtr) throws {
        while true {
            let status = xmlTextReaderRead(xml)
            if status == 0 { return }
            guard status == 1 else { throw Failure.invalid }
            switch xmlTextReaderNodeType(xml) {
            case Int32(XML_READER_TYPE_ELEMENT.rawValue):
                let name = String(cString: xmlTextReaderConstLocalName(xml))
                try begin(name, xml)
                if xmlTextReaderIsEmptyElement(xml) == 1 { try end(name) }
            case Int32(XML_READER_TYPE_END_ELEMENT.rawValue):
                try end(String(cString: xmlTextReaderConstLocalName(xml)))
            case Int32(XML_READER_TYPE_TEXT.rawValue), Int32(XML_READER_TYPE_CDATA.rawValue):
                if let value = xmlTextReaderConstValue(xml) {
                    let text = String(cString: value)
                    if coordinates {
                        for ch in text {
                            if ch.isWhitespace { try flushCoordinate() } else { buffer.append(ch) }
                        }
                    } else {
                        buffer += text
                    }
                }
            case Int32(XML_READER_TYPE_DOCUMENT_TYPE.rawValue),
                Int32(XML_READER_TYPE_ENTITY_REFERENCE.rawValue):
                throw Failure.invalid
            default: break
            }
        }
    }
    private func attribute(_ key: String, _ xml: xmlTextReaderPtr) -> String? {
        guard xmlTextReaderMoveToAttribute(xml, key) == 1 else { return nil }
        defer { xmlTextReaderMoveToElement(xml) }
        guard let value = xmlTextReaderConstValue(xml) else { return nil }
        return String(cString: value)
    }
    private func append(_ p: Point) {
        var copy = p
        copy.start = boundary
        boundary = false
        track.points.append(copy)
    }
    private func begin(_ e: String, _ xml: xmlTextReaderPtr) throws {
        if root.isEmpty {
            root = e
            if !["gpx", "kml", "TrainingCenterDatabase"].contains(root) { throw Failure.invalid }
        }
        buffer.removeAll(keepingCapacity: true)
        switch e {
        case "trkseg", "rte", "Track":
            boundary = true; cursor = 0; times.removeAll()
        case "LineString": boundary = true; cursor = 0
        case "trkpt", "rtept", "wpt", "rpt":
            guard let lat = Double(attribute("lat", xml) ?? ""), let lon = Double(attribute("lon", xml) ?? "")
            else { throw Failure.invalid }
            if e == "rpt" { parent = point }
            if e == "wpt" { title = ""; note = "" }
            point = Point(lat: lat, lon: lon)
        case "Trackpoint": point = Point(lat: .nan, lon: .nan)
        case "Placemark": place = true; title = ""; note = ""; point = nil; times.removeAll(); cursor = 0
        case "Data": sparseTimes = attribute("name", xml) == "TrackFolioTimes"
        case "Point": pin = true
        case "coordinates": coordinates = true
        default: break
        }
    }
    private func flushCoordinate(gx: Bool = false) throws {
        guard !buffer.isEmpty else { return }
        let parts = buffer.split { gx ? $0.isWhitespace : $0 == "," }
        guard parts.count >= 2, let lon = Double(parts[0]), let lat = Double(parts[1]) else {
            throw Failure.invalid
        }
        var p = Point(lat: lat, lon: lon, ele: parts.count > 2 ? Double(parts[2]) : nil)
        if !pin && cursor < times.count { p.time = times[cursor].isEmpty ? nil : times[cursor]; cursor += 1 }
        if pin { point = p } else { append(p) }
        buffer.removeAll(keepingCapacity: true)
    }
    private func end(_ e: String) throws {
        switch e {
        case "trkpt", "rtept", "Trackpoint":
            if let p = point, p.valid {
                append(p)
                for q in shapes { append(q) }
            } else if e != "Trackpoint" {
                throw Failure.invalid
            }
            shapes.removeAll(keepingCapacity: true); point = nil
        case "rpt":
            if let p = point { shapes.append(p) }
            point = parent; parent = nil
        case "wpt", "Placemark":
            if let p = point {
                track.marks.append(Mark(point: p, name: title.isEmpty ? "◆" : title, note: note))
            }
            point = nil; place = false
        case "Point": pin = false
        case "coordinates": try flushCoordinate(); coordinates = false
        case "coord": try flushCoordinate(gx: true)
        case "ele", "AltitudeMeters": point?.ele = Double(buffer) ?? Double(clean)
        case "LatitudeDegrees": point?.lat = Double(clean) ?? .nan
        case "LongitudeDegrees": point?.lon = Double(clean) ?? .nan
        case "Time", "time":
            let stamp = clean
            point?.time = stamp.isEmpty ? nil : stamp
        case "when": times.append(clean)
        case "value" where sparseTimes: times = buffer.components(separatedBy: "|")
        case "Data": sparseTimes = false
        case "name":
            if place || point != nil {
                title = clean
            } else if !clean.isEmpty && track.points.isEmpty {
                track.name = clean
            }
        case "description", "desc": note = clean
        case "cmt": if note.isEmpty { note = clean }
        default: break
        }
        buffer.removeAll(keepingCapacity: true)
    }
    private var clean: String { buffer.trimmingCharacters(in: .whitespacesAndNewlines) }
}

private func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
}
// GPX coordinates and elevations use xsd:decimal, which disallows exponent notation.
private func decimal(_ value: Double) -> String {
    let raw = String(value)
    guard let e = raw.firstIndex(of: "e"), let exponent = Int(raw[raw.index(after: e)...]) else { return raw }
    let digits = raw[..<e].filter { $0.isNumber }
    let sign = value < 0 ? "-" : ""
    if exponent < 0 { return sign + "0." + String(repeating: "0", count: -exponent - 1) + digits }
    let places = exponent + 1
    if digits.count <= places { return sign + digits + String(repeating: "0", count: places - digits.count) }
    return sign + String(digits.prefix(places)) + "." + String(digits.dropFirst(places))
}
extension Point {
    func gpx(_ tag: String, _ extra: String = "") -> String {
        let height = ele.map { "<ele>\(decimal($0))</ele>" } ?? ""
        let stamp = time.map { "<time>\(escape($0))</time>" } ?? ""
        return "<\(tag) lat=\"\(decimal(lat))\" lon=\"\(decimal(lon))\">\(height)\(stamp)\(extra)</\(tag)>\n"
    }
    func coords(_ sep: String) -> String {
        "\(lon)\(sep)\(lat)" + (ele.map { sep + String($0) } ?? "")
    }
}
extension Track {
    func export(kml: Bool) -> Data {
        var xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        if !kml {
            xml += "<gpx xmlns=\"http://www.topografix.com/GPX/1/1\" version=\"1.1\" creator=\"TrackFolio\">"
            for m in marks {
                xml += m.point.gpx("wpt", "<name>\(escape(m.name))</name><desc>\(escape(m.note))</desc>")
            }
            xml += "<trk><name>\(escape(name))</name><trkseg>"
            for i in points.indices {
                if i > 0 && points[i].start { xml += "</trkseg><trkseg>" }
                xml += points[i].gpx("trkpt")
            }
            xml += "</trkseg></trk></gpx>"
        } else {
            xml +=
                "<kml xmlns=\"http://www.opengis.net/kml/2.2\" xmlns:gx=\"http://www.google.com/kml/ext/2.2\"><Document><name>\(escape(name))</name>"
            for m in marks {
                xml += "<Placemark><name>\(escape(m.name))</name><description>\(escape(m.note))</description>"
                xml += "<Point><coordinates>\(m.point.coords(","))</coordinates></Point></Placemark>"
            }
            var start = 0
            for end in 1...points.count where end == points.count || points[end].start {
                let segment = points[start..<end]
                xml += "<Placemark>"
                if segment.allSatisfy({ $0.time != nil }) {
                    xml += "<gx:Track>"
                    for p in segment { xml += "<when>\(escape(p.time ?? ""))</when>" }
                    for p in segment { xml += "<gx:coord>\(p.coords(" "))</gx:coord>" }
                    xml += "</gx:Track>"
                } else {
                    if segment.contains(where: { $0.time != nil }) {
                        let stamps = segment.map { $0.time ?? "" }.joined(separator: "|")
                        xml +=
                            "<ExtendedData><Data name=\"TrackFolioTimes\"><value>\(escape(stamps))</value></Data></ExtendedData>"
                    }
                    xml += "<LineString><coordinates>"
                    for p in segment { xml += p.coords(",") + "\n" }
                    xml += "</coordinates></LineString>"
                }
                xml += "</Placemark>"
                start = end
            }
            xml += "</Document></kml>"
        }
        return Data(xml.utf8)
    }
}
