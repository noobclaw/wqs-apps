import Foundation
import CoreGraphics
import zlib
#if canImport(UIKit)
import UIKit
#endif

private extension Data {
    mutating func number(_ n: Int) {
        var big = UInt32(truncatingIfNeeded:n).bigEndian
        Swift.withUnsafeBytes(of:&big) { append(contentsOf:$0) }
    }
}

private final class PNGWriter {
    let file: FileHandle
    var stream = z_stream()
    var scratch = [UInt8](repeating:0,count:65536)
    var initialized = false

    init(_ url: URL,_ width: Int,_ height: Int) throws {
        guard width > 0, height > 0, width <= Int32.max, height <= Int32.max,
              FileManager.default.createFile(atPath:url.path,contents:nil) else { throw Failure.output }
        file = try FileHandle(forWritingTo:url)
        guard deflateInit_(&stream,3,ZLIB_VERSION,Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw Failure.output }
        initialized = true
        try file.write(contentsOf:Data([137,80,78,71,13,10,26,10]))
        var header = Data()
        header.number(width)
        header.number(height)
        header.append(contentsOf:[8,6,0,0,0])
        try chunk("IHDR",header)
    }
    deinit { if initialized { deflateEnd(&stream) } }

    func chunk(_ name: String,_ bytes: Data) throws {
        var packet = Data()
        packet.number(bytes.count)
        packet.append(contentsOf:name.utf8)
        packet.append(bytes)
        let crc = packet.withUnsafeBytes { raw in
            crc32(0,raw.bindMemory(to:Bytef.self).baseAddress!.advanced(by:4),UInt32(bytes.count+4))
        }
        packet.number(Int(crc))
        try file.write(contentsOf:packet)
    }
    func feed(_ bytes: UnsafeRawBufferPointer,_ finish: Bool = false) throws {
        stream.next_in = UnsafeMutablePointer(mutating:bytes.bindMemory(to:Bytef.self).baseAddress)
        stream.avail_in = UInt32(bytes.count)
        repeat {
            let code = scratch.withUnsafeMutableBufferPointer { buf -> Int32 in
                stream.next_out = buf.baseAddress
                stream.avail_out = UInt32(buf.count)
                return deflate(&stream,finish ? Z_FINISH : Z_NO_FLUSH)
            }
            guard code == Z_OK || code == Z_STREAM_END else { throw Failure.output }
            let n = scratch.count-Int(stream.avail_out)
            if n > 0 { try chunk("IDAT",Data(scratch.prefix(n))) }
            if code == Z_STREAM_END { break }
        } while stream.avail_in > 0 || finish
    }
    func rows(_ pixels: [UInt32],_ width: Int) throws {
        var filter: UInt8 = 0
        try pixels.withUnsafeBytes { bytes in
            for start in stride(from:0,to:bytes.count,by:width*4) {
                try withUnsafeBytes(of:&filter) { try feed($0) }
                try feed(UnsafeRawBufferPointer(rebasing:bytes[start..<(start+width*4)]))
            }
        }
    }
    func finish() throws {
        try feed(UnsafeRawBufferPointer(start:nil,count:0),true)
        try chunk("IEND",Data())
        try file.close()
    }
}

struct Exporter {
    let roll: Roll
    let load: (Frame) throws -> Raster
    func tile(_ part: Layout,_ obscure: Bool = false) throws -> Raster {
        var image = try load(part.frame)
        image.mosaic(obscure ? [Bar(start:0,size:1)] : part.frame.bars)
        return image.slice(part,roll.horizontal,roll.cross)
    }
    func png(_ url: URL) throws {
        let writer = try PNGWriter(url,roll.width,roll.height)
        if !roll.horizontal {
            for part in roll.layout {
                try autoreleasepool { try writer.rows(tile(part).pixels,roll.width) }
            }
        } else {
            // Spool aligned tiles once. Read small slices into a bounded row band.
            let scratch = url.appendingPathExtension("raw")
            defer { try? FileManager.default.removeItem(at:scratch) }
            guard FileManager.default.createFile(atPath:scratch.path,contents:nil) else { throw Failure.output }
            let file = try FileHandle(forUpdating:scratch)
            defer { try? file.close() }
            let pieces = roll.layout, w = roll.width, h = roll.height
            for part in pieces {
                try autoreleasepool {
                    try tile(part).pixels.withUnsafeBytes { try file.write(contentsOf:$0) }
                }
            }
            let step = max(1, min(128,1000000/w))
            for y in stride(from:0,to:h,by:step) {
                let count = min(h-y,step)
                var band = [UInt32](repeating:0,count:count*w)
                for part in pieces {
                    let n = part.length
                    try file.seek(toOffset:UInt64((part.position*h+y*n)*4))
                    guard let data = try file.read(upToCount:count*n*4),data.count == count*n*4 else { throw Failure.output }
                    data.withUnsafeBytes { buf in
                        let pixels = buf.bindMemory(to:UInt32.self)
                        for j in 0..<count {
                            let x = j*w+part.position
                            band.replaceSubrange(x..<(x+n),with:pixels[(j*n)..<((j+1)*n)])
                        }
                    }
                }
                try writer.rows(band,w)
            }
        }
        try writer.finish()
    }

