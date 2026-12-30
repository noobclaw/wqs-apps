import XCTest
import StoreKit
import PDFKit
import CryptoKit
import UIKit
@testable import RecheckLog

final class RecheckLogTests: XCTestCase {
    private var root: URL!
    private var disk: Storage { Storage(root:root) }
    private let en = Catalog("en")
    override func setUpWithError() throws {
        root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try FileManager.default.removeItem(at:root) }

    private func photo(_ n: Int) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = n%2 == 0 ? CGSize(width:960,height:540) : CGSize(width:540,height:960)
        return UIGraphicsImageRenderer(size:size,format:format).jpegData(withCompressionQuality:0.94) { c in
            c.cgContext.setFillColor(UIColor(hue:CGFloat(n%10)/10,saturation:0.85,brightness:0.7,alpha:1).cgColor)
            c.cgContext.fill(CGRect(origin:.zero,size:size))
        }
    }
    private func hash(_ job: Job,_ p: Photo) throws -> SHA256.Digest {
        try SHA256.hash(data:Data(contentsOf:disk.url(job.id,p)))
    }
    private func fixture(_ count: Int = 4, photos: Int = 2) throws -> Job {
        var job = Job(name:"North elevation",client:"Client private",address:"Private address")
        for i in 0..<count {
            var item = job.begin()
            item.trade = job.trades[i%4]
            item.title = "Issue \(i+1)"
            item.draft = false
            item.first.note = String(repeating:"Inspect 修復 ",count:40)
            for n in 0..<photos {
                let p = Photo()
                try disk.put(photo(n),job:job.id,photo:p)
                item.first.photos.append(p)
            }
            try job.save(item)
        }
        return job
    }
    func test_TC_CAP_01() throws {
        let j = Journal(root:root,seed:false)
        let job = Job(name:"A")
        try j.change { try $0.add(job,pro:false) }
        try j.edit(job.id) { value in
            var i = value.begin()
            i.title = "Loose screw"
            try value.save(i)
        }
        let orphan = Photo()
        try disk.put(photo(0),job:job.id,photo:orphan)
        let resumed = Journal(root:root)
        XCTAssertEqual(resumed.job?.items.first?.title,"Loose screw")
        XCTAssertEqual(resumed.job?.items.first?.draft,true)
        XCTAssertFalse(FileManager.default.fileExists(atPath:disk.url(job.id,orphan).path))
    }
    func test_TC_CAP_02() throws {
        var job = Job(name:"A")
        var i = job.begin()
        i.room = "Kitchen"
        i.trade = "Electrical"
        try job.save(i)
        var next = job.begin()
        XCTAssertEqual(next.room,"Kitchen")
        XCTAssertEqual(next.trade,"Electrical")
        next.trade = "Custom"
        try job.save(next)
        XCTAssertEqual(job.begin().trade,"Custom")
    }
    func test_TC_CAP_03() throws {
        let job = try fixture(1,photos:5)
        try disk.persist(Ledger(jobs:[job]))
        let saved = try XCTUnwrap(Journal(root:root).job)
        XCTAssertEqual(saved.photos.count,5)
        XCTAssertEqual(Set(try saved.photos.map { try hash(saved,$0) }).count,5)
        XCTAssertEqual(saved.items,job.items)
    }
    func test_TC_CAP_04() throws {
        var job = try fixture(1)
        let p = job.photos[0], digest = try hash(job,p)
        var item = job.items[0]
        item.first.photos[0].marks = Tool.allCases.map { Mark($0,CGPoint(x:-1,y:0.2),CGPoint(x:2,y:0.8)) }
        try job.save(item)
        try disk.persist(Ledger(jobs:[job]))
        let saved = try XCTUnwrap(disk.read().current)
        XCTAssertEqual(saved.photos[0].marks.count,3)
        XCTAssertEqual(saved.photos[0].marks[0].a.x,0)
        XCTAssertEqual(saved.photos[0].marks[0].b.x,1)
        XCTAssertEqual(try hash(saved,p),digest)
        let jpeg = try photo(0)
        XCTAssertEqual(try Media.original(jpeg),jpeg)
    }
    func test_TC_MEM_01() throws {
        var job = Job(name:"Tower")
        let images = try (0..<3).map(photo)
        for _ in 0..<200 {
            var item = job.begin()
            for data in images {
                let p = Photo()
                try disk.put(data,job:job.id,photo:p)
                item.first.photos.append(p)
            }
            try job.save(item)
        }
        try disk.persist(Ledger(jobs:[job]))
        let fresh = try XCTUnwrap(Journal(root:root).job)
        XCTAssertEqual(fresh.items.count,200)
        XCTAssertEqual(fresh.photos.count,600)
        XCTAssertEqual(Media.cache.totalCostLimit,24*1024*1024)
        for p in fresh.photos {
            try autoreleasepool {
                let image = try XCTUnwrap(Media.decode(disk.url(fresh.id,p)))
                XCTAssertLessThanOrEqual(max(image.width,image.height),400)
            }
        }
    }
    func test_TC_MEM_02() throws {
        let report = Report(job:try fixture(),disk:disk,paper:.letter,t:en)
        let url = report.destination
        try report.write(to:url)
        let first = try Data(contentsOf:url)
        XCTAssertThrowsError(try report.write(to:url) { temp in
            try Data("partial".utf8).write(to:temp)
            throw CocoaError(.fileWriteOutOfSpace)
        })
        XCTAssertEqual(try Data(contentsOf:url),first)
        XCTAssertNotNil(PDFDocument(url:url))
        try report.write(to:url)
        XCTAssertNotNil(PDFDocument(url:url))
    }
    func test_TC_REC_01() throws {
        var job = try fixture(1)
        let original = job.items[0].first, follow = Photo()
        try disk.put(photo(4),job:job.id,photo:follow)
        job.items[0].pending = Round(visit:2,note:"Still leaking",photos:[follow])
        try job.resolve(job.items[0].id,.reopened,recheck:true,at:Date())
        XCTAssertEqual(job.visit,2)
        XCTAssertEqual(job.items[0].latest.photos,[follow])
        XCTAssertEqual(job.items[0].latest.note,"Still leaking")
        XCTAssertEqual(job.items[0].first,original)
        var changed = job.items[0]
        changed.first.note = "Changed"
        XCTAssertThrowsError(try job.save(changed))
    }
    func test_TC_REC_02() throws {
        var job = try fixture()
        let now = Date(timeIntervalSince1970:1800000000)
        try job.resolve(job.items[0].id,.verified,recheck:true,at:now)
        XCTAssertEqual(job.items[0].verifiedAt,now)
        XCTAssertTrue(utc(now).hasSuffix("Z"))
        XCTAssertEqual(Counts(job.items).values,[1,0,3])
        XCTAssertEqual(Counts(job.items.filter { $0.trade == job.trades[0] }).verified,1)
        XCTAssertEqual(Counts(job.items.filter { $0.room == job.rooms[0] }).verified,1)
    }
    func test_TC_REC_03() throws {
        let job = try fixture(1)
        for p in job.photos {
            let image = try XCTUnwrap(Media.decode(disk.url(job.id,p)))
            for width in [180,360] {
                let frame = Media.fit(image,in:CGRect(x:0,y:0,width:width,height:300))
                XCTAssertEqual(frame.width/frame.height,CGFloat(image.width)/CGFloat(image.height),accuracy:0.001)
                XCTAssertLessThanOrEqual(frame.height,300.01)
                let crop = Media.fit(image,in:CGRect(x:0,y:0,width:70,height:70),aspectFill:true)
                XCTAssertTrue(crop.width >= 69.99 && crop.height >= 69.99)
                XCTAssertEqual(crop.midX,35,accuracy:0.001)
                XCTAssertEqual(crop.midY,35,accuracy:0.001)
                XCTAssertEqual(crop.width/crop.height,CGFloat(image.width)/CGFloat(image.height),accuracy:0.001)
            }
        }
    }
    func test_TC_PDF_01() throws {
        let demo = Journal(root:root.appendingPathComponent("Sample"))
        let sample = try XCTUnwrap(demo.job)
        let report = Report(job:sample,disk:demo.disk,paper:.letter,t:en)
        XCTAssertEqual(report.issues.prefix(4).map(\.number),[4,11,15,18])
        let original = try XCTUnwrap(report.issues.first?.first.photos.first)
        XCTAssertEqual(en.visitDay(original.time),"Dec 18")
        XCTAssertEqual(en.reportStamp(original.time),"Dec 18 · 14:08 UTC")
        try report.write(to:report.destination)
        let preview = try XCTUnwrap(PDFDocument(url:report.destination))
        let pageOne = try XCTUnwrap(preview.page(at:0)?.string)
        for tag in ["#004","#011","#015","#018"] { XCTAssertTrue(pageOne.contains(tag)) }
        XCTAssertFalse(pageOne.contains("#001"))
        let job = try fixture(8)
        for paper in Paper.allCases {
            let report = Report(job:job,disk:disk,paper:paper,t:en)
            let result = try report.write(to:report.destination)
            let doc = try XCTUnwrap(PDFDocument(url:report.destination))
            XCTAssertGreaterThan(doc.pageCount,1)
            XCTAssertEqual(result.pages,doc.pageCount)
            XCTAssertEqual(result.numbers,job.items.map(\.number))
            XCTAssertEqual(result.frames.count,job.photos.count)
            for i in 0..<doc.pageCount {
                let page = try XCTUnwrap(doc.page(at:i))
                XCTAssertEqual(page.bounds(for:.mediaBox).size,paper.size)
                XCTAssertGreaterThan(page.thumbnail(of:CGSize(width:200,height:200),for:.mediaBox).size.width,0)
            }
            for item in job.items {
                XCTAssertEqual(doc.string?.components(separatedBy:item.tag).count,2)
                for (i,p) in item.photos.enumerated() {
                    let rect = try XCTUnwrap(result.frames[p.id])
                    let ratio: CGFloat = i == 0 ? 16/9 : 9/16
                    XCTAssertEqual(rect.width/rect.height,ratio,accuracy:ratio*0.02)
                }
            }
        }
    }
    func test_TC_PDF_02() throws {
        var job = try fixture(5)
        for i in [0,1] { try job.resolve(job.items[i].id,.reopened,recheck:true,at:Date()) }
        let report = Report(job:job,disk:disk,paper:.a4,t:en,trade:job.trades[0],since:1)
        let result = try report.write(to:report.destination)
        XCTAssertEqual(result.numbers,[1])
        let text = try XCTUnwrap(PDFDocument(url:report.destination)?.string)
        XCTAssertTrue(text.contains("#001"))
        XCTAssertFalse(text.contains("#002"))
        XCTAssertFalse(text.contains("#005"))
    }
    func test_TC_PDF_03() throws {
        let report = Report(job:try fixture(),disk:disk,paper:.letter,t:en)
        try report.write(to:report.destination)
        let text = try XCTUnwrap(PDFDocument(url:report.destination)?.string)
        XCTAssertFalse(text.lowercased().contains("watermark"))
        XCTAssertFalse(text.contains("RecheckLog Pro"))
        XCTAssertTrue(report.destination.isFileURL)
    }
    @MainActor func test_TC_IAP_01() async {
        let billing = Billing(fetch:{ throw URLError(.notConnectedToInternet) })
        await billing.load()
        XCTAssertTrue(billing.unavailable)
        XCTAssertFalse(billing.isPro)
        XCTAssertTrue(billing.product == nil)
        XCTAssertEqual(annualID,"com.qunsheng.rechecklog.pro_yearly")
        XCTAssertNotEqual(en("unavailable"),"unavailable")
        XCTAssertEqual(en("retry"),"Retry")
    }
    func test_TC_IAP_02() {
        let now = Date(timeIntervalSince1970:1800000000)
        for delta in [-1.0,0,1] {
            XCTAssertEqual(entitled(productID:annualID,revocationDate:nil,expirationDate:now.addingTimeInterval(delta),now:now),delta>0)
        }
        XCTAssertFalse(entitled(productID:annualID,revocationDate:now,expirationDate:now.addingTimeInterval(10),now:now))
        XCTAssertFalse(entitled(productID:"other",revocationDate:nil,expirationDate:nil,now:now))
        XCTAssertTrue(entitled(productID:annualID,revocationDate:nil,expirationDate:nil,now:now))
    }
    func test_TC_IAP_03_unverifiedPurchaseNeverUnlocks() {
        let result = VerificationResult<String>.unverified(annualID,.invalidSignature)
        XCTAssertTrue(verifiedValue(result) == nil)
        XCTAssertEqual(verifiedValue(VerificationResult<String>.verified(annualID)),annualID)
    }
    func test_TC_IAP_04() throws {
        let j = Journal(root:root,seed:false)
        let job = try fixture()
        try j.change { try $0.add(Job(name:"Demo",sample:true),pro:false); try $0.add(job,pro:false) }
        XCTAssertThrowsError(try j.change { try $0.add(Job(name:"B"),pro:false) })
        try j.resolve(job.items[0].id,job:job.id,state:.verified,recheck:true,pro:false)
        XCTAssertThrowsError(try j.resolve(job.items[1].id,job:job.id,state:.verified,recheck:true,pro:false))
        try j.edit(job.id) { $0.archived = true }
        try j.change { try $0.add(Job(name:"B"),pro:false) }
    }
    func test_TC_IAP_05() throws {
        var ledger = Ledger()
        for _ in 0..<2 {
            var job = try fixture(1)
            try job.resolve(job.items[0].id,.verified,recheck:true,at:Date())
            try ledger.add(job,pro:true)
        }
        try disk.persist(ledger)
        let lapsed = Journal(root:root)
        XCTAssertEqual(lapsed.data.jobs.count,2)
        for job in lapsed.data.jobs {
            XCTAssertEqual(job.items[0].rounds.count,2)
            XCTAssertNotNil(Media.decode(disk.url(job.id,job.photos[0])))
            let report = Report(job:job,disk:disk,paper:.letter,t:en)
            try report.write(to:report.destination)
            XCTAssertNotNil(PDFDocument(url:report.destination))
        }
    }
    func test_TC_IAP_06() {
        XCTAssertEqual(privacyURL.absoluteString,"https://bigpump.cc/privacy/")
        XCTAssertEqual(termsURL.absoluteString,"https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")
        XCTAssertTrue(en("renew").contains("24 hours"))
        XCTAssertEqual(en("year"),"1 Year")
    }
    func test_TC_SHR_01() throws {
        var job = try fixture()
        var card = ProgressCard(job:job,t:en)
        let matrix = card.breakdown
        XCTAssertEqual(matrix.map { $0.name },["Electrical","Plumbing","Drywall","Paint"])
        XCTAssertEqual(matrix.map { $0.counts.total },[1,1,1,1])
        let png = card.png()
        XCTAssertTrue(card.hideClient)
        XCTAssertTrue(card.identity.isEmpty)
        job.client = "Another"
        job.address = "Elsewhere"
        XCTAssertEqual(png,ProgressCard(job:job,t:en).png())
        let image = try XCTUnwrap(UIImage(data:png)?.cgImage)
        XCTAssertEqual(image.width,1080)
        XCTAssertEqual(image.height,1350)
        card.hideClient = false
        XCTAssertTrue(card.identity.contains("Client private"))
        XCTAssertNotEqual(png,card.png())
    }
    func test_TC_BAK_01() throws {
        var job = try fixture(3,photos:5)
        try job.resolve(job.items[0].id,.verified,recheck:true,at:Date())
        let url = root.appendingPathComponent("job.zip")
        try Archive.export(job,disk:disk,to:url)
        let fresh = Journal(root:root.appendingPathComponent("empty"),seed:false)
        let restored = try Archive.restore(url,disk:fresh.disk)
        try fresh.change { try $0.add(restored,pro:true) }
        XCTAssertEqual(try fresh.disk.read().current?.items,job.items)
        for p in job.photos {
            XCTAssertEqual(try hash(job,p),try SHA256.hash(data:Data(contentsOf:fresh.disk.url(restored.id,p))))
        }
        var data = try Data(contentsOf:url)
        data[52] ^= 0xff
        try data.write(to:url)
        XCTAssertThrowsError(try Archive.restore(url,disk:fresh.disk))
    }
    func test_TC_L10N_01() {
        XCTAssertEqual(Set(languages.map { Catalog($0)("walk") }).count,10)
        XCTAssertEqual(Catalog("zh-Hant")("settings"),"設定")
    }
}

