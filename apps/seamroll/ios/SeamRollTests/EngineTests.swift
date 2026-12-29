import XCTest
import ImageIO
import CryptoKit
import UIKit
import PDFKit
@testable import SeamRoll

final class EngineTests: XCTestCase {
    override func setUpWithError() throws {
        try Disk.prepare()
    }
    private func sample(_ name: String) -> Frame {
        Frame(id:name,width:720,height:1230,isSample:true)
    }
    private func transpose(_ a: Raster) -> Raster {
        var result = Raster(a.h,a.w)
        for y in 0..<a.h {
            for x in 0..<a.w { result.pixels[x*a.h+y] = a.pixels[y*a.w+x] }
        }
        return result
    }
    func testChromeAndCalibration() throws {
        for name in ["chat","log"] {
            for wide in [false,true] {
                let f = [sample(name+"0"),sample(name+"1")]
                let frames = wide ? f.map { Frame(id:$0.id,width:$0.height,height:$0.width,isSample:true) } : f
                func read(_ frame: Frame) throws -> Raster {
                    let a = try Disk.load(frame)
                    return wide ? transpose(a) : a
                }
                var r = Roll(frames:frames,horizontal:wide)
                try r.match(read)
                let s = r[0]
                XCTAssertEqual(s.top,120)
                XCTAssertEqual(s.bottom,90)
                XCTAssertTrue(s.auto)
                XCTAssertLessThanOrEqual(abs(s.overlap-180),2)
                let a = try read(f[0]), b = try read(f[1])
                let pixels = Raster.ghost(a,b,s,wide,true).pixels
                XCTAssertTrue(pixels.allSatisfy { $0 == 0xff000000 })
                for overlap in [1,45,95,96] {
                    var edited = s
                    edited.overlap = overlap
                    let strip = Raster.ghost(a,b,edited,wide,true)
                    XCTAssertEqual(wide ? strip.w : strip.h,96)
                }
                let initial = r.length
                for delta in [-10,-1,1,10] {
                    var edited = s
                    edited.overlap += delta
                    edited.auto = false
                    r[0] = r.bounded(0,edited)
                    XCTAssertEqual(r.length,initial-delta)
                    let restored = try JSONDecoder().decode(Roll.self,from:JSONEncoder().encode(r))
                    XCTAssertEqual(restored[0],edited)
                }
                r.strip = false
                try r.match(read)
                XCTAssertEqual(r[0].bottom+r[0].top,0)
            }
        }
    }
    func testClockTickInFixedHeader() throws {
        let a = try Disk.load(sample("chat0"))
        var b = try Disk.load(sample("chat1"))
        // Replace the last minute digit at 9:41 with a block '2'.
        let digit = [0b111,0b001,0b111,0b100,0b111]
        for y in 0..<20 {
            for x in 0..<12 {
                let ink = digit[y/4] & (4 >> (x/4)) != 0
                b.pixels[(19+y)*b.w+72+x] = ink ? 0xff000000 : 0xffffffff
            }
        }
        let seam = Matcher.find(a,b,false,true)
        XCTAssertEqual(seam.top,120)
        XCTAssertEqual(seam.bottom,90)
        XCTAssertTrue(seam.auto)
        XCTAssertLessThanOrEqual(abs(seam.overlap-180),2)
    }
    func testMixedSequence() throws {
        let frames = ["chat0","chat1","log0","chat2","chat3"].map(sample)
        var roll = Roll(frames:frames)
        try roll.match(Disk.load)
        XCTAssertEqual(roll.frames,frames)
        XCTAssertTrue(roll[0].auto && roll[3].auto)
        XCTAssertEqual(roll[1],Seam())
        XCTAssertEqual(roll[2],Seam())
    }
    func testOrderAndAmbiguousFrames() throws {
        let frames = (1...5).map { Frame(id:String($0),width:72,height:150) }
        var r = Roll(frames:frames)
        var calls = 0
        func load(_ f: Frame) -> Raster {
            calls += 1
            return Raster(72,150,0xff000000 | UInt32(f.id)!*35)
        }
        try r.match(load)
        XCTAssertEqual(r.frames.map(\.id),["1","2","3","4","5"])
        XCTAssertEqual(r.height,750)
        for i in r.indices { XCTAssertEqual(r[i],Seam()) }
        r[0] = Seam(overlap:7)
        calls = 0
        r.frames.swapAt(3,4)
        try r.match(load)
        XCTAssertEqual(calls,4)
        XCTAssertEqual(r[0].overlap,7)
        r.frames.reverse()
        r.frames.remove(at:2)
        try r.match(load)
        XCTAssertEqual(r.frames.map(\.id),["4","5","2","1"])
    }
    func testThirtyFrameStreamAndPages() throws {
        let frames = (1...30).map { Frame(id:String($0),width:720,height:1600) }
        let e = Exporter(roll:Roll(frames:frames)) { f in Raster(f.width,f.height,0xff529800 | UInt32(f.id)!) }
        let png = Disk.output("png"), pdf = Disk.output("pdf")
        defer { try? FileManager.default.removeItem(at:png); try? FileManager.default.removeItem(at:pdf) }
        try e.png(png)
        let data = try Data(contentsOf:png)
        XCTAssertEqual(Array(data.prefix(8)),[137,80,78,71,13,10,26,10])
        for key in ["IHDR","IDAT","IEND"] { XCTAssertNotNil(data.range(of:Data(key.utf8))) }
        try autoreleasepool {
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(png as CFURL,nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source,0,nil))
            XCTAssertEqual(image.width,720)
            XCTAssertEqual(image.height,48000)
            for index in [1,15,30] {
                let rect = CGRect(x:0,y:(index-1)*1600+200,width:720,height:2)
                let strip = try XCTUnwrap(image.cropping(to:rect))
                var result = Raster(720,2)
                try result.draw { $0.draw(strip,in:CGRect(x:0,y:0,width:720,height:2)) }
                XCTAssertTrue(result.pixels.allSatisfy { $0 == (0xff529800 | UInt32(index)) })
            }
        }
        try e.pdf(pdf)
        let doc = try XCTUnwrap(PDFDocument(url:pdf))
        XCTAssertEqual(doc.pageCount,e.pageCount)
        XCTAssertGreaterThan(doc.pageCount,30)
    }
    func testPrivacyAndCard() throws {
        let file = Disk.url(sample("chat0"))
        let data = try Data(contentsOf:file)
        var frame = try Disk.add(data)
        defer { try? FileManager.default.removeItem(at:Disk.url(frame)) }
        let hash = SHA256.hash(data:data)
        frame.bars = [Bar(start:0,size:0.3)]
        let e = Exporter(roll:Roll(frames:[frame]),load:Disk.load)
        let png = Disk.output("png")
        defer { try? FileManager.default.removeItem(at:png) }
        try e.png(png)
        let src = try Raster(file), output = try Raster(png)
        XCTAssertNotEqual(src.pixels.prefix(720*100),output.pixels.prefix(720*100))
        XCTAssertEqual(src.pixels.suffix(720*100),output.pixels.suffix(720*100))
        XCTAssertEqual(SHA256.hash(data:try Data(contentsOf:Disk.url(frame))),hash)
        let card = try e.card(true,"1","SeamRoll")
        XCTAssertEqual(card.size,CGSize(width:1080,height:1350))
        XCTAssertNotEqual(card.pngData(),try e.card(false,"1","SeamRoll").pngData())
    }
    func testExpiredAnnualSubscriptionDoesNotGrantPro() {
        let now = Date(timeIntervalSince1970:1700000000)
        func entitled(_ expiry: Date?, revoked: Date? = nil, id: String = Store.productID) -> Bool {
            Store.grantsPro(productID:id, revocationDate:revoked, expirationDate:expiry, now:now)
        }
        XCTAssertEqual(Store.productID,"com.qunsheng.seamroll.pro_yearly")
        XCTAssertFalse(entitled(now-1))
        XCTAssertFalse(entitled(now))
        XCTAssertTrue(entitled(now+1))
        XCTAssertTrue(entitled(nil))
        XCTAssertFalse(entitled(now+1,revoked:now))
        XCTAssertFalse(entitled(now+1,id:"unrelated"))
    }
    func testQuotaAndReviewClock() {
        let now = Date(timeIntervalSince1970:1700000000)
        var usage = Usage(first:now)
        for _ in 0..<6 { XCTAssertFalse(usage.completed(true,at:now)) }
        XCTAssertEqual(usage.exports,0)
        for _ in 0..<3 {
            XCTAssertTrue(usage.allowed(false,false))
            XCTAssertFalse(usage.completed(false,at:now))
        }
        XCTAssertFalse(usage.allowed(false,false))
        XCTAssertTrue(usage.allowed(true,false))
        XCTAssertTrue(usage.allowed(false,true))
        let day = 86400.0
        XCTAssertFalse(usage.completed(false,at:now+3*day))
        usage.seconds = 300
        XCTAssertFalse(usage.completed(false,at:now+2*day))
        XCTAssertTrue(usage.completed(false,at:now+3*day))
        XCTAssertFalse(usage.completed(false,at:now+32*day))
        XCTAssertTrue(usage.completed(false,at:now+33*day))
    }
    func testIsolationAndLanguages() throws {
        try Disk.prepare()
        let hero = try XCTUnwrap(Bundle.main.url(forResource:"hero",withExtension:"png"))
        XCTAssertNotNil(UIImage(contentsOfFile:hero.path))
        for url in [Disk.base,Disk.cache] {
            XCTAssertTrue(try url.resourceValues(forKeys:[.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        }
        for tag in languages {
            XCTAssertNotNil(Bundle.main.path(forResource:tag,ofType:"lproj"))
        }
    }
}
