import Foundation
import zlib

private extension Data {
    mutating func put(_ number: Int, _ n: Int = 4) {
        for i in 0..<n { append(UInt8(truncatingIfNeeded: number >> (8 * i))) }
    }
    func number(_ offset: Int, _ n: Int = 4) throws -> Int {
        guard offset >= 0, offset + n <= count else { throw Failure.invalid }
        var value = 0
        for i in 0..<n { value |= Int(self[offset + i]) << (8 * i) }
        return value
    }
    var checksum: Int {
        withUnsafeBytes { Int(crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt(count))) }
    }
    func expanded(_ length: Int) throws -> Data {
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
        else { throw Failure.invalid }
        defer { inflateEnd(&stream) }
        var result = Data(count: length)
        try withUnsafeBytes { input in
            try result.withUnsafeMutableBytes { output in
                stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
                stream.avail_in = uInt(count)
                stream.next_out = output.bindMemory(to: Bytef.self).baseAddress
                stream.avail_out = uInt(length)
                guard inflate(&stream, Z_FINISH) == Z_STREAM_END, stream.total_out == length else {
                    throw Failure.invalid
                }
            }
        }
        return result
    }
}
enum Archive {
    static func pack(_ files: [String: Data]) throws -> Data {
        var body = Data(), index = Data()
        guard files.count < 65535 else { throw Failure.invalid }
        for (key, data) in files {
            guard body.count + data.count <= 512 << 20 else { throw Failure.invalid }
            let name = Data(key.utf8)
            var common = Data()
            common.put(20, 2); common.put(0, 4); common.put(0, 2); common.put(33, 2)
            common.put(data.checksum); common.put(data.count); common.put(data.count)
            common.put(name.count, 2); common.put(0, 2)
            index.put(0x02014b50); index.put(20, 2); index += common
            index.put(0, 6); index.put(0); index.put(body.count); index += name
            body.put(0x04034b50); body += common; body += name; body += data
        }
        let offset = body.count
        body += index; body.put(0x06054b50); body.put(0)
        body.put(files.count, 2); body.put(files.count, 2); body.put(index.count); body.put(offset);
        body.put(0, 2)
        return body
    }
    // Read the central directory so KMZs with trailing data descriptors also work.
    static func read(_ data: Data, kml: Bool = false) throws -> [String: Data] {
        guard data.count >= 22, let end = data.range(of: Data([80, 75, 5, 6]), options: .backwards)?.lowerBound
        else { throw Failure.invalid }
        var offset = try data.number(end + 16), total = 0
        var files = [String: Data]()
        let count = try data.number(end + 10, 2)
        for _ in 0..<count {
            guard try data.number(offset) == 0x02014b50 else { throw Failure.invalid }
            let method = try data.number(offset + 10, 2), crc = try data.number(offset + 16)
            let size = try data.number(offset + 20), length = try data.number(offset + 24)
            let n = try data.number(offset + 28, 2), local = try data.number(offset + 42)
            let a = offset + 46
            guard a + n <= end else { throw Failure.invalid }
            let name = String(decoding: data[a..<a + n], as: UTF8.self)
            offset = try a + n + data.number(offset + 30, 2) + data.number(offset + 32, 2)
            if name.hasSuffix("/") || (kml && !name.lowercased().hasSuffix(".kml")) { continue }
            let start = try local + 30 + data.number(local + 26, 2) + data.number(local + 28, 2)
            total += length
            guard try data.number(local) == 0x04034b50, start + size <= end,
                total <= (kml ? 96 : 512) << 20, method == 0 || method == 8
            else { throw Failure.invalid }
            let bytes = data.subdata(in: start..<start + size)
            let file = try method == 8 ? bytes.expanded(length) : bytes
            guard file.count == length, file.checksum == crc else { throw Failure.invalid }
            files[name] = file
            if kml { break }
        }
        return files
    }
}

struct Vault {
    let root: URL
    private var fm: FileManager { .default }
    private func file(_ name: String) -> URL { root.appendingPathComponent(name) }
    static func exclude(_ url: URL) throws {
        var u = url, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try u.setResourceValues(values)
    }
    static func atomicWrite(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
    func load() throws -> [Track] {
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let json = JSONDecoder()
        var order = [String]()
        if fm.fileExists(atPath: file("library.json").path) {
            do { order = try json.decode([String].self, from: Data(contentsOf: file("library.json"))) } catch {
                try atomicBackup()
            }
        }
        let paths = try fm.contentsOfDirectory(atPath: root.path).filter { $0.hasSuffix(".track") }
        var result = [Track]()
        for path in paths {
            let t = try json.decode(Track.self, from: Data(contentsOf: file(path)))
            guard t.valid, path == t.id + ".track" else { throw Failure.invalid }
            result.append(t)
        }
        result.sort { (order.firstIndex(of: $0.id) ?? Int.max) < (order.firstIndex(of: $1.id) ?? Int.max) }
        if order != result.map(\.id) || !fm.fileExists(atPath: file("library.json").path) { try index(result) }
        return result
    }
    private func atomicBackup() throws {
        try Self.atomicWrite(Data(contentsOf: file("library.json")), to: file("library.json.bak"))
    }
    func index(_ tracks: [Track]) throws {
        try Self.atomicWrite(JSONEncoder().encode(tracks.map(\.id)), to: file("library.json"))
    }
    func save(_ t: Track, raw: Data? = nil) throws {
        guard t.valid else { throw Failure.invalid }
        if let raw { try Self.atomicWrite(raw, to: file(t.id + ".raw")) }
        try Self.atomicWrite(JSONEncoder().encode(t), to: file(t.id + ".track"))
    }
    func remove(_ t: Track) throws {
        try fm.removeItem(at: file(t.id + ".track"))
        try? fm.removeItem(at: file(t.id + ".raw"))
    }
    func backup() throws -> Data {
        var files = [String: Data]()
        for name in try fm.contentsOfDirectory(atPath: root.path)
        where name.hasSuffix(".raw") || name.hasSuffix(".track") || name == "library.json" {
            files[name] = try Data(contentsOf: file(name))
        }
        return try Archive.pack(files)
    }
    func restore(_ bytes: Data, existing: [Track]) throws -> [Track] {
        let files = try Archive.read(bytes)
        guard let data = files["library.json"] else { throw Failure.invalid }
        let ids = try JSONDecoder().decode([String].self, from: data)
        guard Set(ids).count == ids.count else { throw Failure.invalid }
        var additions = [Track]()
        var sources = [String: String]()
        for id in ids {
            guard let item = files[id + ".track"] else { throw Failure.invalid }
            var t = try JSONDecoder().decode(Track.self, from: item)
            guard t.valid, id == t.id else { throw Failure.invalid }
            // Preserve a locally edited version when restoring an earlier snapshot.
            if let local = existing.first(where: { $0.id == id }) {
                if local == t { continue }
                t.id = UUID().uuidString
            }
            sources[t.id] = id
            additions.append(t)
        }
        for t in additions { try save(t, raw: files[(sources[t.id] ?? t.id) + ".raw"]) }
        try index(additions + existing)
        return additions + existing
    }
}
