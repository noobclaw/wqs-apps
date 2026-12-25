import Foundation

enum CSV {
    static func encode(_ rows: [[String]]) -> Data {
        Data(rows.map { row in
            row.map { field in
                let safe = field.first.map { "=+-@\t\r".contains($0) } == true ? "'" + field : field
                return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }.joined(separator: ",")
        }.joined(separator: "\r\n").utf8)
    }
    static func decode(_ data: Data) throws -> [[String]] {
        guard let text = String(data: data, encoding: .utf8) else { throw LedgerError.damaged }
        var rows = [[String]](), row = [String](), field = "", quoted = false, closed = false
        for c in text.drop(while: { $0 == "\u{feff}" }) {
            if quoted {
                if c == "\"" { quoted = false; closed = true } else { field.append(c) }
            } else if c == "\"" && (field.isEmpty || closed) {
                if closed { field.append(c) }
                quoted = true
                closed = false
            } else if c == "," || c.isNewline {
                row.append(field)
                field = ""
                closed = false
                if c.isNewline {
                    if row != [""] { rows.append(row) }
                    row = []
                }
            } else if closed || c == "\"" { throw LedgerError.damaged }
            else { field.append(c) }
        }
        guard !quoted else { throw LedgerError.damaged }
        if !field.isEmpty || !row.isEmpty || closed { rows.append(row + [field]) }
        return rows
    }
    static func directory(_ ledger: LedgerData, clients: Bool) -> Data {
        clients ? encode([["name","email","address"]] + ledger.clients.map { [$0.name,$0.email,$0.address] })
        : encode([["name","rate","unit"]] + ledger.catalog.map { [$0.name,$0.rate.digits,$0.unit] })
    }
    static func merge(_ data: Data, clients: Bool, into ledger: inout LedgerData) throws {
        let rows = try decode(data)
        guard rows.count > 1, rows.first == (clients ? ["name","email","address"] : ["name","rate","unit"]) else {
            throw LedgerError.damaged
        }
        for row in rows.dropFirst() {
            guard row.count == 3, !row[0].blank else { throw LedgerError.damaged }
            if clients { ledger.clients.append(ClientRecord(name: row[0], email: row[1], address: row[2])) }
            else {
                guard let rate = MoneyCalculator.parse(row[1]) else { throw LedgerError.damaged }
                ledger.catalog.append(CatalogItem(name: row[0], rate: rate, unit: row[2]))
            }
        }
    }
}

private extension Data {
    mutating func word(_ value: Int) { append(UInt8(truncatingIfNeeded: value)); append(UInt8(truncatingIfNeeded: value >> 8)) }
    mutating func long(_ value: Int) { word(value); word(value >> 16) }
    func read(_ offset: Int, _ size: Int = 4) throws -> Int {
        guard offset >= 0, offset + size <= count else { throw LedgerError.damaged }
        return (0..<size).reduce(0) { $0 | (Int(self[offset+$1]) << ($1 * 8)) }
    }
}

// ZIP32, deterministic order, stored entries and the DOS epoch (1980-01-01).
enum StoredZIP {
    static let table: [UInt32] = (0..<256).map { n in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c >> 1) ^ ((c & 1) == 1 ? 0xedb88320 : 0) }
        return c
    }
    static func crc32(_ data: Data) -> Int {
        Int(~data.reduce(UInt32.max) { ($0 >> 8) ^ table[Int(($0 ^ UInt32($1)) & 255)] })
    }
    static func pack(_ files: [String: Data]) throws -> Data {
        var out = Data(), directory = Data()
        guard files.count < 65535 else { throw LedgerError.storage }
        for name in files.keys.sorted() {
            let payload = files[name]!, path = Data(name.utf8)
            guard path.count < 65535, out.count + payload.count < Int(UInt32.max) else { throw LedgerError.storage }
            var common = Data()
            for value in [20, 0x800, 0, 0, 33] { common.word(value) }
            common.long(crc32(payload))
            common.long(payload.count); common.long(payload.count)
            common.word(path.count); common.word(0)
            directory.long(0x02014b50); directory.word(20); directory.append(common)
            directory.append(Data(count: 10)); directory.long(out.count); directory.append(path)
            out.long(0x04034b50); out.append(common); out.append(path); out.append(payload)
        }
        let offset = out.count
        guard offset + directory.count < Int(UInt32.max) else { throw LedgerError.storage }
        out.append(directory); out.long(0x06054b50); out.long(0)
        out.word(files.count); out.word(files.count); out.long(directory.count); out.long(offset); out.word(0)
        return out
    }
    static func unpack(_ input: Data) throws -> [String: Data] {
        let data = Data(input), end = data.count - 22
        guard try data.read(end) == 0x06054b50, try data.read(end+4) == 0,
              try data.read(end+20,2) == 0 else { throw LedgerError.damaged }
        let count = try data.read(end+10,2), start = try data.read(end+16)
        guard try data.read(end+8,2) == count, try data.read(end+12) + start == end else { throw LedgerError.damaged }
        var pos = start, local = 0, files = [String: Data]()
        for _ in 0..<count {
            let size = try data.read(pos+24), length = try data.read(pos+28,2)
            let next = pos + 46 + length, body = local + 30 + length
            guard next <= end, body + size <= start, try data.read(pos) == 0x02014b50,
                  try data.read(pos+42) == local, try data.read(pos+10,2) == 0,
                  try data.read(pos+8,2) == 0x800, try data.read(pos+30) == 0, try data.read(pos+34,2) == 0,
                  try data.read(pos+20) == size, try data.read(local) == 0x04034b50,
                  data[(pos+6)..<(pos+32)] == data[(local+4)..<(local+30)],
                  data[(pos+46)..<next] == data[(local+30)..<body],
                  let name = String(data: data[(pos+46)..<next], encoding: .utf8),
                  !name.contains(".."), !name.hasPrefix("/"), files[name] == nil else { throw LedgerError.damaged }
            let payload = data.subdata(in: body..<(body+size))
            guard try data.read(pos+16) == crc32(payload) else { throw LedgerError.damaged }
            files[name] = payload
            pos = next
            local = body + size
        }
        guard pos == end, local == start else { throw LedgerError.damaged }
        return files
    }
}

