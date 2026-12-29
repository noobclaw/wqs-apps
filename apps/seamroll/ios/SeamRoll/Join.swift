import Foundation

struct Frame: Codable, Hashable, Identifiable {
    let id: String
    let width, height: Int
    var isSample = false
    var bars: [Bar] = []
    func length(_ horizontal: Bool) -> Int { horizontal ? width : height }
}

struct Bar: Codable, Hashable {
    var start = 0.25
    var size = 0.08
}

struct Seam: Codable, Equatable {
    var top = 0       // Leading chrome in the second frame
    var bottom = 0    // Trailing chrome in the first
    var overlap = 0
    var auto = false
}

struct Layout {
    let frame: Frame
    let start, end, position: Int
    var length: Int { end - start }
}

struct Roll: Codable {
    var frames: [Frame] = []
    var horizontal = false
    var strip = true
    var seams: [String: Seam] = [:]
    var isSample: Bool { !frames.isEmpty && frames.allSatisfy(\.isSample) }
    var indices: Range<Int> { 0..<max(0, frames.count - 1) }
    func key(_ i: Int) -> String {
        "\(horizontal)-\(strip)-\(frames[i].id)-\(frames[i+1].id)"
    }
    subscript(i: Int) -> Seam {
        get { seams[key(i)] ?? Seam() }
        set { seams[key(i)] = newValue }
    }
    mutating func match(_ load: (Frame) throws -> Raster) throws {
        for i in indices where seams[key(i)] == nil {
            try autoreleasepool {
                let a = try load(frames[i])
                let b = try load(frames[i+1])
                self[i] = Matcher.find(a, b, horizontal, strip)
            }
        }
        // Conflicting adjacent crops must never erase a frame.
        for i in indices {
            self[i] = bounded(i, self[i])
        }
    }
    func bounded(_ i: Int, _ edit: Seam) -> Seam {
        let before = i > 0 ? self[i-1].top + self[i-1].overlap : 0
        let after = i+1 < indices.count ? self[i+1].bottom : 0
        let a = max(0, frames[i].length(horizontal)-before-1)
        let b = max(0, frames[i+1].length(horizontal)-after-1)
        let top = min(b, max(0, edit.top))
        let bottom = min(a, max(0, edit.bottom))
        let n = min(b-top, frames[i].length(horizontal)-bottom, max(0,edit.overlap))
        return Seam(top:top,bottom:bottom,overlap:n,auto:edit.auto && edit.overlap == n && edit.top == top && edit.bottom == bottom)
    }
    var layout: [Layout] {
        var offset = 0
        return frames.enumerated().map { i,f in
            let start = i == 0 ? 0 : self[i-1].top + self[i-1].overlap
            let end = f.length(horizontal) - (indices.contains(i) ? self[i].bottom : 0)
            defer { offset += end-start }
            return Layout(frame:f,start:start,end:end,position:offset)
        }
    }
    var cross: Int { frames.map { $0.length(!horizontal) }.max() ?? 0 }
    var length: Int { layout.reduce(0) { $0 + $1.length } }
    var width: Int { horizontal ? length : cross }
    var height: Int { horizontal ? cross : length }
}

struct Usage: Codable {
    var exports = 0
    var first = Date()
    var seconds: TimeInterval = 0
    var lastReview: Date?
    func allowed(_ sample: Bool, _ pro: Bool) -> Bool { sample || pro || exports < 3 }
    mutating func completed(_ sample: Bool, at now: Date) -> Bool {
        guard !sample else { return false }
        exports += 1
        guard now.timeIntervalSince(first) >= 259200, seconds >= 300,
              now.timeIntervalSince(lastReview ?? .distantPast) >= 2592000 else { return false }
        lastReview = now
        return true
    }
}

