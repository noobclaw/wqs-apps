import Foundation
import Compression

private extension Data {
    mutating func word(_ value: Int, _ bytes: Int = 2) {
        for i in 0..<bytes { append(UInt8(truncatingIfNeeded: value >> (8*i))) }
    }
    func wordAt(_ offset: Int, _ bytes: Int = 2) throws -> Int {
        guard offset >= 0, offset + bytes <= count else { throw FieldError.invalid }
        var n = 0
        for i in 0..<bytes { n |= Int(self[offset+i]) << (8*i) }
        return n
    }
    var checksum: Int {
        let result: UInt32 = withUnsafeBytes { buffer in
            var crc = UInt32.max
            for b in buffer { crc = Archive.table[Int(UInt8(truncatingIfNeeded: crc) ^ b)] ^ (crc >> 8) }
            return ~crc
        }
        return Int(result)
    }
}

// ZIP32. Already compressed camera originals are stored verbatim. Repacked
// archives may use raw DEFLATE, decoded with the platform Compression API.
enum Archive {
    fileprivate static let table: [UInt32] = (0...255).map { index in
        var c = UInt32(index)
        for _ in 0..<8 { c = (c >> 1) ^ (c & 1 == 0 ? 0 : 0xedb88320) }
        return c
    }
    static func entry(_ p: Photo) -> String { "Media/" + p.id.uuidString + ".jpg" }

    static func export(_ job: Job, disk: Storage, to target: URL) throws {
        let temp = target.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        try Data().write(to: temp)
        let file = try FileHandle(forWritingTo: temp)
        defer { try? file.close() }
        var central = Data(), offset = 0, count = 0
        func add(_ name: String, data: Data) throws {
            guard count < 65534, offset + data.count + 4096 < Int(UInt32.max) else { throw FieldError.large }
            let filename = Data(name.utf8)
            var fields = Data()
            for x in [20,0,0,0,33] { fields.word(x) }
            for x in [data.checksum,data.count,data.count] { fields.word(x,4) }
            fields.word(filename.count)
            fields.word(0)
            central.word(0x02014b50,4)
            central.word(20)
            central.append(fields)
            central.word(0,10)
            central.word(offset,4)
            central.append(filename)
            var local = Data()
            local.word(0x04034b50,4)
            local.append(fields)
            local.append(filename)
            try file.write(contentsOf: local)
            try file.write(contentsOf: data)
            offset += local.count + data.count
            count += 1
        }
        try add("job.json",data: JSONEncoder().encode(job))
        for photo in job.photos {
            try autoreleasepool {
                try add(entry(photo),data: Data(contentsOf: disk.url(job.id,photo),options: .mappedIfSafe))
            }
        }
        guard central.count + offset < Int(UInt32.max) else { throw FieldError.large }
        var end = Data()
        end.word(0x06054b50,4)
        end.word(0,4)
        end.word(count)
        end.word(count)
        end.word(central.count,4)
        end.word(offset,4)
        end.word(0)
        try file.write(contentsOf: central)
        try file.write(contentsOf: end)
        try file.synchronize()
        try file.close()
        try FileManager.default.moveItem(at: temp,to: target)
    }

    // A ZIP32 end record is 22 bytes plus a 0…65535 byte comment. A
    // signature in the comment is not itself proof of a valid directory.
    private static func directoryEnd(_ zip: Data) throws -> Int {
        guard zip.count >= 22 else { throw FieldError.invalid }
        let lower = zip.count - min(zip.count,65557)
        for i in stride(from:zip.count-22,through:lower,by:-1) where zip[i] == 0x50 {
            guard try zip.wordAt(i,4) == 0x06054b50,
                  try zip.wordAt(i+20) == zip.count-i-22,
                  try zip.wordAt(i+4,4) == 0,
                  try zip.wordAt(i+8) == zip.wordAt(i+10),
                  try zip.wordAt(i+10) > 0,
                  try zip.wordAt(i+12,4) + zip.wordAt(i+16,4) == i else { continue }
            return i
        }
        throw FieldError.invalid
    }