enum PortableBackupService {
    private struct Manifest: Codable {
        var version: Int
        var documents: Int
        var files: [String]
    }
    static func archive(_ ledger: LedgerData, readPDF: (UUID) throws -> Data) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var files = ["backup.json": try encoder.encode(ledger), "clients.csv": CSV.directory(ledger, clients: true),
                     "catalog.csv": CSV.directory(ledger, clients: false)]
        var docs = [["number","kind","client","currency","subtotal","discount","tax","total","paid","balance","status","issued","due"]]
        var payments = [["number","currency","amount","date","note"]]
        let iso = ISO8601DateFormatter()
        for d in ledger.documents {
            let t = d.totals
            docs.append([d.number,d.kind.rawValue,d.client.name,d.currency,t.subtotal.digits,t.discount.digits,t.tax.digits,
                         t.total.digits,t.amountPaid.digits,t.balanceDue.digits,d.status.rawValue,iso.string(from: d.issued),iso.string(from: d.due)])
            for p in d.payments { payments.append([d.number,d.currency,p.amount.digits,iso.string(from: p.date),p.note]) }
            if let ref = ledger.exports[d.id.uuidString] { files["pdf/\(d.id).pdf"] = try readPDF(ref) }
        }
        files["documents.csv"] = CSV.encode(docs)
        files["payments.csv"] = CSV.encode(payments)
        files["manifest.json"] = try encoder.encode(Manifest(version: 1, documents: ledger.documents.count, files: files.keys.sorted()))
        return try StoredZIP.pack(files)
    }
    static func restore(_ archive: Data) throws -> (LedgerData, [UUID: Data]) {
        let files = try StoredZIP.unpack(archive), decoder = JSONDecoder()
        guard let info = files["manifest.json"], let content = files["backup.json"],
              let manifest = try? decoder.decode(Manifest.self, from: info),
              manifest.version == 1, manifest.files == files.keys.filter({ $0 != "manifest.json" }).sorted(),
              ["documents","clients","catalog","payments"].allSatisfy({ files[$0 + ".csv"] != nil }),
              var ledger = try? decoder.decode(LedgerData.self, from: content),
              manifest.documents == ledger.documents.count else { throw LedgerError.damaged }
        func unique<T: Identifiable>(_ records: [T]) -> Bool { Set(records.map(\.id)).count == records.count }
        guard unique(ledger.documents), unique(ledger.clients), unique(ledger.catalog),
              Set(ledger.documents.map(\.number)).count == ledger.documents.count,
              ledger.counters.values.allSatisfy({ (0...999999999).contains($0) }) else { throw LedgerError.damaged }
        var blobs = [UUID: Data]()
        for d in ledger.documents {
            guard unique(d.items), unique(d.payments), d.taxRate >= 0, (d.draft || d.taxRate <= 100),
                  d.discount >= 0, d.items.allSatisfy({ $0.rate >= 0 && $0.quantity >= 0 }),
                  d.payments.allSatisfy({ $0.amount > 0 }) else { throw LedgerError.damaged }
            if !d.draft { try d.validate() }
            if ledger.exports[d.id.uuidString] != nil {
                guard let pdf = files["pdf/\(d.id).pdf"], pdf.starts(with: Data("%PDF".utf8)) else { throw LedgerError.damaged }
                let ref = UUID()
                blobs[ref] = pdf
                ledger.exports[d.id.uuidString] = ref
            }
        }
        guard blobs.count == ledger.exports.count else { throw LedgerError.damaged }
        return (ledger, blobs)
    }
}