private struct NCC {
    var n = 0.0, x = 0.0, y = 0.0, xx = 0.0, yy = 0.0, xy = 0.0
    mutating func add(_ a: Double,_ b: Double) {
        n += 1
        x += a
        y += b
        xx += a*a
        yy += b*b
        xy += a*b
    }
    var score: Double {
        let u = n*xx-x*x, v = n*yy-y*y
        guard u > n*n, v > n*n else { return 0 }
        return (n*xy-x*y)/sqrt(u*v)
    }
}

enum Matcher {
    // Sample identical transverse positions. Keep every axial pixel for refinement.
    private static func profile(_ image: Raster,_ horizontal: Bool,_ cross: Int,_ columns: Int) -> [Double] {
        let count = horizontal ? image.w : image.h
        var out = [Double](repeating:0,count:count*columns)
        for i in 0..<count {
            for j in 0..<columns {
                let c = (2*j+1)*cross/(2*columns)
                let p = image.axis(i,c,horizontal)
                let l = Int(p & 255)*77 + Int((p>>8)&255)*150 + Int((p>>16)&255)*29
                out[i*columns+j] = Double(l)/256
            }
        }
        return out
    }

    static func find(_ first: Raster,_ second: Raster,_ horizontal: Bool,_ strip: Bool) -> Seam {
        let m = horizontal ? first.w : first.h
        let n = horizontal ? second.w : second.h
        let cross = horizontal ? min(first.h,second.h) : min(first.w,second.w)
        let k = min(80,cross)
        guard min(m,n) >= 32, k >= 4 else { return Seam() }
        let a = profile(first,horizontal,cross,k)
        let b = profile(second,horizontal,cross,k)
        func fixed(_ tail: Bool) -> Int {
            guard strip else { return 0 }
            let cap = min(m,n)*(tail ? 22 : 28)/100
            // Track a run of differences across short gaps in text. Report its first
            // row only when the 75th percentile of column peak differences reaches 1.2.
            var columns = Set<Int>()
            var start = 0, lastChange = 0
            for i in 0..<cap {
                let u = (tail ? m-i-1 : i)*k
                let v = (tail ? n-i-1 : i)*k
                for j in 0..<k where abs(a[u+j]-b[v+j]) >= 1.2 {
                    if columns.isEmpty || i-lastChange > 4 {
                        columns.removeAll(keepingCapacity:true)
                        start = i
                    }
                    lastChange = i
                    columns.insert(j)
                    if columns.count > k/4 { return start }
                }
            }
            return 0 // no boundary, e.g. solid color or duplicate frame
        }
        var seam = Seam(top:fixed(false),bottom:fixed(true))
        let last = m-seam.bottom
        let head = seam.top
        let limit = min(m,n)-head-seam.bottom-1
        guard limit >= 24 else { return seam }
        func score(_ count: Int,_ step: Int) -> Double {
            var lum = NCC(), gradient = NCC()
            let rowStep = max(step, count/(step == 4 ? 80 : 300))
            for i in stride(from:0,to:count-step,by:rowStep) {
                let u = (last-count+i)*k, v = (head+i)*k
                for j in stride(from:0,to:k,by:step) {
                    let x = a[u+j], y = b[v+j]
                    lum.add(x,y)
                    gradient.add(a[u+j+step*k]-x,b[v+j+step*k]-y)
                }
            }
            return lum.score*0.60 + gradient.score*0.40
        }
        let coarse = stride(from:24,through:limit,by:4).map { ($0,score($0,4)) }.sorted { $0.1 > $1.1 }
        var peaks: [Int] = []
        for (i,_) in coarse where !peaks.contains(where:{abs(i-$0) <= 8}) {
            peaks.append(i)
            if peaks.count == 6 { break }
        }
        var fine = [Int:Double]()
        for p in peaks {
            for i in max(24,p-8)...min(limit,p+8) { fine[i] = score(i,1) }
        }
        guard let best = fine.max(by:{$0.value < $1.value}), best.value >= 0.72 else { return seam }
        let next = fine.filter { abs($0.key-best.key)>2 }.values.max() ?? 0
        if best.value-next > 0.055 {
            seam.auto = true
            seam.overlap = best.key
        }
        return seam
    }
}
