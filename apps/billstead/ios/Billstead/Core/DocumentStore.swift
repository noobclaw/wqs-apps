import Foundation
import Observation

@Observable final class DocumentStore {
    private(set) var data = LedgerData()
    private let root: URL
    private var index: URL { root.appendingPathComponent("ledger.json") }
    private var locked = false
    private(set) var transferring = false
    var problem: LedgerError?
    private let fs = FileManager.default

    init(root: URL = URL.applicationSupportDirectory.appendingPathComponent("Billstead")) {
        self.root = root
        do {
            try fs.createDirectory(at: root, withIntermediateDirectories: true)
            if fs.fileExists(atPath: index.path) {
                data = try JSONDecoder().decode(LedgerData.self, from: Data(contentsOf: index))
            }
        } catch { locked = true; problem = .damaged }
    }
    private static func blob(_ id: UUID, in root: URL) -> URL {
        root.appendingPathComponent(id.uuidString + ".pdf")
    }

    private static func persist(_ next: LedgerData, blobs: [UUID: Data], retiring old: Set<UUID>, in root: URL) throws {
        let fs = FileManager.default
        do {
            for (id, bytes) in blobs { try bytes.write(to:blob(id,in:root), options:.atomic) }
            try JSONEncoder().encode(next).write(to:root.appendingPathComponent("ledger.json"), options:.atomic)
        } catch {
            for id in blobs.keys { try? fs.removeItem(at:blob(id,in:root)) }
            throw LedgerError.storage
        }
        for id in old.subtracting(next.exports.values) { try? fs.removeItem(at:blob(id,in:root)) }
    }

    private func commit(_ next: LedgerData, blobs: [UUID: Data] = [:], restoring: Bool = false) throws {
        guard !transferring, !locked || restoring else { throw LedgerError.damaged }
        try Self.persist(next, blobs:blobs, retiring:Set(data.exports.values), in:root)
        data = next
        locked = false
    }
    @discardableResult
    func update(_ edit: (inout LedgerData) throws -> Void) -> Bool {
        do {
            var next = data
            try edit(&next)
            try commit(next)
            return true
        } catch { problem = (error as? LedgerError) ?? .storage; return false }
    }
    private static func allocate(_ kind: DocumentKind, in next: inout LedgerData) -> String {
        let prefix = kind == .invoice && !next.profile.prefix.blank ? next.profile.prefix : kind.prefix
        var n = next.counters[prefix, default: 0]
        var number: String
        repeat {
            n += 1
            number = prefix + "-" + String(format: "%03ld", n)
        } while next.documents.contains { $0.number == number }
        next.counters[prefix] = n
        return number
    }
    @discardableResult
    func create(_ kind: DocumentKind) -> InvoiceDocument? {
        var created: InvoiceDocument?
        let ok = update { next in
            let p = next.profile
            let d = InvoiceDocument(kind: kind, number: Self.allocate(kind, in: &next), currency: p.currency,
                                    taxRate: p.taxRate, taxMode: p.taxMode, paper: p.paper)
            next.documents.insert(d, at: 0)
            created = d
        }
        return ok ? created : nil
    }
    @discardableResult
    func save(_ document: InvoiceDocument) -> Bool {
        update { next in
            guard let i = next.documents.firstIndex(where: { $0.id == document.id }) else { throw LedgerError.storage }
            var d = document
            if next.documents[i].kind != d.kind {
                guard next.documents[i].draft, !next.documents[i].editingIssued, d.payments.isEmpty else { throw LedgerError.invalid }
                d.number = Self.allocate(d.kind, in: &next)
            }
            // Keep incomplete edits durable without including them in receivables.
            if !d.draft || d.editingIssued {
                do {
                    try d.validate()
                    d.draft = false
                    d.editingIssued = false
                } catch {
                    guard d.payments.isEmpty || d.totals.amountPaid <= d.totals.total else { throw LedgerError.payment }
                    d.editingIssued = true
                    d.draft = true
                }
            }
            next.documents[i] = d
        }
    }
    func remove(_ id: UUID) {
        update { next in
            next.documents.removeAll { $0.id == id }
            next.exports[id.uuidString] = nil
            for i in next.documents.indices where next.documents[i].convertedTo == id { next.documents[i].convertedTo = nil }
        }
    }
    func convert(_ source: InvoiceDocument) throws -> InvoiceDocument {
        var next = data
        guard let i = next.documents.firstIndex(where: { $0.id == source.id }),
              next.documents[i] == source, source.convertedTo == nil,
              source.kind == .estimate || source.status == .paid else { throw LedgerError.invalid }
        try source.validate()
        var child = source
        child.id = UUID()
        child.kind = source.kind == .estimate ? .invoice : .receipt
        child.number = Self.allocate(child.kind, in: &next)
        child.source = source.number
        child.originalTotal = source.totals.total
        child.issued = Date()
        child.due = child.kind == .receipt ? child.issued : Calendar.current.date(byAdding: .day, value: 14, to: child.issued)!
        child.draft = false
        next.documents[i].draft = false
        next.documents[i].convertedTo = child.id
        next.documents.insert(child, at: 0)
        try commit(next)
        return child
    }
    func completed(_ document: InvoiceDocument, pdf: Data) throws {
        var next = data
        guard let i = next.documents.firstIndex(where: { $0.id == document.id }) else { throw LedgerError.storage }
        try document.validate()
        let ref = UUID()
        next.documents[i].draft = false
        next.exports[document.id.uuidString] = ref
        try commit(next, blobs: [ref: pdf])
    }
    private static func archive(_ snapshot: LedgerData, in root: URL) throws -> Data {
        try PortableBackupService.archive(snapshot) { try Data(contentsOf:blob($0,in:root)) }
    }
    func backup() throws -> Data {
        try Self.archive(data,in:root)
    }
    @MainActor func backupFile() async throws -> SharedFile {
        guard !transferring else { throw LedgerError.storage }
        transferring = true
        defer { transferring = false }
        let snapshot = data, folder = root
        return try await Task.detached(priority:.userInitiated) {
            try SharedFile(DocumentStore.archive(snapshot,in:folder),name:"Billstead.zip")
        }.value
    }

