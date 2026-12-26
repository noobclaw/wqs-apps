import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
#if os(iOS)
import Vision
#endif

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

    func size(_ w: Int, _ h: Int) -> (Int, Int) {
        let s = max(w, h)
        switch ratio {
        case 0: return (s, s)
        case 1: return ((s + 4) / 5 * 4, (s + 4) / 5 * 5)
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

    static func read(_ file: URL, limit: Int = 65535) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(file as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 65535, h <= 65535,
              limit < 4096 || w*h <= 52000000,
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: min(limit,max(w,h))
              ] as CFDictionary) else { throw StudioError.image }
        return cg
    }

    init(_ image: CGImage) throws {
        let w = image.width, h = image.height
        self.w = w
        self.h = h
        pixels = [UInt8](repeating: 0, count: w*h*4)
        try pixels.withUnsafeMutableBytes { ptr in
            guard let c = CGContext(data: ptr.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                    bytesPerRow: w*4, space: Self.rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw StudioError.image }
            c.draw(image, in: CGRect(x: 0,y: 0,width: w,height: h))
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

    static func mask(_ image: CGImage) -> [UInt8]? {
        #if os(iOS) && !targetEnvironment(simulator)
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let req = VNGenerateForegroundInstanceMaskRequest()
        do {
            try handler.perform([req])
            guard let obs = req.results?.first, !obs.allInstances.isEmpty else { return nil }
            let buffer = try obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler)
            guard CVPixelBufferGetWidth(buffer) == image.width, CVPixelBufferGetHeight(buffer) == image.height,
                  CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent8,
                  CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
            var data = [UInt8]()
            data.reserveCapacity(image.width * image.height)
            for y in 0..<image.height {
                let row = base.advanced(by: y*CVPixelBufferGetBytesPerRow(buffer)).assumingMemoryBound(to: UInt8.self)
                data.append(contentsOf: UnsafeBufferPointer(start: row, count: image.width))
            }
            return data.contains(where: { $0 > 128 }) ? data : nil
        } catch { return nil }
        #else
        return nil
        #endif
    }

    // Robust per-channel perimeter median and a noise-adaptive connected flood.
    func segment() -> [UInt8] {
        let count = w*h
        var border = [Int]()
        for x in 0..<w { border += [x, (h-1)*w+x] }
        for y in 0..<h { border += [y*w, y*w+w-1] }
        if border.filter({pixels[4*$0+3] == 0}).count > border.count/2 {
            return (0..<count).map { pixels[4*$0+3] }
        }
        let bg = (0..<3).map { c in Int(border.map { pixels[4*$0+c] }.sorted()[border.count/2]) }
        var d = [UInt8](repeating: 0, count: count)
        for i in 0..<count {
            let r = abs(Int(pixels[4*i]) - bg[0])
            let g = abs(Int(pixels[4*i+1]) - bg[1])
            let b = abs(Int(pixels[4*i+2]) - bg[2])
            d[i] = UInt8(max(r,g,b))
        }
        let noise = Int(border.map { d[$0] }.sorted()[border.count*9/10])
        let low = min(42, max(8, noise+5)), high = low+18
        var a = [UInt8](repeating: 255, count: count)
        var queue = [Int32]()
        func visit(_ i: Int) {
            let delta = Int(d[i])
            if a[i] == 255 && delta < high {
                a[i] = UInt8(max(0, (delta-low)*255/18))
                queue.append(Int32(i))
            }
        }
        for i in border { visit(i) }
        var cursor = 0
        while cursor < queue.count {
            let i = Int(queue[cursor])
            cursor += 1
            if cursor >= 65536 && cursor*2 >= queue.count {
                queue.removeFirst(cursor)
                cursor = 0
            }
            if i%w > 0 { visit(i-1) }
            if i%w < w-1 { visit(i+1) }
            if i >= w { visit(i-w) }
            if i+w < count { visit(i+w) }
        }
        // Background seen through a handle is disconnected from the perimeter.
        for i in 0..<count where d[i] <= low || pixels[4*i+3] == 0 { a[i] = 0 }
        return a
    }

    func paint(_ a: inout [UInt8], stroke: Stroke) {
        let r = max(1, stroke.radius * Double(max(w,h)))
        var last: CGPoint?
        for point in stroke.points {
            let p = CGPoint(x: point.x * CGFloat(w), y: point.y * CGFloat(h))
            let start = last ?? p
            let steps = max(1, Int(ceil(hypot(p.x-start.x,p.y-start.y)/r*2)))
            for k in 1...steps {
                let cx = start.x + (p.x-start.x)*Double(k)/Double(steps)
                let cy = start.y + (p.y-start.y)*Double(k)/Double(steps)
                for y in max(0,Int(cy-r))..<min(h,Int(cy+r)+1) {
                    let dx = sqrt(max(0,r*r-pow(Double(y)-cy,2)))
                    for x in max(0,Int(ceil(cx-dx)))..<min(w,Int(cx+dx)+1) {
                        a[y*w+x] = stroke.keep ? 255 : 0
                    }
                }
            }
            last = p
        }
    }

    mutating func cut(_ recipe: Recipe, base: [UInt8]? = nil) throws -> (CGImage, CGRect, Double) {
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
                for yy in max(0,y-r)...min(h-1,y+r) {
                    for xx in max(0,x-r)...min(w-1,x+r) {
                        let j = yy*w+xx
                        let dist = abs(y-yy)+abs(x-xx)
                        let diff = abs(Int(pixels[4*i])-Int(pixels[4*j])) + abs(Int(pixels[4*i+1])-Int(pixels[4*j+1])) + abs(Int(pixels[4*i+2])-Int(pixels[4*j+2]))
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
        let data = Data(pixels)
        pixels.removeAll(keepingCapacity:false)
        guard let provider = CGDataProvider(data: data as CFData),
              let cg = CGImage(width: w,height: h,bitsPerComponent: 8,bitsPerPixel: 32,bytesPerRow: 4*w,space: Self.rgb,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),provider: provider,
                               decode: nil,shouldInterpolate: true,intent: .defaultIntent) else { throw StudioError.image }
        if right < left { return (cg,.zero,0) }
        return (cg, CGRect(x:left,y:top,width:right-left+1,height:bottom-top+1), Double(sum)/Double(w*h*255))
    }

    static func render(_ src: CGImage, recipe: Recipe, format: Format?, vision: Bool = true) throws -> (CGImage,Double) {
        var plate = try Plate(src)
        let (image,box,coverage) = try plate.cut(recipe, base: vision ? mask(src) : nil)
        guard let f = format else { return (image,coverage) }
        let (w,h) = f.size(src.width,src.height)
        guard !box.isEmpty, w*h <= 52000000, let crop = image.cropping(to: box),
              let c = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,space:rgb,
                                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { throw StudioError.image }
        if f.kind != 0 {
            c.setFillColor(gray: 1,alpha: 1)
            c.fill(CGRect(x:0,y:0,width:w,height:h))
        }
        let scale = min(CGFloat(w)/box.width,CGFloat(h)/box.height)*CGFloat(f.fill)/100
        let sw = box.width*scale, sh = box.height*scale
        c.interpolationQuality = .high
        c.draw(crop,in:CGRect(x:(CGFloat(w)-sw)/2,y:(CGFloat(h)-sh)/2,width:sw,height:sh))
        guard let output = c.makeImage() else { throw StudioError.image }
        return (output,coverage*scale*scale*Double(src.width*src.height)/Double(w*h))
    }

    static func save(_ image: CGImage, to file: URL, jpeg: Bool = false) throws {
        let data = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(data, (jpeg ? UTType.jpeg : UTType.png).identifier as CFString,1,nil) else { throw StudioError.image }
        CGImageDestinationAddImage(dst,image,[kCGImageDestinationLossyCompressionQuality:0.98] as CFDictionary)
        guard CGImageDestinationFinalize(dst) else { throw StudioError.image }
        try (data as Data).write(to:file,options:.atomic)
    }
}
