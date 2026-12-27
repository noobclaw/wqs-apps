import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Vision
import CoreVideo

struct Stroke: Codable, Equatable {
    var keep: Bool
    var radius: Double // fraction of longest edge
    var points: [CGPoint]
}

struct Recipe: Codable, Equatable {
    var strokes: [Stroke] = []
    var halo = true
    var feather = 1
}

struct Format: Codable, Equatable {
    var ratio = 0 // square, portrait, source
    var fill = 80
    var kind = 0 // RGBA, white PNG, white JPEG
    var prefix = "sku"

    static let exportLimit = 4096
    static func fit(_ w: Int, _ h: Int, limit: Int = exportLimit) -> (Int,Int) {
        let edge = max(w,h)
        guard edge > limit else { return (w,h) }
        return (max(1,(w*limit+edge/2)/edge), max(1,(h*limit+edge/2)/edge))
    }

    func size(_ width: Int, _ height: Int) -> (Int, Int) {
        let (w,h) = Self.fit(width,height)
        let s = max(w, h)
        switch ratio {
        case 0: return (s, s)
        case 1:
            let unit = min((s+4)/5,Self.exportLimit/5)
            return (unit*4, unit*5)
        default: return (w, h)
        }
    }

    func name(_ index: Int) -> String {
        let safe = prefix.filter { $0.isLetter || $0.isNumber || "-_".contains($0) }.prefix(64)
        return (safe.isEmpty ? "sku" : String(safe)) + String(format: "-%03d.", index) + (kind == 2 ? "jpg" : "png")
    }
}

enum StudioError: Error { case image, archive, denied }

struct Plate {
    let w: Int, h: Int
    var pixels: [UInt8]
    static let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

