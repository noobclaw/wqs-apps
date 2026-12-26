import XCTest
import UIKit
import CryptoKit
import StoreKitTest
@testable import LotMatte

// ImageIO may premultiply on decode. Inspect the stored RGBA samples directly.
private struct StraightPNG {
    enum Invalid: Error { case header, chunk, stream, scanline }
    let width: Int
    let height: Int
    let pixels: [UInt8]

    init(_ png: Data) throws {
        func uint32(_ offset: Int) -> Int {
            png[offset..<(offset+4)].reduce(0) { ($0 << 8) | Int($1) }
        }
        guard png.count >= 33, png.starts(with: [137,80,78,71,13,10,26,10]),
              uint32(8) == 13, png[12..<16].elementsEqual("IHDR".utf8),
              // 8-bit RGBA, standard compression and filters, non-interlaced.
              png[24...28].elementsEqual([8,6,0,0,0]) else { throw Invalid.header }
        width = uint32(16)
        height = uint32(20)
        guard width > 0, height > 0 else { throw Invalid.header }

        var idat = Data()
        var offset = 33
        while offset + 12 <= png.count {
            let length = uint32(offset)
            let type = png[(offset+4)..<(offset+8)]
            let start = offset + 8
            guard start + length + 4 <= png.count else { throw Invalid.chunk }
            if type.elementsEqual("IEND".utf8) { break }
            if type.elementsEqual("IDAT".utf8) { idat.append(png[start..<(start+length)]) }
            offset = start + length + 4 // skip chunk CRC
        }

        // NSData's .zlib expects raw DEFLATE. Strip the two-byte zlib header
        // and four-byte Adler-32 trailer once, after joining all IDAT chunks.
        guard idat.count > 6, idat[0] & 0x0f == 8, idat[1] & 0x20 == 0,
              (Int(idat[0])*256 + Int(idat[1])) % 31 == 0 else { throw Invalid.stream }
        let deflate = idat.subdata(in: 2..<(idat.count-4))
        let rows = try (deflate as NSData).decompressed(using: .zlib) as Data
        let stride = width * 4
        guard rows.count % (stride+1) == 0, rows.count / (stride+1) == height else { throw Invalid.scanline }
        var rgba = [UInt8](repeating: 0, count: stride*height)
        for y in 0..<height {
            let row = y * (stride+1)
            let filter = rows[row]
            for x in 0..<stride {
                let i = y*stride+x
                let left = x >= 4 ? Int(rgba[i-4]) : 0
                let up = y > 0 ? Int(rgba[i-stride]) : 0
                let diagonal = x >= 4 && y > 0 ? Int(rgba[i-stride-4]) : 0
                let predictor: Int
                switch filter {
                case 0: predictor = 0
                case 1: predictor = left
                case 2: predictor = up
                case 3: predictor = (left+up)/2
                case 4:
                    let p = left + up - diagonal
                    let a = abs(p-left), b = abs(p-up), c = abs(p-diagonal)
                    predictor = a <= b && a <= c ? left : (b <= c ? up : diagonal)
                default: throw Invalid.scanline
                }
                rgba[i] = rows[row+1+x] &+ UInt8(predictor)
            }
        }
        pixels = rgba
    }
}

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

    @MainActor func testBundledMonolith() throws {
        XCTAssertNotNil(Bundle.main.url(forResource: "monolith", withExtension: "png"))
        let image = try XCTUnwrap(StudioArtwork.monolith)
        XCTAssertGreaterThan(image.size.width, 0)
        XCTAssertGreaterThan(image.size.height, 0)
    }

    func testTC_PNG_01() throws {
        let dest = disk.url("out.png")
        try disk.export(fixture(),Format(),to:dest)
        let png = try Data(contentsOf:dest)
        let image = try StraightPNG(png)
        XCTAssertEqual(png[24],8)
        XCTAssertEqual(png[25],6)
        let p = image.pixels
        let w = image.width, h = image.height
        func offset(_ x: Int, _ y: Int) -> Int { (y*w+x)*4 }
        for i in [0,offset(w-1,0),offset(0,h-1),offset(w-1,h-1)] { XCTAssertEqual(p[i+3],0) }
        let center = offset(w/2,h/2)
        XCTAssertEqual(p[center+3],255)
        let foreground: [UInt8] = [242,120,46]
        XCTAssertEqual(Array(p[center...center+2]),foreground)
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