    // Draw only frames intersecting this page. Bounds are expressed in output pixels.
    func render(_ width: Int,_ height: Int,_ scale: CGFloat,_ offset: CGFloat = 0,_ obscure: Bool = false) throws -> Raster {
        var result = Raster(width,height)
        let wide = roll.horizontal
        for piece in roll.layout {
            let start = (CGFloat(piece.position)*scale).rounded()-offset
            let end = (CGFloat(piece.position+piece.length)*scale).rounded()-offset
            if end <= 0 || start >= CGFloat(wide ? width : height) { continue }
            let rect = wide ? CGRect(x:start,y:0,width:end-start,height:CGFloat(height)) :
                CGRect(x:0,y:CGFloat(height)-end,width:CGFloat(width),height:end-start)
            try autoreleasepool {
                let image = try tile(piece,obscure).image()
                try result.draw { ctx in
                    ctx.interpolationQuality = .high
                    ctx.draw(image,in:rect)
                }
            }
        }
        return result
    }
    func jpeg(_ url: URL) throws {
        let w = Double(roll.width), h = Double(roll.height)
        let scale = min(1,65500/max(w,h),sqrt(8000000/(w*h)))
        try render(max(1,Int(w*scale)),max(1,Int(h*scale)),scale).write(url,jpeg:true)
    }
    var pageCount: Int { Int(ceil(Double(roll.length)*595/(Double(roll.cross)*842))) }
    func pageImage(_ i: Int) throws -> CGImage {
        let wide = roll.horizontal
        return try render(wide ? 1684 : 1190,wide ? 1190 : 1684,1190/CGFloat(roll.cross),CGFloat(i*1684)).image()
    }
    #if canImport(UIKit)
    func pdf(_ url: URL) throws {
        let wide = roll.horizontal
        let bounds = CGRect(x:0,y:0,width:wide ? 842 : 595,height:wide ? 595 : 842)
        let pdf = UIGraphicsPDFRenderer(bounds:bounds)
        var failure: Error?
        try pdf.writePDF(to:url) { context in
            for i in 0..<pageCount {
                do {
                    try autoreleasepool {
                        let page = try pageImage(i)
                        context.beginPage()
                        UIImage(cgImage:page).draw(in:bounds)
                    }
                } catch { failure = error; break }
            }
        }
        if let failure { throw failure }
    }

    func card(_ obscure: Bool,_ count: String,_ made: String) throws -> UIImage {
        let ratio = min(940/CGFloat(roll.width),1050/CGFloat(roll.height))
        let w = max(1,Int(CGFloat(roll.width)*ratio)), h = max(1,Int(CGFloat(roll.height)*ratio))
        let image = UIImage(cgImage:try render(w,h,ratio,0,obscure).image())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let bounds = CGRect(x:0,y:0,width:1080,height:1350)
        return UIGraphicsImageRenderer(bounds:bounds,format:format).image { context in
            UIColor(red:0.067,green:0.075,blue:0.09,alpha:1).setFill()
            context.fill(bounds)
            image.draw(at:CGPoint(x:(1080-w)/2,y:140+(1050-h)/2))
            UIColor(red:0.886,green:0.333,blue:0.145,alpha:1).setFill()
            context.fill(CGRect(x:48,y:119,width:984,height:5))
            let style: [NSAttributedString.Key:Any] = [.font:UIFont.monospacedSystemFont(ofSize:37,weight:.medium),.foregroundColor:UIColor.white]
            ("\(count)   /   \(roll.width) × \(roll.height) px" as NSString).draw(at:CGPoint(x:48,y:45),withAttributes:style)
            (made as NSString).draw(at:CGPoint(x:48,y:1240),withAttributes:style)
        }
    }
    #endif
}
