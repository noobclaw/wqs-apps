import Foundation

enum Failure: Error { case invalid }
let samples = ["Dolomites_Seceda_Loop.gpx", "Kyoto_Fushimi_Ridge.kml", "Alpine_Pass_Garmin_Route.gpx"]

struct Point: Codable, Equatable {
    var lat: Double
    var lon: Double
    var ele: Double?
    var time: String?
    var start = false
    var valid: Bool {
        abs(lat) <= 90 && abs(lon) <= 180 && abs(ele ?? 0) < 100000
    }
    func distance(_ q: Point) -> Double {
        let k = Double.pi / 180
        let a = sin((q.lat - lat) * k / 2), b = sin((q.lon - lon) * k / 2)
        let h = a * a + cos(lat * k) * cos(q.lat * k) * b * b
        return 12742000 * asin(sqrt(min(1, h)))
    }
    var seconds: Double? {
        guard let time else { return nil }
        let style = Date.ISO8601FormatStyle(includingFractionalSeconds: time.contains("."))
        return (try? style.parse(time))?.timeIntervalSince1970
    }
}
struct Mark: Codable, Equatable {
    var point: Point
    var name: String
    var note = ""
}
struct Track: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var points: [Point]
    var marks = [Mark]()
    var isSample = false
    var valid: Bool {
        UUID(uuidString: id) != nil && points.count >= 2 && points.allSatisfy(\.valid)
            && marks.allSatisfy { $0.point.valid } && !name.isEmpty
    }
    func nearest(_ p: Point) -> Int {
        var best = Double.infinity, index = 0
        for i in points.indices {
            let d = points[i].distance(p)
            if d < best { best = d; index = i }
        }
        return index
    }
    func trim(_ range: ClosedRange<Int>, keep: Bool) -> Track {
        let selected = keep ? marks.filter { range.contains(nearest($0.point)) } : []
        var copy = Track(name: name + " · ✂", points: Array(points[range]), marks: selected, isSample: isSample)
        copy.points[0].start = true
        return copy
    }
    func split(_ at: Int) -> [Track] {
        guard at > 0, at < points.count - 1 else { return [] }
        var a = trim(0...at, keep: true), b = trim(at...(points.count - 1), keep: true)
        a.name = name + " · A"; b.name = name + " · B"
        return [a, b]
    }
    func reverse() -> Track {
        var copy = Track(
            name: name + " ↶", points: points.reversed(), marks: marks.reversed(), isSample: isSample)
        for i in points.indices {
            copy.points[i].start = i == 0 || points[points.count - i].start
            copy.points[i].time = points[i].time
        }
        return copy
    }
    func merge(_ other: Track) -> Track {
        var tail = other.points
        let p = points.last!, q = tail[0]
        if p.lat == q.lat && p.lon == q.lon && p.ele == q.ele && p.time == q.time {
            tail.removeFirst()
        } else {
            tail[0].start = false
        }
        return Track(
            name: name + " + " + other.name, points: points + tail,
            marks: marks + other.marks.filter { !marks.contains($0) }, isSample: isSample && other.isSample)
    }
}

