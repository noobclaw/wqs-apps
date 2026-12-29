import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers

enum Failure: Error { case image, output, denied }

struct Raster {
    let w,h: Int
    var pixels: [UInt32]
    static let space = CGColorSpace(name:CGColorSpace.sRGB)!
    static let flags = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    init(_ width: Int,_ height: Int,_ fill: UInt32 = 0xffffffff) {
        w = width
        h = height
        pixels = Array(repeating:fill,count:w*h)
    }
    init(_ url: URL, maxSide: Int = 100000) throws {
        guard let ref = CGImageSourceCreateWithURL(url as CFURL,nil),
              let props = CGImageSourceCopyPropertiesAtIndex(ref,0,nil) as? [CFString:Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, max(width,height) <= 100000,
              width*height <= 32000000 else { throw Failure.image }
        let opts: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                                    kCGImageSourceCreateThumbnailWithTransform:true,
                                    kCGImageSourceThumbnailMaxPixelSize:min(maxSide,max(width,height))]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(ref,0,opts as CFDictionary) else { throw Failure.image }
        self.init(cg.width,cg.height)
        try draw { ctx in ctx.draw(cg,in:CGRect(x:0,y:0,width:cg.width,height:cg.height)) }
    }
    mutating func draw(_ body: (CGContext)->Void) throws {
        let width = w, height = h
        try pixels.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data:buffer.baseAddress,width:width,height:height,bitsPerComponent:8,
                                      bytesPerRow:width*4,space:Self.space,bitmapInfo:Self.flags) else { throw Failure.image }
            body(ctx)
        }
    }
    func image() throws -> CGImage {
        let bytes = pixels.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data:bytes as CFData),
              let result = CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,
                                   space:Self.space,bitmapInfo:CGBitmapInfo(rawValue:Self.flags),provider:provider,
                                   decode:nil,shouldInterpolate:false,intent:.defaultIntent) else { throw Failure.image }
        return result
    }
    func write(_ url: URL, jpeg: Bool = false) throws {
        let type: UTType = jpeg ? .jpeg : .png
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL,type.identifier as CFString,1,nil) else { throw Failure.output }
        CGImageDestinationAddImage(dest,try image(),[kCGImageDestinationLossyCompressionQuality:0.94] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw Failure.output }
    }
    func axis(_ i: Int,_ c: Int,_ horizontal: Bool) -> UInt32 {
        pixels[horizontal ? c*w+i : i*w+c]
    }
    mutating func mosaic(_ bars: [Bar]) {
        let block = max(8,w/20)
        for bar in bars {
            let end = min(h,Int(ceil((bar.start+bar.size)*Double(h))))
            for y in stride(from:max(0,Int(bar.start*Double(h))),to:end,by:block) {
                for x in stride(from:0,to:w,by:block) {
                    let y1 = min(end,y+block), x1 = min(w,x+block)
                    var r = 0, g = 0, b = 0
                    for j in y..<y1 {
                        for i in x..<x1 {
                            let p = pixels[j*w+i]
                            r += Int(p&255)
                            g += Int((p>>8)&255)
                            b += Int((p>>16)&255)
                        }
                    }
                    let count = (x1-x)*(y1-y)
                    let rgb = (r/count) | ((g/count)<<8) | ((b/count)<<16)
                    let value = 0xff000000 | UInt32(rgb)
                    for j in y..<y1 {
                        for i in x..<x1 { pixels[j*w+i] = value }
                    }
                }
            }
        }
    }
    func slice(_ piece: Layout,_ horizontal: Bool,_ cross: Int) -> Raster {
        var out = Raster(horizontal ? piece.length : cross,horizontal ? cross : piece.length)
        let x = horizontal ? piece.start : 0, y = horizontal ? 0 : piece.start
        let length = min(w-x,out.w)
        for j in 0..<min(h-y,out.h) {
            let base = (j+y)*w+x
            out.pixels.replaceSubrange(j*out.w..<(j*out.w+length),with:pixels[base..<(base+length)])
        }
        return out
    }
    static func ghost(_ a: Raster,_ b: Raster,_ s: Seam,_ horizontal: Bool,_ diff: Bool) -> Raster {
        let cross = horizontal ? min(a.h,b.h) : min(a.w,b.w)
        let end = (horizontal ? a.w : a.h)-s.bottom
        let available = (horizontal ? b.w : b.h)-s.top
        let compare = s.overlap == 0 ? min(end,available,96) : s.overlap
        // Center the actual overlap, showing adjacent content where only one frame exists.
        let length = min(96,end+available-compare)
        let start = max(compare-end,min((compare-length)/2,available-length))
        let span = min(220,cross)
        var out = Raster(horizontal ? length : span,horizontal ? span : length,0xff000000)
        for i in 0..<length {
            let offset = start+i
            for j in 0..<span {
                let c = (cross-span)/2+j
                let index = horizontal ? j*length+i : i*span+j
                if offset < 0 {
                    out.pixels[index] = a.axis(end-compare+offset,c,horizontal)
                    continue
                }
                if offset >= compare {
                    out.pixels[index] = b.axis(s.top+offset,c,horizontal)
                    continue
                }
                let p = a.axis(end-compare+offset,c,horizontal)
                let q = b.axis(s.top+offset,c,horizontal)
                var v: UInt32 = 0xff000000
                for shift in [0,8,16] {
                    let x = Int((p>>shift)&255), y = Int((q>>shift)&255)
                    v |= UInt32(diff ? abs(x-y) : (x+y)/2)<<shift
                }
                out.pixels[index] = v
            }
        }
        return out
    }
}
