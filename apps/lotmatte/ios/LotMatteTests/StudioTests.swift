import XCTest
import UIKit
import ImageIO
import CryptoKit
import StoreKitTest
@testable import LotMatte

final class StudioTests: XCTestCase {
    var disk: Studio!
    override func setUpWithError() throws {
        disk = try Studio(URL.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let ctx = try XCTUnwrap(CGContext(data:nil,width:120,height:100,bitsPerComponent:8,bytesPerRow:480,
                                          space:Plate.rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(gray:0,alpha:1)
        ctx.fill(CGRect(x:0,y:0,width:120,height:100))
        ctx.setFillColor(red:0.95,green:0.47,blue:0.18,alpha:1)
        ctx.fill(CGRect(x:30,y:20,width:60,height:60))
        try Plate.save(XCTUnwrap(ctx.makeImage()),to:disk.url("source.png"))
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at:disk.root) }
    func fixture() throws -> Job { try disk.add(disk.url("source.png"),name:"private.png",sample:true) }

    func testTC_PNG_01() throws {
        let dest = disk.url("out.png")
        try disk.export(fixture(),Format(),to:dest)
        let png = try Data(contentsOf:dest)
        XCTAssertEqual(Array(png[24...25]),[8,6])
        // Read the PNG provider directly. Drawing into an 8-bit context first
        // would quantize the RGB channels again at alpha 1...4.
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData,nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source,0,nil))
        XCTAssertEqual(image.alphaInfo,.last)
        XCTAssertEqual(image.bitsPerPixel,32)
        let p = try XCTUnwrap(image.dataProvider?.data) as Data
        let w = image.width, h = image.height
        func offset(_ x: Int, _ y: Int) -> Int { y*image.bytesPerRow+x*4 }
        for i in [0,offset(w-1,0),offset(0,h-1),offset(w-1,h-1)] { XCTAssertEqual(p[i+3],0) }
        let center = offset(w/2,h/2)
        XCTAssertEqual(p[center+3],255)
        let foreground = Array(p[center...center+2])
        var edgeAlphas = Set<UInt8>()
        for y in 0..<h {
            for x in 0..<w {
                let i = offset(x,y)
                guard (1...254).contains(p[i+3]) else { continue }
                edgeAlphas.insert(p[i+3])
                XCTAssertGreaterThan(Int(p[i]),180,"x=\(x), y=\(y), a=\(p[i+3])")
                XCTAssertEqual(Array(p[i...i+2]),foreground,"x=\(x), y=\(y), a=\(p[i+3])")
            }
        }
        XCTAssertTrue(edgeAlphas.isSuperset(of:[1,2,3,4]))
    }
    func testTC_PNG_02() throws {
        for ratio in 0...2 {
            for fill in [70,80,88] {
                let f = Format(ratio:ratio,fill:fill,kind:1)
                let dest = disk.url("white.png")
                try disk.export(fixture(),f,to:dest)
                let out = try Plate(Plate.read(dest))
                XCTAssertEqual(out.w * [1,5,5][ratio],out.h * [1,4,6][ratio])
                for i in [0,out.w-1,out.w*(out.h-1),out.w*out.h-1] {
                    XCTAssertEqual(Array(out.pixels[4*i...4*i+3]),[255,255,255,255])
                }
                let subject = (0..<out.w).filter { out.pixels[4*(out.h/2*out.w+$0)+2] < 160 }
                XCTAssertEqual(subject.count,min(out.w,out.h)*fill/100,accuracy:5)
                XCTAssertEqual((subject.first ?? 0)+(subject.last ?? 0),out.w-1,accuracy:1)
            }
        }
    }
    func testTC_BAT_01_DAT_01() throws {
        var state = Session()
        state.format.prefix = "custom"
        for _ in 0..<14 { state.jobs.append(try fixture()) }
        let broken = disk.url(state.jobs[2].id)
        try Data().write(to:broken)
        for i in state.jobs.indices {
            state.jobs[i] = disk.process(state.jobs[i],state.format)
            try disk.persist(state)
            XCTAssertEqual(try disk.load().jobs.filter { $0.stage != .waiting }.count,i+1)
        }
        XCTAssertEqual(state.jobs.filter { $0.stage == .ready }.count,13)
        XCTAssertEqual(state.jobs[2].stage,.failed)
        try Data(contentsOf:disk.url("source.png")).write(to:broken)
        state.jobs[2] = disk.process(state.jobs[2],state.format)
        XCTAssertTrue(state.jobs.allSatisfy { $0.stage == .ready })
        let archive = try Archive(disk.url("batch.zip"))
        for (i,job) in state.jobs.enumerated() {
            let dest = disk.url(state.format.name(i+1))
            try disk.export(job,state.format,to:dest)
            try archive.add(dest)
        }
        try archive.finish()
        let zip = try Data(contentsOf:disk.url("batch.zip"))
        var pos = 0
        func number(_ offset: Int,_ width: Int) -> Int {
            var value = 0
            for k in 0..<width { value |= Int(zip[pos+offset+k]) << (8*k) }
            return value
        }
        for i in 1...14 {
            XCTAssertEqual(number(0,4),0x04034b50)
            XCTAssertEqual(number(8,2),0)
            let name = String(format:"custom-%03d.png",i)
            let start = pos+30+number(26,2)
            let end = start+number(18,4)
            XCTAssertEqual(String(decoding:zip[(pos+30)..<start],as:UTF8.self),name)
            let extracted = zip.subdata(in:start..<end)
            XCTAssertEqual(extracted,try Data(contentsOf:disk.url(name)))
            XCTAssertNotNil(UIImage(data:extracted))
            pos = end
        }
        XCTAssertEqual(number(0,4),0x02014b50)
        XCTAssertEqual(try disk.load().format.prefix,"custom")
    }