extension RecheckLogTests {
    func testCustomFieldRoutingNeverFallsThroughToTrade() {
        var job = Job(name:"A")
        var item = job.begin()
        let original = item.trade
        item.applyCustom("  登記室\n",adding:"room")
        XCTAssertEqual(item.room,"登記室")
        XCTAssertEqual(item.trade,original)
        item.applyCustom(" Glass ",adding:"trade")
        XCTAssertEqual(item.room,"登記室")
        XCTAssertEqual(item.trade,"Glass")
        let saved = item
        item.applyCustom("Invalid",adding:"")
        item.applyCustom("Invalid",adding:"unknown")
        item.applyCustom("  \n",adding:"trade")
        item.applyCustom("\r\n",adding:"room")
        XCTAssertEqual(item,saved)
    }

    @MainActor func testOnlyPresentedViewCanConsumeBillingNotice() {
        let billing = Billing()
        for message in ["noneFound","failed","active"] {
            billing.message = message
            let covered = billing.noticeBinding(active:false)
            let visible = billing.noticeBinding(active:true)
            XCTAssertFalse(covered.wrappedValue)
            covered.wrappedValue = false
            XCTAssertTrue(visible.wrappedValue)
            XCTAssertEqual(billing.message,message)
            visible.wrappedValue = false
            XCTAssertTrue(billing.message.isEmpty)
        }
    }