    @MainActor func restore(from url: URL) async throws {
        guard !transferring else { throw LedgerError.storage }
        transferring = true
        defer { transferring = false }
        let folder = root, old = Set(data.exports.values)
        let restored = try await Task.detached(priority:.userInitiated) {
            let (next, blobs) = try PortableBackupService.restore(readExternal(url))
            try DocumentStore.persist(next, blobs:blobs, retiring:old, in:folder)
            return next
        }.value
        data = restored
        locked = false
    }

    func restore(_ bytes: Data) throws {
        let (next, blobs) = try PortableBackupService.restore(bytes)
        try commit(next, blobs: blobs, restoring: true)
    }
    static func example() -> InvoiceDocument {
        InvoiceDocument(number: "INV-1048", client: ClientRecord(name: "Northbridge Studio"),
                        items: [LineItem(name: "Installation", quantity: 8, rate: 125),
                                LineItem(name: "Oak shelving", quantity: 2, rate: 175)], taxRate: 10)
    }
    func seed() {
        update { next in
            next.profile = BusinessProfile(name: "Fieldwork Interiors", address: "124 Oak St, Portland, ME")
            let rows = [("Northbridge Studio",1485,5),("Alder & Co.",1400,-7),("Harbor Electric",1965,3),
                        ("Finch Design",2750,4),("Westlake Homes",8600,-11),("Cedar Works",3800,-15)]
            for (i, row) in rows.enumerated() {
                var d = Self.example()
                d.draft = false
                d.due = Calendar.current.date(byAdding: .day, value: row.2, to: Date())!
                d.issued = Calendar.current.date(byAdding: .day, value: -14, to: d.due)!
                d.client.name = row.0
                if i > 0 {
                    d.kind = i == 3 ? .estimate : .invoice
                    d.number = i == 3 ? "EST-0024" : "INV-\(1048 - i + (i > 3 ? 1 : 0))"
                    d.taxRate = 0
                    d.items = [LineItem(name: "Cabinetry", rate: Decimal(row.1))]
                }
                if i >= 4 { try d.record(PaymentRecord(amount: d.totals.total, date: d.due)) }
                next.documents.append(d)
                next.clients.append(d.client)
            }
            next.documents[0].signature = [
                [CGPoint(x:0.03,y:0.76),CGPoint(x:0.13,y:0.42),CGPoint(x:0.44,y:0.04),
                 CGPoint(x:0.2,y:0.86),CGPoint(x:0.16,y:0.63),CGPoint(x:0.53,y:0.34),
                 CGPoint(x:0.34,y:0.75),CGPoint(x:0.58,y:0.16),CGPoint(x:0.42,y:0.84),
                 CGPoint(x:0.63,y:0.57),CGPoint(x:0.7,y:0.7),CGPoint(x:0.93,y:0.5)],
                [CGPoint(x:0.07,y:0.82),CGPoint(x:0.85,y:0.72)]
            ]
            next.counters = ["INV":1048,"EST":24]
        }
    }
}