    func testTC_REF_01() throws {
        var job = try fixture()
        let file = disk.url(job.id)
        let hash = SHA256.hash(data:try Data(contentsOf:file))
        let src = try Plate.read(file)
        func alpha(_ recipe: Recipe) throws -> [UInt8] {
            try Plate(Plate.render(src,recipe:recipe,format:nil,vision:false).0).pixels
        }
        let original = try alpha(job.recipe)
        job.recipe.strokes.append(Stroke(keep:false,radius:0.06,points:[CGPoint(x:0.5,y:0.5)]))
        let erased = try alpha(job.recipe)
        XCTAssertEqual(erased[4*6060+3],0)
        job.recipe.strokes.append(Stroke(keep:true,radius:0.04,points:[CGPoint(x:0.5,y:0.5)]))
        XCTAssertEqual(try alpha(job.recipe)[4*6060+3],255)
        job.recipe.strokes.removeLast()
        XCTAssertEqual(try alpha(job.recipe),erased)
        try disk.persist(Session(jobs:[job]))
        XCTAssertEqual(try disk.load().jobs.first?.recipe,job.recipe)
        job.recipe.strokes.removeLast()
        XCTAssertEqual(try alpha(job.recipe),original)
        XCTAssertEqual(SHA256.hash(data:try Data(contentsOf:file)),hash)
    }

    func testTC_IAP_01_REV_01() {
        var s = Session()
        for i in 1...5 {
            XCTAssertTrue(s.permits(["\(i)"],pro:false))
            s.counted.insert("\(i)")
        }
        XCTAssertTrue(s.permits(["1"],pro:false))
        XCTAssertFalse(s.permits(["6"],pro:false))
        XCTAssertTrue(s.permits(["6"],pro:true))
        XCTAssertFalse(s.review(now:s.first+300,blocked:false))
        s.batchDone = true
        XCTAssertFalse(s.review(now:s.first+299,blocked:false))
        XCTAssertFalse(s.review(now:s.first+300,blocked:true))
        XCTAssertTrue(s.review(now:s.first+300,blocked:false))
        s.last = s.first+300
        XCTAssertFalse(s.review(now:s.first+86400,blocked:false))
        XCTAssertTrue(s.review(now:s.first+300+30*86400,blocked:false))
    }

    @MainActor func testTC_IAP_02() async throws {
        let session = try SKTestSession(configurationFileNamed:"LotMatte")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions(); session.resetToDefaultState() }
        let store = Store()
        await store.start()
        XCTAssertNotNil(store.product)
        session.askToBuyEnabled = true
        await store.purchase(restore:false)
        XCTAssertFalse(store.pro)
        session.askToBuyEnabled = false
        session.clearTransactions()
        await store.purchase(restore:false)
        XCTAssertTrue(store.pro)
        let restored = Store()
        await restored.purchase(restore:true)
        XCTAssertTrue(restored.pro)
    }
    @MainActor func testTC_SHR_01_L10N_01() throws {
        let item = try fixture()
        XCTAssertTrue(Session().hide)
        let proof = try XCTUnwrap(Proof.make(disk.url(item.id),job:item,hidden:true,before:"Before",after:"After"))
        let png = try XCTUnwrap(proof.pngData())
        let read = try XCTUnwrap(UIImage(data:png)?.cgImage)
        XCTAssertEqual(read.width,1080)
        XCTAssertEqual(read.height,1350)
        XCTAssertNotNil(UIFont(name:"Sora-SemiBold",size:20))
        for lang in languages { XCTAssertNotNil(Bundle.main.path(forResource:lang,ofType:"lproj")) }
    }
}
