import XCTest
import UIKit
import CryptoKit
import AVFoundation
import Speech
import StoreKitTest
@testable import TurnIndex

final class ContractTests:XCTestCase {
    private func recording(frames:Int = 16000) -> Project {
        Project(id:"test",title:"memo",audio:"test.wav",sample:false,rate:16000,frames:frames,
                speakers:[Speaker(id:0,name:"Speaker 1",color:0)])
    }

    func testTwoSpeakersAcrossCheckpointsAndShortPause() throws {
        func tone(_ hz:Double) -> [Float] {
            (0..<9600).map { Float(0.004*sin(2*Double.pi*hz*Double($0)/16000)) }
        }
        let low = tone(130), pause = [Float](repeating:0,count:8000)
        let pcm = low+pause+tone(260)+pause+low
        var whole = recording(frames:pcm.count)
        var resumed = whole
        whole.consume(pcm)
        XCTAssertEqual(whole.speakers.count,2)
        XCTAssertEqual(whole.turns.map(\.speaker),[0,1,0])
        for i in stride(from:0,to:pcm.count,by:3200) {
            resumed.consume(Array(pcm[i..<min(i+3200,pcm.count)]))
            resumed = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(resumed))
        }
        XCTAssertEqual(resumed,whole)

        let single = low+Array(pause.prefix(4000))+low
        var one = recording(frames:single.count)
        one.consume(single)
        XCTAssertEqual(one.turns.count,1)
        XCTAssertEqual(one.speakers.count,1)
    }

    func testShortVoiceWindowHasNoValidLag() {
        // At 6 kHz the minimum lag is 13, but 16 samples allow at most 10.
        let samples = [Float](repeating:0.2,count:16)
        XCTAssertEqual(Voice.measure(samples[...],rate:6000),Voice())
    }

    func testSpeechStatusLocaleAndSlices() {
        XCTAssertEqual(LocalAudio.status(.denied,available:true).notice,"speech_denied")
        XCTAssertEqual(LocalAudio.status(.restricted,available:false).notice,"speech_restricted")
        XCTAssertEqual(LocalAudio.status(.authorized,available:false).notice,"speech_offline")
        XCTAssertEqual(LocalAudio.status(.authorized,available:true),.authorized)
        let jp = Locale(identifier:"ja_JP")
        XCTAssertEqual(LocalAudio.locale("ja",supported:[jp]),jp)
        XCTAssertEqual(LocalAudio.locale("ja",supported:[]),.current)
        let source = (0..<9000).map { Float($0) }
        var sizes = [Int](), samples = [Float]()
        LocalAudio.slices(source) { slice in
            XCTAssertEqual(slice.format.sampleRate,16000)
            XCTAssertEqual(slice.format.channelCount,1)
            sizes.append(Int(slice.frameLength))
            samples.append(contentsOf:UnsafeBufferPointer(start:slice.floatChannelData![0],count:Int(slice.frameLength)))
        }
        XCTAssertEqual(sizes,[4096,4096,808])
        XCTAssertEqual(samples,source)
    }

    func testQuietWordsExtendWithoutCrossingTurnBoundaries() {
        var p = recording()
        p.consume([Float](repeating:0,count:p.frames))
        p.addWord("one",at:120,length:190)
        p.addWord("two",at:340,length:180)
        p.addWord("three",at:570,length:180)
        XCTAssertEqual(p.turns,[Turn(startMs:120,endMs:750,speaker:0,text:"one two three")])
        var active = p
        active.active = 900
        active.addWord("four",at:780,length:300)
        XCTAssertEqual(active.turns[0].endMs,900)
        var following = p
        following.turns.append(Turn(startMs:910,endMs:990,speaker:0))
        following.addWord("four",at:780,length:300)
        XCTAssertEqual(following.turns[0].endMs,910)
        p.addWord("four",at:780,length:300)
        XCTAssertEqual(p.turns[0].endMs,p.duration)
    }

    func testAnonymizerPreservesNumbersAndOriginalText() {
        var p = recording()
        let original = "Speaker 1 has 10 minutes for MEMO"
        p.addWord(original,at:0,length:500)
        XCTAssertEqual(p.quote(true),"Speaker A has 10 minutes for …")
        XCTAssertEqual(p.quote(false),original)
    }

    func testDeleteRetainsQuotaExactlyOnce() throws {
        let item = recording()
        var library = Library(projects:[item])
        library.delete(item.id)
        library.delete(item.id)
        let saved = try JSONDecoder().decode(Library.self,from:JSONEncoder().encode(library))
        XCTAssertTrue(saved.projects.isEmpty)
        XCTAssertEqual(saved.used,item.duration)
        XCTAssertTrue(saved.permits(1_199_000,pro:false))
        XCTAssertFalse(saved.permits(1_199_001,pro:false))
    }

    func testCorruptJournalIsQuarantinedAndWritable() throws {
        let journal = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let backup = journal.appendingPathExtension("bak")
        defer {
            try? FileManager.default.removeItem(at:journal)
            try? FileManager.default.removeItem(at:backup)
        }
        let damaged = Data("{invalid".utf8)
        try damaged.write(to:journal)
        let fresh = Library(projects:[recording()])
        var recovered = try Library.recover(journal,fresh:fresh)
        XCTAssertEqual(recovered,fresh)
        XCTAssertEqual(try Data(contentsOf:backup),damaged)
        recovered.anonymize = false
        try recovered.save(journal)
        XCTAssertEqual(try Library.read(journal),recovered)
    }

    func testShortPacketsAccumulateAndStereoMixIsLinear() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate:16000,channels:2))
        let scratch = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat:format,frameCapacity:8))
        var samples = [Float](repeating:0,count:5)
        var requests = [AVAudioFrameCount]()
        let filled = try samples.withUnsafeMutableBufferPointer { destination in
            try LocalAudio.readMono(into:destination,scratch:scratch) { packet,request in
                requests.append(request)
                packet.frameLength = min(2,request)
                let channels = try XCTUnwrap(packet.floatChannelData)
                for i in 0..<Int(packet.frameLength) {
                    channels[0][i] = i == 0 ? 1 : -0.5
                    channels[1][i] = 0.5
                }
            }
        }
        XCTAssertEqual(requests,[5,3,1])
        XCTAssertEqual(filled.frames,5)
        XCTAssertFalse(filled.eof)
        XCTAssertEqual(samples,[0.75,0,0.75,0,0.75])
        let end = try samples.withUnsafeMutableBufferPointer { destination in
            try LocalAudio.readMono(into:destination,scratch:scratch) { _,_ in
                throw NSError(domain:NSOSStatusErrorDomain,code:Int(kAudioFileEndOfFileError))
            }
        }
        XCTAssertEqual(end.frames,0)
        XCTAssertTrue(end.eof)
    }

    static func makeAAC(_ url:URL) throws {
        let writer = try AVAudioFile(forWriting:url,settings:[
            AVFormatIDKey:kAudioFormatMPEG4AAC, AVSampleRateKey:44100,
            AVNumberOfChannelsKey:2, AVEncoderBitRateKey:96000
        ])
        let b = AVAudioPCMBuffer(pcmFormat:writer.processingFormat,frameCapacity:4410)!
        b.frameLength = 4410
        for i in 0..<4410 {
            b.floatChannelData![0][i] = 0
            b.floatChannelData![1][i] = Float(0.25*sin(2*Double.pi*130*Double(i)/44100))
        }
        for _ in 0..<213 { try writer.write(from:b) }
    }
    func testCompressedAACImportAndEarlyEOF() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let url = root.appendingPathComponent("memo.m4a")
        try Self.makeAAC(url)
        let original = try Data(contentsOf:url)
        let imported = try LocalAudio.copy(url,to:root)
        let playback = root.appendingPathComponent(imported.audio)
        let stored = try Data(contentsOf:playback)
        XCTAssertTrue(stored == original && imported.rate == 16000 && imported.duration > 21000)
        let file = try AVAudioFile(forReading:root.appendingPathComponent(imported.workingAudio!))
        XCTAssertTrue(file.processingFormat.channelCount == 1 && file.length == imported.frames)
        let partial = try await LocalAudio.chunk(imported,url:playback,recognize:false)
        XCTAssertTrue(!partial.complete && partial.active >= 0)
        var final = try await LocalAudio.chunk(partial,url:playback,recognize:false)
        XCTAssertTrue(final.complete && final.cursor == imported.frames && final.active == -1 && final.turns.count >= 2)
        var estimate = partial
        estimate.frames += 777
        let short = try await LocalAudio.chunk(estimate,url:playback,recognize:false)
        XCTAssertTrue(short.complete && short.frames == imported.frames && short.turns == final.turns)
        final.frames += 1
        final.active = final.duration-250
        final.voicedEnd = final.duration-1
        let empty = try await LocalAudio.chunk(final,url:playback,recognize:false)
        XCTAssertTrue(empty.complete && empty.frames == imported.frames && empty.active == -1 && empty.turns.count == final.turns.count+1)
    }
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