    @MainActor func testModalDiskFailureStaysVisibleUntilAcknowledged() throws {
        let blocked = root.appendingPathComponent("file")
        try Data().write(to:blocked)
        let journal = Journal(root:blocked,seed:false)
        XCTAssertFalse(journal.run { try journal.change { try $0.add(Job(name:"A"),pro:false) } })
        XCTAssertTrue(journal.data.jobs.isEmpty)
        let parent = journal.failureBinding(active:false)
        let modal = journal.failureBinding(active:true)
        XCTAssertFalse(parent.wrappedValue)
        parent.wrappedValue = false
        XCTAssertTrue(modal.wrappedValue)
        modal.wrappedValue = false
        XCTAssertTrue(journal.failure == nil)
    }

    func testQuickVerifyFoldsPendingProofIntoHistory() throws {
        var job = try fixture(1)
        let first = job.items[0].first
        let id = job.items[0].id, follow = Photo()
        try disk.put(photo(3),job:job.id,photo:follow)
        try job.updatePending(id) { $0.photos = [follow]; $0.note = "Return evidence" }
        let verified = Date(timeIntervalSince1970:1_800_000_000)
        try job.resolve(id,.verified,recheck:false,at:verified)
        XCTAssertTrue(job.items[0].pending == nil)
        XCTAssertEqual(job.items[0].first,first)
        XCTAssertEqual(job.items[0].history.count,1)
        XCTAssertEqual(job.items[0].latest.visit,2)
        XCTAssertEqual(job.items[0].verifiedAt,verified)
        XCTAssertEqual(job.items[0].latest.photos,[follow])
        XCTAssertEqual(job.items[0].latest.note,"Return evidence")
        XCTAssertThrowsError(try job.updatePending(id) { $0.note = "Late write" })
        let report = Report(job:job,disk:disk,paper:.letter,t:en)
        try report.write(to:report.destination)
        let text = try XCTUnwrap(PDFDocument(url:report.destination)?.string)
        XCTAssertTrue(text.contains("Return evidence"))
        XCTAssertFalse(text.contains(en("draft")))
    }