// Typical recorder files contain tens of thousands of UTC fixes from the
// same day. Parse the day just once, retaining full ISO support for offsets.
private struct TimeReader {
    var day = ""
    var midnight = 0.0
    mutating func read(_ point: Point) -> Double? {
        guard let time = point.time else { return nil }
        let utc = time.utf8.withContiguousStorageIfAvailable { bytes -> Double? in
            guard bytes.count == 20, bytes[19] == 90, bytes[10] == 84, bytes[13] == 58, bytes[16] == 58 else {
                return nil
            }
            func pair(_ i: Int) -> Int {
                let a = Int(bytes[i]) - 48, b = Int(bytes[i + 1]) - 48
                guard (0...9).contains(a), (0...9).contains(b) else { return 100 }
                return 10 * a + b
            }
            let h = pair(11), m = pair(14), s = pair(17)
            guard h < 24, m < 60, s < 60 else { return nil }
            let clock = Double(h * 3600 + m * 60 + s)
            let date = String(decoding: bytes.prefix(10), as: UTF8.self)
            if date != day {
                guard let epoch = point.seconds else { return nil }
                day = date; midnight = epoch - clock
            }
            return midnight + clock
        }
        return (utc ?? nil) ?? point.seconds
    }
}
struct Analysis {
    let track: Track
    var distance = [Double](), grade = [Double](), speed = [Double]()
    var x = [Double](), y = [Double](), visible = [Int]()
    var minX = Double.infinity, minY = Double.infinity
    var width = 1.0, height = 1.0
    var gain = 0.0, loss = 0.0, duration = 0.0
    var low = Double.infinity, high = -Double.infinity, steep = 0.0, fastest = 0.0
    var total: Double { distance.last! }
    var clock: String {
        guard duration > 0 else { return "—" }
        return String(
            format: "%02d:%02d:%02d", Int(duration) / 3600, Int(duration) / 60 % 60, Int(duration) % 60)
    }
    init(_ t: Track) {
        track = t
        let first = t.points[0], k = cos(first.lat * .pi / 180) * 111195
        var last = first, previous: Double?, extreme: Double?
        var direction = 0
        var maxX = -Double.infinity, maxY = -Double.infinity, sum = 0.0
        var east = 0.0
        var timeReader = TimeReader()
        for p in t.points {
            let d = p.start ? 0 : last.distance(p)
            sum += d
            distance.append(sum)
            var delta = p.lon - last.lon
            if abs(delta) > 180 { delta += delta > 0 ? -360 : 360 }
            east += delta * k
            let south = (first.lat - p.lat) * 111195
            x.append(east); y.append(south)
            minX = min(minX, east); maxX = max(maxX, east)
            minY = min(minY, south); maxY = max(maxY, south)
            if p.start { extreme = nil; direction = 0; previous = nil }
            let now = timeReader.read(p)
            let dt = max(0, (now ?? 0) - (previous ?? now ?? 0))
            let v = dt > 0 && now != nil ? d * 3.6 / dt : 0
            if now != nil { duration += dt }
            speed.append(v); fastest = max(fastest, v)
            previous = now
            var slope = 0.0
            if let h = p.ele {
                low = min(low, h); high = max(high, h)
                if let old = last.ele, d > 0.01 { slope = 100 * (h - old) / d }
                let change = h - (extreme ?? h)
                // Follow every new extreme. Confirm a change of direction only outside the noise band.
                if extreme == nil || abs(change) >= 3 || change * Double(direction) > 0 {
                    if change != 0 { direction = change > 0 ? 1 : -1 }
                    gain += max(0, change); loss += max(0, -change); extreme = h
                }
            }
            grade.append(slope); steep = max(steep, abs(slope))
            last = p
        }
        if !low.isFinite { low = 0; high = 0 }
        width = max(1, maxX - minX); height = max(1, maxY - minY)
        let radius = max(width, height) / 1800
        var anchor = 0
        for i in x.indices {
            let dx = x[i] - x[anchor], dy = y[i] - y[anchor]
            if i == x.count - 1 || t.points[i].start || t.points[i + 1].start
                || dx * dx + dy * dy >= radius * radius
            {
                visible.append(i); anchor = i
            }
        }
        if visible.first != 0 { visible.insert(0, at: 0) }
    }
    func fraction(_ i: Int) -> Double {
        total > 0 ? distance[i] / total : Double(i) / Double(distance.count - 1)
    }
    func index(_ f: Double) -> Int {
        var l = 0, r = distance.count - 1
        while l < r {
            let m = (l + r) / 2
            if fraction(m) < f { l = m + 1 } else { r = m }
        }
        return l
    }
    func colorValue(_ i: Int, _ mode: Int) -> Double {
        if mode == 1 { return 0.5 + grade[i] / max(1, steep * 2) }
        if mode == 2 { return speed[i] / max(1, fastest) }
        return ((track.points[i].ele ?? low) - low) / max(1, high - low)
    }
}
struct Units {
    var imperial: Bool
    func length(_ m: Double, digits: Int = 1) -> String {
        String(format: "%.*f", digits, m / (imperial ? 1609.344 : 1000)) + (imperial ? " mi" : " km")
    }
    func altitude(_ m: Double) -> String {
        String(format: "%.0f", m * (imperial ? 3.28084 : 1)) + (imperial ? " ft" : " m")
    }
    func velocity(_ k: Double) -> String {
        String(format: "%.1f", k * (imperial ? 0.621371 : 1)) + (imperial ? " mph" : " km/h")
    }
}
struct Limits {
    var used: Int
    var installed: Double
    var active: Double
    var reviewed: Double
    func allowed(_ sample: Bool, _ pro: Bool) -> Bool { sample || pro || used < 2 }
    mutating func complete(success: Bool, sample: Bool, pro: Bool, now: Double) -> Bool {
        guard success, !sample, allowed(sample, pro) else { return false }
        if !pro { used += 1 }
        guard now - installed >= 259200, active >= 300, reviewed == 0 || now - reviewed >= 2592000 else {
            return false
        }
        reviewed = now
        return true
    }
}
