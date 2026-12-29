import Foundation
import CoreGraphics
import CryptoKit

func check(_ condition: Bool) { precondition(condition) }
let now = Date(timeIntervalSince1970:1700000000)
var usage = Usage(first:now)
for _ in 0..<3 {
    check(usage.allowed(false,false))
    _ = usage.completed(false,at:now)
}
for offset in [-1.0,0.0,1.0] {
    let pro = Store.grantsPro(productID:Store.productID,revocationDate:nil,expirationDate:now+offset,now:now)
    check(usage.allowed(false,pro) == (offset > 0))
    check(usage.allowed(true,pro))
    _ = usage.completed(true,at:now)
    check(usage.exports == 3)
}
print("Annual entitlement expiry, fourth export and demo exemption verified")
let dir = URL(fileURLWithPath:".build")
for name in ["chat","log","wide"] {
    func load(_ frame: Frame) throws -> Raster { try Raster(URL(fileURLWithPath:"shared/"+frame.id+".png")) }
    let wide = name == "wide"
    var roll = Roll(frames:(0..<(wide ? 3 : 4)).map { Frame(id:name+String($0),width:wide ? 1230 : 720,height:wide ? 720 : 1230,isSample:true) },horizontal:wide)
    try roll.match(load)
    for i in roll.indices {
        let s = roll[i]
        check(s.auto && abs(s.overlap-180)<=2 && s.top+s.bottom+s.overlap == 390)
        let a = try load(roll.frames[i])
        var b = try load(roll.frames[i+1])
        let ghost = Raster.ghost(a,b,s,wide,true)
        check(ghost.pixels.allSatisfy { $0 == 0xff000000 })
        for overlap in [1,45,95,96] {
            var edited = s
            edited.overlap = overlap
            let strip = Raster.ghost(a,b,edited,wide,true)
            check((wide ? strip.w : strip.h) == 96)
            if overlap == 1 {
                check(strip.axis(46,110,wide) == a.axis(1230-s.bottom-2,360,wide))
                check(strip.axis(48,110,wide) == b.axis(s.top+1,360,wide))
            }
        }
        if !wide {
            // A changed minute digit must not truncate the fixed header.
            let digit = [0b111,0b001,0b111,0b100,0b111]
            for y in 0..<20 {
                for x in 0..<12 {
                    let ink = digit[y/4] & (4 >> (x/4)) != 0
                    b.pixels[(19+y)*b.w+72+x] = ink ? 0xff000000 : 0xffffffff
                }
            }
            check(Matcher.find(a,b,false,true) == s)
        }
    }
    let url = dir.appendingPathComponent(name+".png")
    try Exporter(roll:roll,load:load).png(url)
    let result = try Raster(url)
    check(result.w == roll.width && result.h == roll.height)
    for part in roll.layout {
        let source = try load(part.frame)
        for i in 0..<part.length {
            check(source.axis(i+part.start,303,wide) == result.axis(i+part.position,303,wide))
        }
    }
    print(name,roll.width,roll.height,"OK")
}
print("Status bar clock changes and short loupe strips verified")
let stress = Roll(frames:(1...30).map { Frame(id:String($0),width:1080,height:2400) })
let engine = Exporter(roll:stress) { frame in
    var tile = Raster(frame.width,frame.height,0xff894000 | UInt32(frame.id)!)
    tile.mosaic([Bar()])
    return tile
}
try engine.png(dir.appendingPathComponent("stress.png"))
print("30-frame stream complete")
// Exercise the same A4 page compositor using the host PDF context.
var box = CGRect(x:0,y:0,width:595,height:842)
let pdf = dir.appendingPathComponent("stress.pdf")
let context = CGContext(pdf as CFURL,mediaBox:&box,nil)!
for i in 0..<engine.pageCount {
    try autoreleasepool {
        let page = try engine.pageImage(i)
        context.beginPDFPage(nil)
        context.draw(page,in:box)
        context.endPDFPage()
    }
}
context.closePDF()
let doc = CGPDFDocument(pdf as CFURL)!
check(doc.numberOfPages == engine.pageCount && doc.numberOfPages > 30)
for i in [1,doc.numberOfPages/2,doc.numberOfPages] {
    let page = doc.page(at:i)!
    var rendered = Raster(595,842)
    try rendered.draw { $0.drawPDFPage(page) }
    check(rendered.pixels[595*2+50] != 0xffffffff)
}
print(doc.numberOfPages,"A4 pages read back")
let source = dir.appendingPathComponent("chat.png")
let hash = SHA256.hash(data:try Data(contentsOf:source))
let f = Frame(id:"local",width:720,height:3750,bars:[Bar(start:0,size:0.1)])
let masked = dir.appendingPathComponent("masked.png")
try Exporter(roll:Roll(frames:[f])) { _ in try Raster(source) }.png(masked)
let before = try Raster(source), after = try Raster(masked)
check(before.pixels.prefix(720*100) != after.pixels.prefix(720*100))
check(before.pixels.suffix(720*100) == after.pixels.suffix(720*100))
let digest = SHA256.hash(data:try Data(contentsOf:source))
check(hash == digest)
print("Original SHA-256 and redaction boundaries verified")
for name in ["chat","log"] {
    var inputs = [Raster]()
    for i in 0..<2 {
        let image = try Raster(URL(fileURLWithPath:"shared/\(name)\(i).png"))
        var rotated = Raster(image.h,image.w)
        for y in 0..<image.h {
            for x in 0..<image.w { rotated.pixels[x*image.h+y] = image.pixels[y*image.w+x] }
        }
        inputs.append(rotated)
    }
    let s = Matcher.find(inputs[0],inputs[1],true,true)
    check(s == Seam(top:120,bottom:90,overlap:180,auto:true))
    print(name,"horizontal benchmark",s)
}
let five = (1...5).map { Frame(id:String($0),width:720,height:1230) }
let names = ["chat0","chat1","log0","chat2","chat3"]
var mixed = Roll(frames:five)
func mixedInput(_ frame: Frame) throws -> Raster {
    try Raster(URL(fileURLWithPath:"shared/"+names[Int(frame.id)!-1]+".png"))
}
try mixed.match(mixedInput)
check(mixed.frames == five && mixed[0].auto && mixed[3].auto)
check(mixed[1] == Seam() && mixed[2] == Seam())
let old = mixed.height
mixed[0] = Seam(top:120,bottom:90,overlap:181)
let restored = try JSONDecoder().decode(Roll.self,from:JSONEncoder().encode(mixed))
check(restored.height == old-1 && restored[0].overlap == 181 && !restored[0].auto)
print("Five-frame order, manual fallback and persistence OK")