    func testReopenRequiresNonblankNoteOrPhoto() {
        var round = Round(visit:2,note:" \n\t\r　")
        XCTAssertFalse(round.hasProof)
        round.note = "  返工  "
        XCTAssertTrue(round.hasProof)
        round.note = ""
        round.photos = [Photo()]
        XCTAssertTrue(round.hasProof)
    }

    @MainActor func testDraftWriterDebouncesFlushesAndCancels() async throws {
        let writer = DraftWriter()
        var saved = [String]()
        for value in ["k","ka","か"] {
            writer.schedule { saved.append(value); return true }
        }
        XCTAssertTrue(saved.isEmpty)
        try await Task.sleep(for:.milliseconds(550))
        XCTAssertEqual(saved,["か"])
        writer.schedule { saved.append("camera"); return true }
        XCTAssertTrue(writer.flush())
        XCTAssertTrue(writer.flush())
        XCTAssertEqual(saved,["か","camera"])
        writer.schedule { saved.append("stale"); return true }
        writer.cancel()
        try await Task.sleep(for:.milliseconds(400))
        XCTAssertEqual(saved,["か","camera"])
        var attempts = 0
        writer.schedule { attempts += 1; return attempts == 2 }
        XCTAssertFalse(writer.flush())
        XCTAssertTrue(writer.flush())
        XCTAssertEqual(attempts,2)
    }

