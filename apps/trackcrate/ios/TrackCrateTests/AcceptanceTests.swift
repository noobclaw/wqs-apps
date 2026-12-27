import AVFoundation
import CryptoKit
import Darwin
import StoreKit
import StoreKitTest
import UIKit
import XCTest
@testable import TrackCrate

final class AcceptanceTests:XCTestCase {
    private let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at:root) }
    private func fixture(_ i:Int=0)throws->URL {
        try XCTUnwrap(Bundle.main.url(forResource:"sample\(i)",withExtension:"mp4"))
    }
    func testMP3DecodedSignalQuality() throws {try MP3Quality.check(root)}
    func testTC_MTR_01_ContainerAndFrameSizes() {
        func track(_ seconds:Double)->Track {
            Track(index:0,codec:"AAC",rate:48000,channels:2,seconds:seconds,bits:96000)
        }
        XCTAssertEqual(Format().estimate(track(10)),124180,accuracy:0.01)
        XCTAssertEqual(Format(kind:.mp3).estimate(track(10)),240799,accuracy:0.01)
        XCTAssertEqual(Format(kind:.wav).estimate(track(10)),1920044,accuracy:0.01)
        XCTAssertEqual(Format().estimate(track(3600)),43877304,accuracy:0.01)
        XCTAssertEqual(Format(kind:.mp3).estimate(track(3600)),86400607,accuracy:0.01)
        XCTAssertEqual(Format(kind:.wav).estimate(track(3600)),691200044,accuracy:0.01)
    }
    func testTC_EXT_01_PAS_01_MTR_01()throws {
        let source=try fixture()
        let digest=try SHA256.hash(data:Data(contentsOf:source))
        let tracks=try Engine.inspect(source)
        XCTAssertEqual(tracks.count,2)
        XCTAssertGreaterThan(Engine.preview(source,0).max() ?? 0,0.01)
        XCTAssertEqual(tracks.map(\.rate),[48000,44100])
        XCTAssertEqual(tracks.map(\.channels),[2,1])
        let formats=[Format(),Format(kind:.wav),Format(direct:false)]+[128,192,320].map{Format(kind:.mp3,kbps:$0)}
        for (i,fmt) in formats.enumerated() {
            let dest=root.appendingPathComponent("\(i)."+fmt.kind.rawValue)
            let report=try Engine.extract(source,dest,0,fmt)
            XCTAssertEqual(report.passthrough,i==0)
            XCTAssertEqual(report.seconds,tracks[0].seconds,accuracy:0.5)
            XCTAssertGreaterThan(report.rms,0.01)
            XCTAssertGreaterThan(report.peaks.max() ?? 0,0.01)
            if fmt.kind != .m4a || fmt.direct {
                XCTAssertEqual(Double(report.bytes)/fmt.estimate(tracks[0]),1,accuracy:0.10)
            }
            let audio=try AVAudioFile(forReading:dest)
            XCTAssertEqual(Double(audio.length)/audio.processingFormat.sampleRate,tracks[0].seconds,accuracy:0.5)
        }
        let second=root.appendingPathComponent("second.m4a")
        XCTAssertTrue(try Engine.extract(source,second,1,Format()).passthrough)
        XCTAssertEqual(try AVAudioFile(forReading:second).fileFormat.sampleRate,44100)
        XCTAssertEqual(try SHA256.hash(data:Data(contentsOf:source)),digest)
    }
    func testTC_EXT_01_RejectsSilentAndDamagedOutput()throws {
        let url=root.appendingPathComponent("silence.wav")
        let header=try Engine.waveHeader(count:88200,rate:44100,channels:1)
        XCTAssertEqual(header.count,44)
        try (header+Data(count:88200)).write(to:url)
        XCTAssertThrowsError(try Engine.check(url,.wav,false,1))
        try Data(count:44).write(to:url)
        XCTAssertThrowsError(try Engine.check(url,.m4a,false,1))
        XCTAssertThrowsError(try Engine.check(url,.mp3,false,1))
    }
    func testQuietAudioAndDurationTolerance()throws {
        let url=root.appendingPathComponent("quiet.wav")
        var wave=try Engine.waveHeader(count:88200,rate:44100,channels:1)
        for i in 0..<44100 {wave.le(Int16(i%2==0 ? 32 : -32))}
        try wave.write(to:url)
        XCTAssertEqual(try Engine.check(url,.wav,false,1.9).rms,32.0/32768,accuracy:0.000001)
        XCTAssertThrowsError(try Engine.check(url,.wav,false,2.1))
        XCTAssertEqual([32000,44100,48000,22050,96000].map(Engine.encodingRate),[32000,44100,48000,44100,44100])
    }

    func testDirectCopySkipsMarkersAndRequiresFormat()throws {
        func buffer(_ count:Int,_ pts:CMTime)throws->CMSampleBuffer {
            var result:CMSampleBuffer?
            var timing=CMSampleTimingInfo(duration:CMTime(value:1,timescale:44100),presentationTimeStamp:pts,decodeTimeStamp:.invalid)
            XCTAssertEqual(CMSampleBufferCreateReady(allocator:kCFAllocatorDefault,dataBuffer:nil,formatDescription:nil,
                sampleCount:count,sampleTimingEntryCount:count,sampleTimingArray:&timing,sampleSizeEntryCount:0,
                sampleSizeArray:nil,sampleBufferOut:&result),noErr)
            return try XCTUnwrap(result)
        }
        let real=try buffer(1,.zero)
        let inputs=try [buffer(0,.zero),buffer(1,.invalid),real,buffer(0,.invalid),real]
        XCTAssertEqual(inputs.filter(Engine.validSample).count,2)
        XCTAssertThrowsError(try Engine.formatHint(real,nil)) {guard case Failure.invalid=$0 else {return XCTFail()}}
        let format=try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate:44100,channels:2))
        let fallback=try Engine.formatHint(real,format.formatDescription)
        XCTAssertEqual(CMAudioFormatDescriptionGetStreamBasicDescription(fallback)?.pointee.mChannelsPerFrame,2)
    }

    func testThreeDemosLeaveThreeFreeExtractions()throws {
        var rows=[Item]()
        for i in 0..<3 {
            let url=root.appendingPathComponent("sample\(i).mp4")
            try FileManager.default.copyItem(at:fixture(i),to:url)
            rows.append(Item.read(url,url.lastPathComponent,isSample:true))
        }
        var b=Batch(items:rows)
        XCTAssertTrue(try b.run(root,pro:false))
        b=try Batch.load(root)
        XCTAssertEqual(b.items.compactMap(\.report).count,3)
        XCTAssertEqual(b.used,0)
        XCTAssertEqual(b.left,3)
        rows[0].isSample=false
        var mixed=Batch(items:rows,used:3)
        XCTAssertFalse(try mixed.run(root,pro:false))
        XCTAssertNil(mixed.items[0].report)
        XCTAssertEqual(mixed.items.compactMap(\.report).count,2)
        XCTAssertEqual(mixed.used,3)
    }

    func testPhotoMoveBackupAndCleanup()throws {
        let fm=FileManager.default
        let audio=root.appendingPathComponent("Audio")
        try MediaFiles.prepare(audio)
        let excluded=try audio.resourceValues(forKeys:[.isExcludedFromBackupKey]).isExcludedFromBackup
        #if targetEnvironment(simulator)
        // On macOS the resource query may depend on the host backup service.
        // Verify the written flag directly when the simulator shares that behavior.
        if excluded != true {
            let key="com.apple.metadata:com_apple_backup_excludeItem"
            var bytes=[UInt8](repeating:0,count:256)
            let n=getxattr(audio.path,key,&bytes,256,0,0)
            XCTAssertGreaterThan(n,0)
            if n>0 {
                let owner=try PropertyListSerialization.propertyList(from:Data(bytes.prefix(n)),format:nil)
                XCTAssertEqual(owner as? String,"com.apple.backupd")
            }
        }
        #else
        XCTAssertEqual(excluded,true)
        #endif
        let temporary=root.appendingPathComponent("temporary")
        try fm.copyItem(at:fixture(),to:temporary)
        let inode=try fm.attributesOfItem(atPath:temporary.path)[.systemFileNumber] as? NSNumber
        XCTAssertNotNil(inode)
        let row=try MediaFiles.ingest(temporary,name:"Trip",temporary:true,root:audio)
        XCTAssertEqual(row.name,"Trip")
        XCTAssertEqual(row.input(audio).pathExtension,"mp4")
        XCTAssertEqual(try fm.attributesOfItem(atPath:row.input(audio).path)[.systemFileNumber] as? NSNumber,inode)
        XCTAssertFalse(fm.fileExists(atPath:temporary.path))
        try Data([1,2,3]).write(to:temporary)
        XCTAssertThrowsError(try MediaFiles.ingest(temporary,name:"broken",temporary:true,root:audio))
        XCTAssertFalse(fm.fileExists(atPath:temporary.path))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath:audio.path),[row.source])
    }

    func testTC_BAT_01_IAP_01() throws {
        var batch=Batch(format:Format(kind:.mp3),prefix:"clip")
        for i in 0..<12 {
            let dst=root.appendingPathComponent("\(i).mp4")
            try FileManager.default.copyItem(at:fixture(i%3),to:dst)
            batch.items.append(Item.read(dst,dst.lastPathComponent))
        }
        let bad=batch.items[3].input(root)
        try Data([0]).write(to:bad)
        XCTAssertFalse(try batch.run(root,pro:false))
        XCTAssertEqual(batch.used,3)
        XCTAssertNil(batch.items[3].report)
        try batch.run(root,pro:true)
        batch=try Batch.load(root)
        XCTAssertEqual(batch.items.compactMap(\.report).count,11)
        XCTAssertTrue(batch.items[3].failed)
        try Data(contentsOf:fixture()).write(to:bad)
        var retry=[Int]()
        try batch.run(root,pro:true,retry:true,update:{_,i in retry.append(i)})
        XCTAssertEqual(retry,[3])
        let files=try batch.exports(root)
        XCTAssertEqual(files.count,12)
        XCTAssertEqual(files.first?.lastPathComponent,"clip-001.mp3")
        XCTAssertEqual(files.last?.lastPathComponent,"clip-012.mp3")
        let oldFolder=files[0].deletingLastPathComponent()
        let latest=try batch.exports(root)
        XCTAssertFalse(FileManager.default.fileExists(atPath:oldFolder.path))
        XCTAssertEqual(latest.count,12)
        let zip=try Archive.zip(latest)
        XCTAssertTrue(try Data(contentsOf:zip).starts(with:[80,75,3,4]))
    }
    @MainActor func testTC_IAP_01_StoreKit() async throws {
        let session=try SKTestSession(configurationFileNamed:"TrackCrate")
        session.resetToDefaultState()
        session.disableDialogs=true
        session.clearTransactions()
        defer {session.clearTransactions();session.resetToDefaultState()}
        let store=Store()
        await store.start()
        XCTAssertEqual(store.product?.id,productID)
        session.askToBuyEnabled=true
        await store.purchase(restore:false)
        XCTAssertFalse(store.pro)
        XCTAssertEqual(store.message,"pending")
        session.askToBuyEnabled=false
        session.clearTransactions()
        await store.purchase(restore:false)
        XCTAssertTrue(store.pro)
        XCTAssertNil(store.message)
        let restored=Store()
        await restored.purchase(restore:true)
        XCTAssertTrue(restored.pro)
        XCTAssertEqual(restored.message,"saved")
        XCTAssertFalse(restored.busy)
    }
    @MainActor func testTC_SHR_01_L10N_01_ISO_01() throws {
        let image=try XCTUnwrap(Bundle.main.url(forResource: "jack_hero", withExtension: "png").flatMap { UIImage(contentsOfFile: $0.path) })
        XCTAssertGreaterThan(image.size.width,0)
        XCTAssertGreaterThan(image.size.height,0)
        XCTAssertNotNil(UIFont(name:"PlusJakartaSans-SemiBold",size:24))
        XCTAssertTrue(Studio().hideFilenames)
        let b=Batch(items:[Item.read(try fixture(),"private.mp4")])
        let payload=Payload(b,preview:[0.3,0.8,0.5])
        let data=try XCTUnwrap(payload.card("Space saved").pngData())
        let cg=try XCTUnwrap(UIImage(data:data)?.cgImage)
        XCTAssertEqual(cg.width,1080)
        XCTAssertEqual(cg.height,1350)
        XCTAssertGreaterThan(data.count,10000)
        XCTAssertNotEqual(data,payload.card("Space saved",hideFilenames:false).pngData())
        XCTAssertEqual(Bundle.main.bundleIdentifier,"com.qunsheng.trackcrate")
        XCTAssertEqual(privacyURL.absoluteString,"https://bigpump.cc/privacy/")
        XCTAssertEqual(Set(languages),Set(languageNames.keys))
        XCTAssertEqual(languages.compactMap {languageNames[$0]},["English","繁體中文","简体中文","日本語","한국어","Deutsch","Français","Español","Português (Brasil)","Italiano"])
        for code in languages {XCTAssertNotNil(Bundle.main.path(forResource:code,ofType:"lproj"))}
    }
    func testTC_REV_01() {
        func eligible(_ elapsed:Double=300,_ since:Double=2592000,_ error:Bool=false,_ busy:Bool=false,_ paywall:Bool=false)->Bool {
            Batch.shouldReview(elapsed:elapsed,since:since,error:error,busy:busy,paywall:paywall)
        }
        XCTAssertTrue(eligible())
        XCTAssertFalse(eligible(299))
        XCTAssertFalse(eligible(300,2591999))
        XCTAssertFalse(eligible(300,2592000,true))
        XCTAssertFalse(eligible(300,2592000,false,true))
        XCTAssertFalse(eligible(300,2592000,false,false,true))
    }
}
