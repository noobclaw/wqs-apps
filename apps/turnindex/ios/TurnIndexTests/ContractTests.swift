import XCTest
import UIKit
import CryptoKit
import AVFoundation
import StoreKitTest
@testable import TurnIndex

final class ContractTests:XCTestCase {
    private func samples() throws -> [Project] {
        let url = try XCTUnwrap(Bundle.main.url(forResource:"samples",withExtension:"json"))
        return try JSONDecoder().decode([Project].self,from:Data(contentsOf:url))
    }
    private var file:URL { URL.temporaryDirectory.appendingPathComponent("test-journal.json") }
    func testTC_TRN_01() async throws {
        for seed in try samples() {
            let url = try XCTUnwrap(Bundle.main.url(forResource:seed.id,withExtension:"wav"))
            var p = Project(id:"import",title:seed.title,audio:seed.audio,sample:false,rate:seed.rate,frames:seed.frames,speakers:seed.speakers)
            let original = p
            let reader = try AVAudioFile(forReading:url)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat:reader.processingFormat,frameCapacity:24000))
            try reader.read(into:buffer)
            let data = try XCTUnwrap(buffer.floatChannelData)
            p.consume(Array(UnsafeBufferPointer(start:data[0],count:Int(buffer.frameLength))))
            XCTAssertEqual(p.turns.count,1)
            XCTAssertGreaterThan(p.active,0)
            try Library(projects:[p]).save(file)
            let saved = try Library.read(file).projects[0]
            let resumed = try await LocalAudio.chunk(saved,url:url,recognize:false)
            let full = try await LocalAudio.chunk(original,url:url,recognize:false)
            XCTAssertEqual(resumed,full)
            XCTAssertGreaterThanOrEqual(full.turns.count,3)
            XCTAssertEqual(full.turns.map(\.startMs),seed.turns.map(\.startMs))
            XCTAssertTrue(full.turns.allSatisfy { $0.startMs<$0.endMs })
            XCTAssertTrue(zip(full.turns,full.turns.dropFirst()).allSatisfy { $0.0.endMs <= $0.1.startMs })
            XCTAssertGreaterThan(try AVAudioPlayer(contentsOf:url).duration,3)
        }
    }
    func testTC_SPK_01() throws {
        var p = try samples()[0]
        p.speakers[0].name = "Speaker 1"
        p.speakers[0].name = "Dr. Sarah Lin"
        try Library(projects:[p]).save(file)
        var restored = try Library.read(file).projects[0]
        XCTAssertEqual(restored.transcript().components(separatedBy:"Dr. Sarah Lin").count,3)
        restored.merge(2,into:1)
        XCTAssertEqual(restored.speakers.count,2)
        XCTAssertEqual(restored.turns.filter { $0.speaker==1 }.count,2)
        XCTAssertEqual(restored.percentages().reduce(0,+),100)
    }
    func testTC_GLS_01() throws {
        var lib = Library(projects:try samples())
        let url = try XCTUnwrap(Bundle.main.url(forResource:"sample2",withExtension:"wav"))
        let sha = SHA256.hash(data:try Data(contentsOf:url))
        let original = lib.projects
        lib.rules = [Rule(wrong:"kubernets",right:"Kubernetes")]
        lib.apply("sample0")
        XCTAssertEqual(original,lib.projects)
        lib.apply(nil)
        XCTAssertTrue(lib.projects[2].transcript().contains("Kubernetes"))
        try lib.save(file)
        lib = try Library.read(file)
        lib.restore()
        XCTAssertEqual(lib.projects.map(\.turns),original.map(\.turns))
        XCTAssertEqual(sha,SHA256.hash(data:try Data(contentsOf:url)))
    }
    // Read stored ZIP local headers independently. CI also uses Python's ZIP and XML readers.
    private func extract(_ data:Data) -> [String:Data] {
        func number(_ i:Int) -> Int { Int(data[i])+Int(data[i+1])*256 }
        var files = [String:Data](), i = 0
        while i+30<data.count && number(i)==0x4b50 && number(i+2)==0x0403 {
            XCTAssertEqual(number(i+8),0)
            let size = number(i+18)+65536*number(i+20)
            let offset = i+30+number(i+26)
            let name = String(decoding:data[i+30..<offset],as:UTF8.self)
            let start = offset+number(i+28)
            i = start+size
            files[name] = data.subdata(in:start..<i)
        }
        return files
    }
    func testTC_EXP_01() throws {
        let projects = try samples()
        let backup = extract(try Export.backup(projects,rules:[]))
        for p in projects {
            XCTAssertEqual(backup[p.id+".txt"],Data(p.transcript().utf8))
            XCTAssertEqual(try JSONDecoder().decode(Project.self,from:XCTUnwrap(backup[p.id+".json"])),p)
            XCTAssertTrue(p.transcript(markdown:true).contains("**[00:00]"))
            let word = extract(Export.docx(p))
            XCTAssertNotNil(word["[Content_Types].xml"])
            XCTAssertNotNil(word["_rels/.rels"])
            let xml = String(decoding:try XCTUnwrap(word["word/document.xml"]),as:UTF8.self)
            XCTAssertTrue(xml.contains(p.speakers[0].name) && xml.contains(p.turns[0].text))
        }
    }
    func testTC_IAP_01_REV_01() throws {
        var lib = Library(projects:try samples())
        XCTAssertEqual(lib.used,0)
        lib.projects[0].sample = false
        XCTAssertTrue(lib.permits(1196000,pro:false))
        XCTAssertFalse(lib.permits(1196001,pro:false))
        XCTAssertTrue(lib.permits(1196001,pro:true))
        XCTAssertFalse(lib.review(lib.first+299,completed:true,blocked:false))
        XCTAssertFalse(lib.review(lib.first+300,completed:false,blocked:false))
        XCTAssertFalse(lib.review(lib.first+300,completed:true,blocked:true))
        XCTAssertTrue(lib.review(lib.first+300,completed:true,blocked:false))
        lib.last = lib.first+300
        XCTAssertFalse(lib.review(lib.last+1000,completed:true,blocked:false))
        XCTAssertTrue(lib.review(lib.last+30*86400,completed:true,blocked:false))
    }
    @MainActor func testTC_SHR_01_L10N_01_ISO_01() throws {
        let hero = try XCTUnwrap(heroImage())
        XCTAssertGreaterThan(hero.size.width,0)
        XCTAssertGreaterThan(hero.size.height,0)
        XCTAssertNotNil(UIFont(name:"SpaceGrotesk-SemiBold",size:24))
        XCTAssertEqual(Bundle.main.bundleIdentifier,"com.qunsheng.turnindex")
        for lang in languages { XCTAssertNotNil(Bundle.main.path(forResource:lang,ofType:"lproj")) }
        let lib = Library(projects:try samples())
        XCTAssertTrue(lib.anonymize)
        var p = lib.projects[0]
        p.turns[1].text = "Maya Chen mentioned Q4 Product Review"
        XCTAssertEqual(p.quote(true),"Speaker A mentioned …")
        let card = QuoteCard(p:p,anonymous:true)
        let png = try XCTUnwrap(card.render()?.pngData())
        let image = try XCTUnwrap(UIImage(data:png)?.cgImage)
        XCTAssertEqual(image.width,1080)
        XCTAssertEqual(image.height,1350)
        XCTAssertGreaterThan(png.count,12000)
    }
    @MainActor func testTC_IAP_02() async throws {
        let session = try SKTestSession(configurationFileNamed:"TurnIndex")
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
        XCTAssertEqual(store.message,"pending")
        session.askToBuyEnabled = false
        session.clearTransactions()
        await store.purchase(restore:false)
        XCTAssertTrue(store.pro)
        let restored = Store()
        await restored.purchase(restore:true)
        XCTAssertTrue(restored.pro)
    }
}