    func testPastedJobFieldsRoundTripThroughArchive() throws {
        let job = Job(name:Job.singleLine("Unit\r\n4B",limit:56),
                      client:Job.singleLine("Jia\nChen",limit:60),
                      address:Job.singleLine("18 West\rLane\r\n\nSuite 2",limit:120))
        XCTAssertEqual(job.name,"Unit 4B")
        XCTAssertEqual(job.client,"Jia Chen")
        XCTAssertEqual(job.address,"18 West Lane Suite 2")
        XCTAssertEqual(Job.singleLine("123\r\n45",limit:5),"123 4")
        let url = root.appendingPathComponent("pasted.zip")
        try Archive.export(job,disk:disk,to:url)
        let restored = try Archive.restore(url,disk:disk)
        XCTAssertEqual(restored.name,job.name)
        XCTAssertEqual(restored.client,job.client)
        XCTAssertEqual(restored.address,job.address)
    }

    func testArchiveCommentsIncludingMaximumLengthAndEmbeddedSignature() throws {
        let job = try fixture(1)
        let url = root.appendingPathComponent("comments.zip")
        try Archive.export(job,disk:disk,to:url)
        let original = try Data(contentsOf:url)
        for n in [1,80,65535] {
            var data = original
            data[data.count-2] = UInt8(truncatingIfNeeded:n)
            data[data.count-1] = UInt8(n >> 8)
            var comment = Data(repeating:0x41,count:n)
            if n >= 22 { comment.replaceSubrange(n-22..<n-18,with:[0x50,0x4b,0x05,0x06]) }
            data.append(comment)
            try data.write(to:url,options:.atomic)
            let restored = try Archive.restore(url,disk:disk)
            XCTAssertEqual(restored.items,job.items)
        }
        try original.dropLast().write(to:url,options:.atomic)
        XCTAssertThrowsError(try Archive.restore(url,disk:disk))
    }

