import Foundation
import CoreGraphics
import ImageIO

enum Stage: String, Codable { case waiting, ready, failed }
struct Job: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var stage = Stage.waiting
    var recipe = Recipe()
    var width = 0, height = 0
    var coverage = 0.0
    var sample = false
}

struct Session: Codable {
    var jobs: [Job] = []
    var format = Format()
    var counted = Set<String>()
    var hide = true
    var first = Date()
    var last: Date?
    var batchDone = false
    func billable(_ ids: [String]) -> Set<String> {
        Set(ids).subtracting(jobs.filter(\.sample).map(\.id))
    }
    func permits(_ ids: [String], pro: Bool) -> Bool { pro || billable(Array(counted)+ids).count <= 5 }
    func review(now: Date, blocked: Bool) -> Bool {
        batchDone && !blocked && now.timeIntervalSince(first) >= 300 && now.timeIntervalSince(last ?? .distantPast) >= 30*86400
    }
}

struct Studio {
    let root: URL
    init(_ root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root,withIntermediateDirectories:true)
    }
    func url(_ name: String) -> URL { root.appendingPathComponent(name) }
    func delete(_ job: Job) {
        for suffix in ["",".png","-thumb.png"] { try? FileManager.default.removeItem(at:url(job.id+suffix)) }
    }
    private static let exports = URL.temporaryDirectory.appendingPathComponent("LotMatte-exports",isDirectory:true)
    static func exportDirectory() throws -> URL {
        let dir = exports.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        return dir
    }
    static func sweepExports() {
        try? FileManager.default.removeItem(at:exports)
    }
    func load() throws -> Session {
        if !FileManager.default.fileExists(atPath:url("queue.json").path) { return Session() }
        var state = try JSONDecoder().decode(Session.self,from:Data(contentsOf:url("queue.json")))
        state.counted = state.billable(Array(state.counted))
        return state
    }
    func persist(_ state: Session) throws {
        try JSONEncoder().encode(state).write(to:url("queue.json"),options:.atomic)
    }
    func add(_ source: URL, name: String, sample: Bool = false) throws -> Job {
        let job = Job(id:UUID().uuidString,name:name,sample:sample)
        try FileManager.default.copyItem(at:source,to:url(job.id))
        return job
    }
    func process(_ input: Job, _ format: Format) -> Job {
        autoreleasepool {
            var job = input
            do {
                let file = url(job.id)
                let (w,h) = try Plate.dimensions(file)
                (job.width,job.height) = format.size(w,h)
                let (image,coverage) = try Plate.render(Plate.read(file,limit:720),recipe:job.recipe,
                                                       format:Format(ratio:format.ratio,fill:format.fill),vision:!job.sample)
                try Plate.save(image,to:url(job.id+".png"))
                try Plate.save(Plate.read(url(job.id+".png"),limit:160),to:url(job.id+"-thumb.png"))
                job.coverage = coverage
                job.stage = .ready
            } catch { job.stage = .failed }
            return job
        }
    }
    func export(_ job: Job, _ format: Format, to file: URL) throws {
        try autoreleasepool {
            let image = try Plate.export(url(job.id),recipe:job.recipe,format:format,vision:!job.sample)
            try Plate.save(image,to:file,jpeg:format.kind == 2)
        }
    }
}

// Store pre-compressed photos verbatim. Only the central directory survives between entries.
final class Archive {
    private let stream: FileHandle
    private var directory = Data()
    private var count = 0
    private var offset = 0
    private static let table: [UInt32] = (0..<256).map {
        var crc = UInt32($0)
        for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 0 ? 0 : 0xedb88320) }
        return crc
    }
    init(_ file: URL) throws {
        try Data().write(to:file)
        stream = try FileHandle(forWritingTo:file)
    }
    private func fields(_ values: Int...) -> Data {
        var result = Data()
        for v in values {
            result.append(UInt8(truncatingIfNeeded:v))
            result.append(UInt8(truncatingIfNeeded:v>>8))
        }
        return result
    }
    func add(_ file: URL) throws {
        try autoreleasepool {
            let data = try Data(contentsOf:file,options:.mappedIfSafe)
            let name = Data(file.lastPathComponent.utf8)
            guard offset+data.count+name.count+30 < Int(UInt32.max), count < 65535 else { throw StudioError.archive }
            var crc: UInt32 = .max
            for x in data { crc = (crc>>8) ^ Self.table[Int((crc ^ UInt32(x)) & 255)] }
            let hash = Int(~crc), n = data.count
            let entry = fields(20,0x800,0,0,33,hash,hash>>16,n,n>>16,n,n>>16,name.count,0)
            let header = fields(0x4b50,0x0403)+entry+name
            try stream.write(contentsOf:header)
            try stream.write(contentsOf:data)
            directory += fields(0x4b50,0x0201,20)+entry+fields(0,0,0,0,0,offset,offset>>16)+name
            count += 1
            offset += header.count+n
        }
    }
    func finish() throws {
        let size = directory.count
        try stream.write(contentsOf:directory)
        try stream.write(contentsOf:fields(0x4b50,0x0605,0,0,count,count,size,size>>16,offset,offset>>16,0))
        try stream.close()
    }
}
