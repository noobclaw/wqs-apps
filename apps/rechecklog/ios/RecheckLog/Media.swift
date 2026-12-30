import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum Media {
    static let cache: NSCache<NSURL,CGImage> = {
        let c = NSCache<NSURL,CGImage>()
        c.totalCostLimit = 24 * 1024 * 1024
        c.countLimit = 60
        return c
    }()
    static func decode(_ url: URL, limit: Int = 400) -> CGImage? {
        if limit == 400, let cached = cache.object(forKey: url as NSURL) { return cached }
        guard let source = CGImageSourceCreateWithURL(url as CFURL,
                [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: limit,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        if limit == 400 { cache.setObject(image,forKey: url as NSURL,cost: image.bytesPerRow * image.height) }
        return image
    }
    static func jpeg(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data,UTType.jpeg.identifier as CFString,1,nil) else { throw FieldError.media }
        CGImageDestinationAddImage(dest,image,[kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw FieldError.media }
        return data as Data
    }
    static func original(_ data: Data) throws -> Data {
        guard let source = CGImageSourceCreateWithData(data as CFData,nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0 else { throw FieldError.media }
        if CGImageSourceGetType(source) as String? == UTType.jpeg.identifier { return data }
        guard let image = CGImageSourceCreateThumbnailAtIndex(source,0,[
            kCGImageSourceThumbnailMaxPixelSize:max(w,h),
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true
        ] as CFDictionary) else { throw FieldError.media }
        return try jpeg(image)
    }
    static func fit(_ image: CGImage, in box: CGRect, aspectFill: Bool = false) -> CGRect {
        let sx = box.width/CGFloat(image.width), sy = box.height/CGFloat(image.height)
        let scale = aspectFill ? max(sx,sy) : min(sx,sy)
        let w = CGFloat(image.width)*scale, h = CGFloat(image.height)*scale
        return CGRect(x:box.midX-w/2,y:box.midY-h/2,width:w,height:h)
    }
    static func path(_ mark: Mark, in frame: CGRect) -> CGPath {
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x:frame.minX+p.x*frame.width,y:frame.minY+p.y*frame.height)
        }
        let a = point(mark.a), b = point(mark.b), path = CGMutablePath()
        let r = min(frame.width,frame.height)*0.04
        switch mark.kind {
        case .pin:
            path.addEllipse(in: CGRect(x:a.x-r,y:a.y-2*r,width:2*r,height:2*r))
            path.move(to:a)
            path.addLine(to:CGPoint(x:a.x,y:a.y-1.2*r))
        case .circle:
            let radius = max(r,hypot(a.x-b.x,a.y-b.y))
            path.addEllipse(in:CGRect(x:a.x-radius,y:a.y-radius,width:2*radius,height:2*radius))
        case .arrow:
            let angle = atan2(a.y-b.y,a.x-b.x)
            path.move(to:a)
            path.addLine(to:b)
            for t in [angle-0.55,angle+0.55] {
                path.move(to:b)
                path.addLine(to:CGPoint(x:b.x+cos(t)*r*2,y:b.y+sin(t)*r*2))
            }
        }
        return path
    }
}

// Architectural details are rendered at double the inspection thumbnail size.
enum Demonstration {
    static func detail(_ type: Int, repaired: Bool) throws -> Data {
        guard let c = CGContext(data:nil,width:800,height:800,bitsPerComponent:8,bytesPerRow:3200,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { throw FieldError.media }
        c.translateBy(x:0,y:800)
        c.scaleBy(x:1,y:-1)
        func color(_ rgb: Int) -> CGColor {
            CGColor(red:CGFloat(rgb>>16)/255,green:CGFloat(rgb>>8&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
        }
        func slab(_ x: CGFloat,_ y: CGFloat,_ w: CGFloat,_ h: CGFloat,_ palette: [Int],vertical: Bool = false) {
            c.saveGState()
            c.clip(to:CGRect(x:x,y:y,width:w,height:h))
            let gradient = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:palette.map(color) as CFArray,locations:nil)!
            c.drawLinearGradient(gradient,start:CGPoint(x:x,y:y),end:CGPoint(x:vertical ? x : x+w,y:vertical ? y+h : y),options:[])
            c.restoreGState()
        }
        func line(_ pts: [CGPoint], _ width: CGFloat,_ rgb: Int) {
            c.setLineWidth(width)
            c.setStrokeColor(color(rgb))
            c.addLines(between:pts)
            c.strokePath()
        }
        if type == 1 {
            slab(0,0,800,800,[0x443225,0xa38d72,0x524338,0x35251a])
            let chrome = [0x302821,0xb1ada0,0x443b30,0x171614,0x938c82,0xfffdf2,0x938879,0x302d29]
            slab(302,0,175,800,chrome)
            for y: CGFloat in [176,409] {
                slab(255,y+7,272,116,chrome)
                slab(245,y,292,28,chrome.reversed())
                slab(245,y+108,292,22,chrome.reversed())
                slab(254,y+130,274,8,[0x261d17,0x594a37])
            }
            if !repaired {
                for (x,y) in [(481,576),(506,701),(271,344)] {
                    let p = CGPoint(x:x,y:y)
                    c.setFillColor(color(0x627881))
                    c.fillEllipse(in:CGRect(x:p.x-21,y:p.y-30,width:42,height:64))
                    c.setFillColor(color(0xf6fbff))
                    c.fillEllipse(in:CGRect(x:p.x-13,y:p.y-20,width:12,height:19))
                }
            }
        } else {
            slab(0,0,800,800,type == 2 ? [0xc1b59f,0xe5dac8,0xa89986] : [0x9da9a3,0x697671,0x45534f])
            if type != 2 {
                c.translateBy(x:-12,y:-63)
                c.rotate(by:0.16)
            }
            slab(0,398,1050,520,[0x534136,0x9e7356,0x503828])
            slab(0,400,1050,type == 2 ? 118 : 318,[0x978979,0xfffcf2,0xcabca9,0xfffaf1,0xe5dbcd,0xbbaa97,0x48362a],vertical:true)
            if type == 2 {
                slab(464,517,120,290,[0x6b5849,0xede3d4,0xfffaf1,0xb9ac99])
                if !repaired {
                    var p = CGPoint(x:151,y:0)
                    for n in 0..<52 {
                        let q = CGPoint(x:p.x + CGFloat((n*37)%41-14),y:p.y+7.7)
                        line([p,q],CGFloat(n%4+2),0x584438)
                        if n == 31 { line([q,CGPoint(x:522,y:140),CGPoint(x:536,y:56)],3,0x645445) }
                        p = q
                    }
                }
            } else if !repaired {
                // A broken paint edge reveals the darker wood beneath the primer.
                func chip(_ x: CGFloat, _ y: CGFloat, scale: CGFloat) {
                    let outline = [(0,18),(27,11),(29,0),(43,9),(64,5),(80,10),(104,3),
                                   (112,21),(137,27),(128,36),(139,55),(99,51),(86,63),
                                   (76,51),(40,56),(34,41),(17,42)]
                    let points = outline.map { point in
                        CGPoint(x:x+CGFloat(point.0)*scale,y:y+CGFloat(point.1)*scale)
                    }
                    c.addLines(between:points)
                    c.closePath()
                    c.setFillColor(color(0x926746))
                    c.setStrokeColor(color(0xfffbed))
                    c.setLineWidth(6)
                    c.drawPath(using:.fillStroke)
                    line(Array(points.prefix(9)),4,0x68482e)
                    line([points[15],points[10]],3,0xb9916d)
                }
                chip(244,445,scale:0.72)
                chip(342,431,scale:1.26)
                chip(515,457,scale:0.85)
                chip(410,524,scale:0.32)
                chip(645,471,scale:0.19)
            }
        }
        guard let bytes = c.data?.assumingMemoryBound(to:UInt8.self) else { throw FieldError.media }
        var seed: UInt32 = 47
        for i in 0..<640000 {
            seed = seed &* 1664525 &+ 1013904223
            let noise = Int(seed >> 28)-8
            for k in 0..<3 { bytes[i*4+k] = UInt8(clamping:Int(bytes[i*4+k])+noise) }
        }
        guard let result = c.makeImage() else { throw FieldError.media }
        return try Media.jpeg(result)
    }
}

extension Journal {
    func addSample() throws {
        var sample = Job(name:"Oakridge Unit 4B",client:"Oakridge Homes",address:"42 Oakridge Lane",sample:true,visit:2)
        let start = ISO8601DateFormatter().date(from:"2026-12-18T14:08:23Z")!
        let end = ISO8601DateFormatter().date(from:"2026-12-30T16:32:10Z")!
        func asset(_ name: String) throws -> Data {
            guard let file = Bundle.main.url(forResource:name,withExtension:"jpg") else { throw FieldError.media }
            return try Data(contentsOf:file)
        }
        var before = [try asset("Outlet")], after = [try asset("Repair")]
        for i in 1...3 {
            before.append(try Demonstration.detail(i,repaired:false))
            after.append(try Demonstration.detail(i,repaired:true))
        }
        for n in 1...18 {
            let t = n <= 6 ? 0 : n <= 11 ? 1 : n <= 15 ? 2 : 3
            let original = Photo(time:start.addingTimeInterval(Double(n-4)*92))
            let repaired = Photo(time:end.addingTimeInterval(Double(n-4)*72))
            let title = ["@outlet","@sink","@crack","@chip"][t]
            let note = ["@outletNote","@sinkNote","@crackNote","@chipNote"][t]
            var item = Issue(number:n,title:title,room:sample.rooms[min(2,t)],trade:sample.trades[t],draft:false,
                             first:Round(visit:1,time:original.time,note:note,photos:[original]))
            try disk.put(before[t],job:sample.id,photo:original)
            if n == 4 {
                item.pending = Round(visit:2,time:end,photos:[repaired])
                try disk.put(after[t],job:sample.id,photo:repaired)
            } else if n != 15 {
                let failed = [11,18].contains(n)
                item.history.append(Round(visit:2,time:repaired.time,state:failed ? .reopened : .verified,
                                          note:failed ? note : "@verified",photos:[repaired]))
                try disk.put(failed ? before[t] : after[t],job:sample.id,photo:repaired)
            }
            sample.items.append(item)
        }
        try change { try $0.add(sample,pro:false) }
    }
}