    static func restore(_ url: URL, disk: Storage) throws -> Job {
        let zip = try Data(contentsOf: url,options: .alwaysMapped)
        let end = try directoryEnd(zip)
        let directory = try zip.wordAt(end+16,4)
        var cursor = directory
        var offsets = [String:Int]()
        for _ in 0..<(try zip.wordAt(end+10)) {
            guard try zip.wordAt(cursor,4) == 0x02014b50 else { throw FieldError.invalid }
            let start = cursor + 46, limit = try start + zip.wordAt(cursor+28)
            guard limit <= end, let name = String(data: zip[start..<limit],encoding: .utf8),
                  !name.isEmpty, !name.hasPrefix("/"), !name.contains("\\"),
                  !name.contains(":"), !name.contains("\0"),
                  !name.split(separator:"/").contains(".."),
                  offsets[name] == nil else { throw FieldError.invalid }
            let local = try zip.wordAt(cursor+42,4)
            let localStart = local+30, localEnd = try localStart + zip.wordAt(local+26)
            guard localEnd <= directory, try zip.wordAt(local,4) == 0x04034b50,
                  zip[localStart..<localEnd] == zip[start..<limit] else { throw FieldError.invalid }
            offsets[name] = cursor
            cursor = try limit + zip.wordAt(cursor+30) + zip.wordAt(cursor+32)
        }
        guard cursor == end else { throw FieldError.invalid }
        // Resolve only generated filenames. No archive path ever becomes a local path.
        func read(_ name: String) throws -> Data {
            guard let i = offsets[name] else { throw FieldError.invalid }
            let method = try zip.wordAt(i+10), size = try zip.wordAt(i+24,4)
            let local = try zip.wordAt(i+42,4)
            let start = try local + 30 + zip.wordAt(local+26) + zip.wordAt(local+28)
            let stop = try start + zip.wordAt(i+20,4)
            guard try zip.wordAt(local,4) == 0x04034b50, stop <= directory, size > 0,
                  size <= 128*1024*1024, stop > start else { throw FieldError.invalid }
            let result: Data
            switch method {
            case 0:
                guard size == stop-start else { throw FieldError.invalid }
                result = zip.subdata(in: start..<stop)
            case 8:
                var out = Data(count: size+1)
                let written = out.withUnsafeMutableBytes { dst in
                    zip.withUnsafeBytes { src in
                        compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, size+1,
                            src.bindMemory(to: UInt8.self).baseAddress! + start, stop-start,nil,COMPRESSION_ZLIB)
                    }
                }
                guard written == size else { throw FieldError.invalid }
                out.removeLast()
                result = out
            default: throw FieldError.invalid
            }
            guard try result.checksum == zip.wordAt(i+16,4) else { throw FieldError.invalid }
            return result
        }
        var job = try JSONDecoder().decode(Job.self,from: read("job.json"))
        guard (1...999999).contains(job.visit), job.name.count <= 56, job.client.count <= 60, job.address.count <= 120,
              !job.name.contains("\n"), !job.client.contains("\n"), !job.address.contains("\n"),
              Set(job.items.map(\.number)).count == job.items.count, Set(job.items.map(\.id)).count == job.items.count,
              Set(job.trades).count == job.trades.count, Set(job.rooms).count == job.rooms.count,
              Set(job.photos.map(\.id)).count == job.photos.count,
              job.items.allSatisfy({ item in
                  (1...999999).contains(item.number) && job.trades.contains(item.trade) && job.rooms.contains(item.room)
                  && item.rounds.allSatisfy { $0.photos.count <= 8 && (1...job.visit).contains($0.visit) }
                  && (item.pending?.photos.count ?? 0) <= 8
                  && item.photos.allSatisfy { photo in
                      photo.marks.allSatisfy { mark in
                          [mark.a.x,mark.a.y,mark.b.x,mark.b.y].allSatisfy { (0...1).contains($0) }
                      }
                  }
              }) else { throw FieldError.invalid }
        job.id = UUID()
        job.sample = false
        do {
            for photo in job.photos {
                try autoreleasepool {
                    try disk.put(read(entry(photo)),job: job.id,photo: photo)
                    guard Media.decode(disk.url(job.id,photo),limit: 32) != nil else { throw FieldError.media }
                }
            }
            return job
        } catch {
            try? FileManager.default.removeItem(at: disk.media(job.id))
            throw error
        }
    }
}