    static func dimensions(_ file: URL) throws -> (Int, Int) {
        guard let src = CGImageSourceCreateWithURL(file as CFURL,nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 65535, h <= 65535 else { throw StudioError.image }
        return (props[kCGImagePropertyOrientation] as? Int ?? 1) >= 5 ? (h,w) : (w,h)
    }

    static func read(_ file: URL, limit: Int = Format.exportLimit) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache:false] as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 65535, h <= 65535,
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: min(limit,Format.exportLimit,max(w,h))
              ] as CFDictionary) else { throw StudioError.image }
        return cg
    }

    init(_ image: CGImage, orientation: Int = 1) throws {
        let rotated = (5...8).contains(orientation)
        let w = rotated ? image.height : image.width
        let h = rotated ? image.width : image.height
        self.w = w
        self.h = h
        pixels = [UInt8](repeating: 0, count: w*h*4)
        try pixels.withUnsafeMutableBytes { ptr in
            guard let c = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                    bytesPerRow: w*4, space: Self.rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw StudioError.image }
            // The native subsampling API returns sensor orientation. Transform
            // while copying into the plate so rotation needs no extra bitmap.
            let sx = [2,3,5,8].contains(orientation) ? -1.0 : 1.0
            let sy = [3,4,5,6].contains(orientation) ? -1.0 : 1.0
            c.translateBy(x:sx < 0 ? CGFloat(w) : 0,y:sy < 0 ? CGFloat(h) : 0)
            c.scaleBy(x:sx,y:sy)
            if rotated { c.concatenate(CGAffineTransform(a:0,b:1,c:1,d:0,tx:0,ty:0)) }
            c.draw(image, in: CGRect(x:0,y:0,width:image.width,height:image.height))
        }
        // A previously cut PNG already has an alpha channel. Undo the decoder's
        // premultiplication before processing its RGB in straight colour space.
        if image.alphaInfo != .none && image.alphaInfo != .noneSkipLast && image.alphaInfo != .noneSkipFirst {
            for i in stride(from:0,to:pixels.count,by:4) {
                let alpha = Int(pixels[i+3])
                if alpha == 0 || alpha == 255 { continue }
                for c in i...i+2 { pixels[c] = UInt8(clamping:(Int(pixels[c])*255 + alpha/2)/alpha) }
            }
        }
    }

    static func extractMask(from buffer: CVPixelBuffer) -> [UInt8]? {
        let type = CVPixelBufferGetPixelFormatType(buffer)
        guard type == kCVPixelFormatType_OneComponent32Float || type == kCVPixelFormatType_OneComponent8,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        var data = [UInt8]()
        data.reserveCapacity(width * height)
        for y in 0..<height {
            let row = base.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer))
            if type == kCVPixelFormatType_OneComponent32Float {
                let values = row.assumingMemoryBound(to: Float.self)
                for x in 0..<width {
                    let v = values[x]
                    data.append(v.isFinite ? UInt8(clamping: Int((min(1, max(0, v)) * 255).rounded())) : 0)
                }
            } else {
                data.append(contentsOf: UnsafeBufferPointer(start: row.assumingMemoryBound(to: UInt8.self), count: width))
            }
        }
        return data
    }

    static func mask(_ image: CGImage) -> [UInt8]? {
        try? requestMask(image)
    }

    static func requestMask(_ image: CGImage) throws -> [UInt8]? {
        #if !targetEnvironment(simulator)
        guard #available(macOS 14, *) else { return nil }
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let req = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([req])
        guard let obs = req.results?.first, !obs.allInstances.isEmpty else { return nil }
        let buffer = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
        guard CVPixelBufferGetWidth(buffer) == image.width, CVPixelBufferGetHeight(buffer) == image.height,
              let data = extractMask(from: buffer), data.contains(where: { $0 > 128 }) else { return nil }
        return data
        #else
        return nil
        #endif
    }

    private struct RGB {
        let r: UInt8, g: UInt8, b: UInt8

        func distance(_ other: RGB) -> Int {
            max(abs(Int(r)-Int(other.r)), max(abs(Int(g)-Int(other.g)), abs(Int(b)-Int(other.b))))
        }
        func cost(_ model: [RGB]) -> Int {
            var best = 255, index = 0
            while index < model.count && best > 0 {
                best = min(best, distance(model[index]))
                index += 1
            }
            return best
        }
        // Farthest-first initialization followed by two Lloyd updates.
        static func clusters(_ samples: [RGB]) -> [RGB] {
            guard let first = samples.first else { return [] }
            var centers = [first]
            while centers.count < 6 {
                var far = first, gap = 5
                for c in samples {
                    let d = c.cost(centers)
                    if d > gap { far = c; gap = d }
                }
                if gap == 5 { break }
                centers.append(far)
            }
            for _ in 0..<2 {
                var sum = Array(repeating: (r:0,g:0,b:0), count:centers.count)
                var n = Array(repeating: 0, count:centers.count)
                for c in samples {
                    var best = 0, gap = 256
                    for k in centers.indices {
                        let d = c.distance(centers[k])
                        if d < gap { gap = d; best = k }
                    }
                    sum[best].r += Int(c.r)
                    sum[best].g += Int(c.g)
                    sum[best].b += Int(c.b)
                    n[best] += 1
                }
                for k in centers.indices where n[k] > 0 {
                    centers[k] = RGB(r:UInt8(sum[k].r/n[k]),g:UInt8(sum[k].g/n[k]),b:UInt8(sum[k].b/n[k]))
                }
            }
            return centers
        }
    }

    func segment() -> [UInt8] {
        // Bound model fitting and graph storage independently of export resolution.
        let (cols,rows) = Format.fit(w,h,limit:512)
        let count = cols*rows
        func color(_ i: Int) -> RGB { RGB(r:pixels[i*4],g:pixels[i*4+1],b:pixels[i*4+2]) }
        var grid = [RGB](), ring = [Int](), border = [Int]()
        grid.reserveCapacity(count)
        var clear = 0
        let band = max(1,min(cols,rows)/32)
        for y in 0..<rows {
            for x in 0..<cols {
                let i = y*cols+x
                let p = (2*y+1)*h/(2*rows)*w + (2*x+1)*w/(2*cols)
                grid.append(color(p))
                let edge = min(x,y,cols-1-x,rows-1-y)
                if edge < band { ring.append(i) }
                if edge == 0 {
                    border.append(i)
                    if pixels[4*p+3] == 0 { clear += 1 }
                }
            }
        }
        if clear > border.count/2 { return (0..<w*h).map { pixels[4*$0+3] } }

        // Estimate sensor noise from the 90th percentile of adjacent ring differences.
        var histogram = [Int](repeating:0,count:256)
        for i in ring {
            if i%cols > 0 { histogram[grid[i].distance(grid[i-1])] += 1 }
            if i >= cols { histogram[grid[i].distance(grid[i-cols])] += 1 }
        }
        var remaining = histogram.reduce(0,+)*9/10
        var noise = 0
        while noise < 255 && remaining >= histogram[noise] {
            remaining -= histogram[noise]
            noise += 1
        }
        let tolerance = min(20,max(4,noise+2))

        let backdrop = stride(from:0,to:ring.count,by:(ring.count+2047)/2048).map { grid[ring[$0]] }
        let borderModel = RGB.clusters(backdrop)
        // Cover long lighting gradients with extra border colours. Never add
        // flood pixels to these anchors, so small steps cannot accumulate drift.
        let drift = min(10,tolerance+2)
        var anchors = borderModel
        for c in backdrop {
            if anchors.count >= 32 { break }
            if c.cost(anchors) > drift { anchors.append(c) }
        }

        // The initial flood seeds the models. The final flood fills enclosed holes.
        var queue = [Int32]()
        queue.reserveCapacity(count)
        func exterior(_ labels: [Bool]?) -> [Bool] {
            queue.removeAll(keepingCapacity:true)
            var seen = Array(repeating:false,count:count)
            for i in border { seen[i] = true; queue.append(Int32(i)) }
            var cursor = 0
            while cursor < queue.count {
                let i = Int(queue[cursor])
                cursor += 1
                func visit(_ j: Int) {
                    if seen[j] { return }
                    if let labels {
                        if labels[j] { return }
                    } else if grid[i].distance(grid[j]) > tolerance || grid[j].cost(anchors) > drift { return }
                    seen[j] = true
                    queue.append(Int32(j))
                }
                if i%cols > 0 { visit(i-1) }
                if i%cols+1 < cols { visit(i+1) }
                if i >= cols { visit(i-cols) }
                if i+cols < count { visit(i+cols) }
            }
            return seen
        }
        let smooth = exterior(nil)
        var labels = Array(repeating:false,count:count)
        var central = [RGB]()
        let centerStride = (count+8191)/8192
        for i in 0..<count where !smooth[i] {
            let x = i%cols, y = i/cols
            let center = abs(2*x-cols) <= cols/2 && abs(2*y-rows) <= rows/2
            labels[i] = center || grid[i].cost(borderModel) > tolerance
            if center && i%centerStride == 0 { central.append(grid[i]) }
        }
        // Alternately refit colour models and minimize local label energy
        // (data term, center prior and contrast-sensitive Potts neighbours).
        for pass in 0..<3 {
            var inside = central, outside = backdrop
            for i in stride(from:0,to:count,by:max(1,count/4093)) {
                if labels[i] { inside.append(grid[i]) } else { outside.append(grid[i]) }
            }
            let fg = RGB.clusters(inside)
            let bg = RGB.clusters(outside)
            for step in 0..<count {
                let i = pass == 1 ? count-1-step : step
                let x = i%cols, y = i/cols
                if x == 0 || x == cols-1 || y == 0 || y == rows-1 { continue }
                let seedPenalty = smooth[i] ? tolerance : 0
                let prior = 4 - 9*max(abs(2*x-cols)*100/cols,abs(2*y-rows)*100/rows)/100 - seedPenalty
                let c = grid[i]
                func vote(_ j: Int) -> Int {
                    let weight = 48/(6+c.distance(grid[j]))
                    return labels[j] ? weight : -weight
                }
                let support = vote(i-1)+vote(i+1)+vote(i-cols)+vote(i+cols)
                labels[i] = c.cost(bg) - min(24,c.cost(fg)) + prior + support > 0
            }
        }
        let outside = exterior(labels)
        // Snap coarse boundaries back to source RGB edges.
        var mask = [UInt8](repeating:0,count:w*h)
        for y in 0..<h {
            let gy = y*rows/h
            let ny = min(rows-1,max(0,gy + (2*(y*rows%h) < h ? -1:1)))
            for x in 0..<w {
                let i = y*w+x
                if pixels[4*i+3] == 0 { continue }
                let gx = x*cols/w
                var best = gy*cols+gx
                if cols != w || rows != h {
                    let nx = min(cols-1,max(0,gx + (2*(x*cols%w) < w ? -1:1)))
                    if outside[best] != outside[gy*cols+nx] || outside[best] != outside[ny*cols+gx] || outside[best] != outside[ny*cols+nx] {
                        let c = color(i)
                        for j in [gy*cols+nx,ny*cols+gx,ny*cols+nx] where c.distance(grid[j]) < c.distance(grid[best]) { best = j }
                    }
                }
                if !outside[best] { mask[i] = 255 }
            }
        }
        return mask
    }

    func paint(_ a: inout [UInt8], stroke: Stroke) {
        let r = max(1, stroke.radius * Double(max(w,h)))
        var last: CGPoint?
        for point in stroke.points {
            let p = CGPoint(x: point.x * CGFloat(w), y: point.y * CGFloat(h))
            let start = last ?? p
            let deltaX = Double(p.x - start.x)
            let deltaY = Double(p.y - start.y)
            let distance = (deltaX*deltaX + deltaY*deltaY).squareRoot()
            let steps = max(1, Int((distance/r*2).rounded(.up)))
            for k in 1...steps {
                let cx = Double(start.x) + deltaX*Double(k)/Double(steps)
                let cy = Double(start.y) + deltaY*Double(k)/Double(steps)
                for y in max(0,Int(cy-r))..<min(h,Int(cy+r)+1) {
                    let dy = Double(y) - cy
                    let dx: Double = sqrt(max(0, r*r - dy*dy))
                    for x in max(0,Int((cx-dx).rounded(.up)))..<min(w,Int(cx+dx)+1) {
                        a[y*w+x] = stroke.keep ? 255 : 0
                    }
                }
            }
            last = p
        }
    }

    private mutating func cut(_ recipe: Recipe, base: [UInt8]?) -> (CGRect, Double) {
        var a = base ?? segment()
        for stroke in recipe.strokes { paint(&a, stroke: stroke) }
        var left = w, top = h, right = -1, bottom = -1
        var sum = 0
        let r = max(1, recipe.feather)
        for i in 0..<w*h {
            let x = i%w, y = i/w
            var alpha = Int(a[i])
            if (alpha != 0 && alpha != 255) ||
                (x > 0 && a[i-1] != a[i]) || (x+1 < w && a[i+1] != a[i]) ||
                (y > 0 && a[i-w] != a[i]) || (y+1 < h && a[i+w] != a[i]) {
                // Bilateral kernel. Keep a small spatial contribution across strong edges.
                var total = 0, weight = 0, best = i, score = Int.min
                let center: Int = 4 * i
                for yy in max(0,y-r)...min(h-1,y+r) {
                    for xx in max(0,x-r)...min(w-1,x+r) {
                        let j = yy*w+xx
                        let dist = abs(y-yy)+abs(x-xx)
                        let neighbor: Int = 4 * j
                        let red: Int = abs(Int(pixels[center]) - Int(pixels[neighbor]))
                        let green: Int = abs(Int(pixels[center + 1]) - Int(pixels[neighbor + 1]))
                        let blue: Int = abs(Int(pixels[center + 2]) - Int(pixels[neighbor + 2]))
                        let diff: Int = red + green + blue
                        let wt = max(1, (2*r+2-dist)*96/(32+diff))
                        weight += wt
                        total += wt*Int(a[j])
                        let rank = Int(a[j])*16-dist
                        if rank > score { best = j; score = rank }
                    }
                }
                if recipe.feather > 0 { alpha = (total+weight/2)/weight }
                if recipe.halo && alpha > 0 && alpha < 255 {
                    // Extend straight foreground colour through the transition.
                    if a[i] == 255 {
                        let j = y > 0 && a[i-w] < 255 ? y+1 : y-1
                        if j >= 0 && j < h && a[j*w+x] == 255 { best = j*w+x }
                        if x+1 < w && x > 0 {
                            if a[i-1] < 255 && a[i+1] == 255 { best = i+1 }
                            if a[i+1] < 255 && a[i-1] == 255 { best = i-1 }
                        }
                    }
                    for c in 0..<3 { pixels[4*i+c] = pixels[4*best+c] }
                }
            }
            alpha = min(alpha,Int(pixels[i*4+3]))
            pixels[4*i+3] = UInt8(alpha)
            if alpha > 0 {
                sum += alpha
                left = min(left,x); right = max(right,x)
                top = min(top,y); bottom = max(bottom,y)
            }
        }
        if right < left { return (.zero,0) }
        return (CGRect(x:left,y:top,width:right-left+1,height:bottom-top+1), Double(sum)/Double(w*h*255))
    }

    private static func straightImage(_ data: NSData, width w: Int, height h: Int) throws -> CGImage {
        guard let provider = CGDataProvider(data: data as CFData),
              let cg = CGImage(width: w,height: h,bitsPerComponent: 8,bitsPerPixel: 32,bytesPerRow: 4*w,space: Self.rgb,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),provider: provider,
                               decode: nil,shouldInterpolate: true,intent: .defaultIntent) else { throw StudioError.image }
        return cg
    }

    // Accumulate alpha-weighted bilinear samples at full precision. Rounding
    // premultiplied channels to bytes before division loses colour at low alpha.
    private func frame(width: Int, height: Int, box: CGRect, scale: Double, white: Bool) throws -> CGImage {
        let dx = (Double(width) - Double(box.width)*scale)/2
        let dy = (Double(height) - Double(box.height)*scale)/2
        // Unmap each large canvas as soon as ImageIO releases the provider,
        // without leaving a batch of 64 MiB blocks in the allocator cache.
        let bytes = width*height*4
        guard let raw = mmap(nil,bytes,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0),
              raw != MAP_FAILED else { throw StudioError.image }
        let data = NSData(bytesNoCopy:raw,length:bytes,deallocator:{ p,n in munmap(p,n) })
        let out = raw.assumingMemoryBound(to:UInt8.self)
        if white { memset(out,255,data.length) }
        for y in 0..<height {
            let sy = (Double(y)+0.5-dy)/scale-0.5+Double(box.minY)
            if sy <= Double(box.minY)-1 || sy >= Double(box.maxY) { continue }
            let iy = Int(sy.rounded(.down))
            let fy = Int(((sy-Double(iy))*128).rounded())
            for x in 0..<width {
                let sx = (Double(x)+0.5-dx)/scale-0.5+Double(box.minX)
                let ix = Int(sx.rounded(.down))
                let fx = Int(((sx-Double(ix))*128).rounded())
                var alpha = 0, red = 0, green = 0, blue = 0
                for j in 0...1 {
                    for i in 0...1 {
                        guard (0..<w).contains(ix+i), (0..<h).contains(iy+j) else { continue }
                        let p = ((iy+j)*w+ix+i)*4
                        let weight = Int(pixels[p+3]) * (i == 0 ? 128-fx : fx) * (j == 0 ? 128-fy : fy)
                        alpha += weight
                        red += Int(pixels[p])*weight
                        green += Int(pixels[p+1])*weight
                        blue += Int(pixels[p+2])*weight
                    }
                }
                let a = (alpha+8192)/16384
                if a == 0 { continue }
                let p = (y*width+x)*4
                if white {
                    let matte = 255*(255*16384-alpha)
                    let divisor = 255*16384
                    out[p] = UInt8((red+matte+divisor/2)/divisor)
                    out[p+1] = UInt8((green+matte+divisor/2)/divisor)
                    out[p+2] = UInt8((blue+matte+divisor/2)/divisor)
                } else {
                    out[p] = UInt8((red+alpha/2)/alpha)
                    out[p+1] = UInt8((green+alpha/2)/alpha)
                    out[p+2] = UInt8((blue+alpha/2)/alpha)
                    out[p+3] = UInt8(a)
                }
            }
        }
        return try Self.straightImage(data,width:width,height:height)
    }

    static func render(_ src: CGImage, recipe: Recipe, format: Format?, vision: Bool = true) throws -> (CGImage,Double) {
        var plate = try Plate(src)
        return try plate.finish(recipe,format:format,base:vision ? mask(src) : nil)
    }

    private static func exportPlate(_ file: URL, width: Int, height: Int) throws -> Plate {
        // Use native decoder sampling when possible. A 4096px thumbnail of
        // an 8064px JPEG can otherwise force a full-resolution decode.
        let areaLimit = 5_400_000
        let edge = max(width,height)
        let area = width*height
        let scale = min(1,sqrt(Double(areaLimit)/Double(area)))
        let limit = min(Format.exportLimit,Int(Double(edge)*scale))
        if edge > Format.exportLimit,
           let factor = [2,4,8].first(where: { edge <= limit*$0 }),
           area/(factor*factor) >= areaLimit/2,
           let source = CGImageSourceCreateWithURL(file as CFURL,nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
           let image = CGImageSourceCreateImageAtIndex(source,0,[
               kCGImageSourceShouldCache:false, kCGImageSourceSubsampleFactor:factor
           ] as CFDictionary),
           max(image.width,image.height) <= limit {
            return try Plate(image,orientation:props[kCGImagePropertyOrientation] as? Int ?? 1)
        }
        return try Plate(read(file,limit:limit))
    }

    private static func scaleMask(_ mask: [UInt8], fromWidth: Int, fromHeight: Int,
                                  toWidth: Int, toHeight: Int) -> [UInt8] {
        if fromWidth == toWidth && fromHeight == toHeight { return mask }

        // Map pixel centers to source coordinates with eight fractional bits.
        func coordinate(_ index: Int, from source: Int, to target: Int) -> Int {
            let center: Int = (2 * index + 1) * 128
            let scaled: Int = center * source / target
            return max(0, scaled - 128)
        }

        var output = [UInt8](repeating: 0, count: toWidth * toHeight)
        for y in 0..<toHeight {
            let sy: Int = coordinate(y, from: fromHeight, to: toHeight)
            let top: Int = min(fromHeight - 1, sy >> 8)
            let bottom: Int = min(fromHeight - 1, top + 1)
            let topRow: Int = top * fromWidth
            let bottomRow: Int = bottom * fromWidth
            let fy: Int = sy & 255
            for x in 0..<toWidth {
                let sx: Int = coordinate(x, from: fromWidth, to: toWidth)
                let left: Int = min(fromWidth - 1, sx >> 8)
                let right: Int = min(fromWidth - 1, left + 1)
                let fx: Int = sx & 255
                let topLeft: Int = Int(mask[topRow + left])
                let topRight: Int = Int(mask[topRow + right])
                let bottomLeft: Int = Int(mask[bottomRow + left])
                let bottomRight: Int = Int(mask[bottomRow + right])
                let upper: Int = topLeft * (256 - fx) + topRight * fx
                let lower: Int = bottomLeft * (256 - fx) + bottomRight * fx
                let value: Int = upper * (256 - fy) + lower * fy
                output[y * toWidth + x] = UInt8((value + 32768) >> 16)
            }
        }
        return output
    }

    // Release the Vision request and decoder before allocating the framed image.
    static func export(_ file: URL, recipe: Recipe, format: Format, vision: Bool) throws -> CGImage {
        let neural: ([UInt8],Int,Int)? = try autoreleasepool {
            guard vision else { return nil }
            let small = try read(file,limit:900)
            guard let a = mask(small) else { return nil }
            return (a,small.width,small.height)
        }
        let (originalW,originalH) = try dimensions(file)
        var plate = try autoreleasepool { try exportPlate(file,width:originalW,height:originalH) }
        let base: [UInt8]?
        if let (mask, width, height) = neural {
            base = scaleMask(mask, fromWidth: width, fromHeight: height, toWidth: plate.w, toHeight: plate.h)
        } else {
            base = nil
        }
        let (box, _) = plate.cut(recipe, base: base)
        return try plate.framed(format,box:box,coverage:0,size:format.size(originalW,originalH)).0
    }

    private mutating func finish(_ recipe: Recipe, format: Format?, base: [UInt8]?) throws -> (CGImage,Double) {
        let (box,coverage) = cut(recipe,base:base)
        guard let format else {
            return (try Self.straightImage(Data(pixels) as NSData,width:w,height:h),coverage)
        }
        return try framed(format,box:box,coverage:coverage,size:format.size(w,h))
    }

    private func framed(_ format: Format, box: CGRect, coverage: Double, size: (Int,Int)) throws -> (CGImage,Double) {
        guard !box.isEmpty else { throw StudioError.image }
        let (width,height) = size
        let scale = min(CGFloat(width)/box.width,CGFloat(height)/box.height)*CGFloat(format.fill)/100
        let framedCoverage = coverage*Double(scale*scale)*Double(w*h)/Double(width*height)
        return (try frame(width:width,height:height,box:box,scale:scale,white:format.kind != 0),framedCoverage)
    }

    static func save(_ image: CGImage, to file: URL, jpeg: Bool = false) throws {
        guard let dst = CGImageDestinationCreateWithURL(file as CFURL, (jpeg ? UTType.jpeg : UTType.png).identifier as CFString,1,nil) else { throw StudioError.image }
        CGImageDestinationAddImage(dst,image,[kCGImageDestinationLossyCompressionQuality:0.98] as CFDictionary)
        guard CGImageDestinationFinalize(dst) else { throw StudioError.image }
    }
}