    func testArchiveRejectsTraversalEvenInUnreferencedEntries() throws {
        let url = root.appendingPathComponent("extra.zip")
        let job = Job(name:"Valid")
        try Archive.export(job,disk:disk,to:url)
        let zip = try Data(contentsOf:url)
        // Insert a stored, zero-length file after the job.json local record.
        let central = try XCTUnwrap(zip.range(of:Data([0x50,0x4b,0x01,0x02]))).lowerBound
        let end = zip.count-22
        func le(_ n: Int,_ bytes: Int = 2) -> Data {
            Data((0..<bytes).map { UInt8(truncatingIfNeeded:n >> (8*$0)) })
        }
        func extra(_ filename: String) throws {
            let name = Data(filename.utf8)
            var header = le(20)
            header.append(Data(count:20))
            header.append(le(name.count))
            header.append(le(0))
            let local = le(0x04034b50,4) + header + name
            var directory = zip.subdata(in:central..<end)
            directory.append(le(0x02014b50,4) + le(20) + header)
            directory.append(Data(count:10))
            directory.append(le(central,4) + name)
            var out = zip.subdata(in:0..<central)
            out.append(local)
            out.append(directory)
            out.append(le(0x06054b50,4) + le(0,4) + le(2) + le(2))
            out.append(le(directory.count,4) + le(central+local.count,4) + le(0))
            try out.write(to:url,options:.atomic)
        }
        try extra("safe.txt")
        XCTAssertEqual(try Archive.restore(url,disk:disk).name,job.name)
        for name in ["../evil.txt","Media/../evil.txt","..\\evil.txt","/evil.txt"] {
            try extra(name)
            XCTAssertThrowsError(try Archive.restore(url,disk:disk))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath:root.appendingPathComponent("evil.txt").path))
    }
}

extension RecheckLogTests {
    @MainActor func testCaptureAndStatusFlushLatestDraftToDisk() async throws {
        let journal = Journal(root:root,seed:false)
        var job = Job(name:"East")
        var item = job.begin()
        try journal.change { try $0.add(job,pro:false) }
        let writer = DraftWriter()
        func save(_ snapshot: Issue) -> () -> Bool {
            { journal.run { try journal.edit(job.id) { try $0.save(snapshot) } } }
        }
        item.title = "灯"
        writer.schedule(save(item))
        item.title = "灯具故障"
        XCTAssertTrue(writer.flush(replacingWith:save(item)))
        XCTAssertEqual(try disk.read().current?.items.first?.title,"灯具故障")
        writer.schedule {
            journal.run { try journal.edit(job.id) { current in
                try current.updatePending(item.id) { $0.note = "Repaired" }
            } }
        }
        XCTAssertTrue(writer.flush())
        try journal.resolve(item.id,job:job.id,state:.verified,recheck:true,pro:true)
        try await Task.sleep(for:.milliseconds(400))
        let saved = try XCTUnwrap(disk.read().current?.items.first)
        XCTAssertEqual(saved.latest.note,"Repaired")
        XCTAssertEqual(saved.state,.verified)
        XCTAssertTrue(saved.pending == nil)
        XCTAssertTrue(journal.failure == nil)
    }
}
