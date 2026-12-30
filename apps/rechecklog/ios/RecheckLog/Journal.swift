import CoreGraphics
import Foundation
import Combine

let languages = ["en", "zh-Hans", "zh-Hant", "ja", "ko", "de", "fr", "es", "pt-BR", "it"]
let defaultRooms = ["@kitchen","@bath","@hall"]
let defaultTrades = ["@electrical","@plumbing","@drywall","@paint","@hvac","@floor"]
let annualID = "com.qunsheng.rechecklog.pro_yearly"

func entitled(productID: String, revocationDate: Date?, expirationDate: Date?, now: Date) -> Bool {
    productID == annualID && revocationDate == nil && (expirationDate.map { $0 > now } ?? true)
}

struct Catalog {
    let bundle: Bundle
    let locale: Locale
    init(_ language: String) {
        locale = Locale(identifier:language)
        bundle = Bundle.main.url(forResource: language, withExtension: "lproj").flatMap(Bundle.init(url:)) ?? .main
    }
    func callAsFunction(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: nil, table: nil)
    }
    func field(_ value: String) -> String {
        value.hasPrefix("@") ? self(String(value.dropFirst())) : value
    }
}

enum StateCode: String, Codable, CaseIterable { case verified, reopened, open }
enum Tool: String, Codable, CaseIterable { case pin, arrow, circle }
enum Paper: String, Codable, CaseIterable {
    case letter = "US Letter", a4 = "A4"
    var size: CGSize { self == .letter ? CGSize(width: 612,height: 792) : CGSize(width: 595,height: 842) }
}
struct Mark: Codable, Equatable {
    var kind: Tool
    var a, b: CGPoint
    init(_ kind: Tool, _ a: CGPoint, _ b: CGPoint) {
        func clamp(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(1,max(0,p.x)), y: min(1,max(0,p.y)))
        }
        self.kind = kind
        self.a = clamp(a)
        self.b = clamp(b)
    }
}
struct Photo: Identifiable, Codable, Equatable {
    var id = UUID()
    var time = Date()
    var marks = [Mark]()
}
struct Round: Codable, Equatable {
    var visit: Int
    var time = Date()
    var state: StateCode = .open
    var note = ""
    var photos = [Photo]()
    var hasProof: Bool {
        !photos.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
struct Issue: Identifiable, Codable, Equatable {
    var id = UUID()
    var number: Int
    var title = ""
    var room, trade: String
    var draft = true
    var first: Round
    var history = [Round]()
    var pending: Round?
    var tag: String { String(format: "#%03d", number) }
    var rounds: [Round] { [first] + history }
    var latest: Round { history.last ?? first }
    var state: StateCode { latest.state }
    var verifiedAt: Date? { state == .verified ? latest.time : nil }
    var photos: [Photo] { (rounds + [pending].compactMap { $0 }).flatMap(\.photos) }
    var proof: Round? { pending ?? history.last(where: { !$0.photos.isEmpty }) }
    var locked: Bool { !history.isEmpty }

    mutating func applyCustom(_ custom: String, adding: String) {
        let value = custom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        switch adding {
        case "room": room = value
        case "trade": trade = value
        default: break
        }
    }
}
struct Counts {
    let verified, reopened, open: Int
    var values: [Int] { [verified,reopened,open] }
    var total: Int { verified + reopened + open }
    init(_ items: [Issue]) {
        verified = items.filter { $0.state == .verified }.count
        reopened = items.filter { $0.state == .reopened }.count
        open = items.count - verified - reopened
    }
}
struct Job: Identifiable, Codable, Equatable {
    var id = UUID()
    static func singleLine(_ text: String, limit: Int) -> String {
        let cleaned = text.replacingOccurrences(of: #"[\r\n]+"#,with:" ",options:.regularExpression)
        return String(cleaned.prefix(limit))
    }

    var name: String
    var client = "", address = ""
    var sample = false, archived = false
    var visit = 1
    var rooms = defaultRooms, trades = defaultTrades
    var lastRoom = defaultRooms[0], lastTrade = defaultTrades[0]
    var items = [Issue]()
    var photos: [Photo] { items.flatMap(\.photos) }
    var queue: [Issue] { items.filter { $0.state != .verified } }
    var usedTrades: [String] { trades.filter { t in items.contains { $0.trade == t } } }
    func delta(trade: String, since: Int) -> [Issue] {
        items.filter { $0.trade == trade && $0.latest.visit > since }
    }
    mutating func begin() -> Issue {
        let issue = Issue(number: (items.map(\.number).max() ?? 0) + 1, room: lastRoom,
                          trade: lastTrade, first: Round(visit: visit))
        items.append(issue)
        return issue
    }
    mutating func save(_ issue: Issue) throws {
        guard let index = items.firstIndex(where: { $0.id == issue.id }) else { throw FieldError.invalid }
        let old = items[index]
        guard old.history == issue.history, !old.locked || old.first == issue.first,
              issue.first.photos.count <= 8, (issue.pending?.photos.count ?? 0) <= 8 else { throw FieldError.invalid }
        items[index] = issue
        if !rooms.contains(issue.room) { rooms.append(issue.room) }
        if !trades.contains(issue.trade) { trades.append(issue.trade) }
        lastRoom = issue.room
        lastTrade = issue.trade
    }
    mutating func updatePending(_ id: UUID, _ mutate: (inout Round) -> Void) throws {
        guard !archived, let i = items.firstIndex(where:{ $0.id == id }),
              items[i].state != .verified else { throw FieldError.invalid }
        var round = items[i].pending ?? Round(visit:max(visit,items[i].latest.visit+1))
        mutate(&round)
        guard round.photos.count <= 8 else { throw FieldError.invalid }
        items[i].pending = round
    }
    mutating func resolve(_ id: UUID, _ state: StateCode, recheck: Bool, at date: Date) throws {
        guard let i = items.firstIndex(where: { $0.id == id }) else { throw FieldError.invalid }
        let current = items[i]
        if recheck { visit = max(visit, current.latest.visit + 1) }
        // Quick verification must retain any return evidence already captured.
        var round = current.pending ?? Round(visit:visit)
        visit = max(visit,round.visit)
        round.visit = visit
        round.state = state
        round.time = date
        items[i].pending = nil
        items[i].history.append(round)
        items[i].draft = false
    }
}
struct Ledger: Codable {
    var jobs = [Job]()
    var selected: UUID?
    var usedPreview = false
    var rooms = [String](), trades = [String]()
    var verifiedCount = 0, exported = false, reviewDue = false
    var lastPrompt: Date?
    var current: Job? { jobs.first { $0.id == selected } ?? jobs.first }
    var slotAvailable: Bool { !jobs.contains { !$0.sample && !$0.archived } }
    func canCheck(_ job: Job, pro: Bool) -> Bool { pro || job.sample || !usedPreview }
    mutating func add(_ job: Job, pro: Bool) throws {
        guard job.sample || job.archived || slotAvailable || pro else { throw FieldError.pro }
        guard !jobs.contains(where: { $0.id == job.id }) else { throw FieldError.invalid }
        jobs.append(job)
        selected = job.id
    }
}
enum FieldError: Error { case invalid, pro, media, large, write }
struct Storage {
    let root: URL
    var journal: URL { root.appendingPathComponent("jobs.json") }
    func media(_ job: UUID) -> URL { root.appendingPathComponent("Media/" + job.uuidString) }
    func url(_ job: UUID, _ photo: Photo) -> URL {
        media(job).appendingPathComponent(photo.id.uuidString + ".jpg")
    }
    func put(_ data: Data, job: UUID, photo: Photo) throws {
        try FileManager.default.createDirectory(at: media(job), withIntermediateDirectories: true)
        try data.write(to: url(job,photo), options: .atomic)
    }
    func persist(_ value: Ledger) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: journal, options: .atomic)
    }
    func read() throws -> Ledger {
        try JSONDecoder().decode(Ledger.self, from: Data(contentsOf: journal))
    }
    // Called only after decoding a valid journal, never on a failed read.
    func sweep(_ value: Ledger) {
        let fm = FileManager.default
        // Foundation may enumerate /private/var while the sandbox URL starts
        // with /var. Compare persisted IDs only, never absolute path strings.
        let valid = Set(value.jobs.flatMap { job in job.photos.map { job.id.uuidString + "/" + $0.id.uuidString + ".jpg" } })
        let directory = root.appendingPathComponent("Media")
        guard let files = fm.enumerator(at:directory,includingPropertiesForKeys:nil) else { return }
        for case let file as URL in files where file.pathExtension == "jpg" {
            let parent = file.deletingLastPathComponent().lastPathComponent
            guard UUID(uuidString:parent) != nil, UUID(uuidString:file.deletingPathExtension().lastPathComponent) != nil else { continue }
            if !valid.contains(parent + "/" + file.lastPathComponent) { try? fm.removeItem(at:file) }
        }
    }
}

/// Coalesce keystrokes on the main actor. Explicit flushes cancel the timer
/// before running the latest write, so it cannot replay after a status change.
@MainActor final class DraftWriter {
    private var timer: Task<Void,Never>?
    private var pending: (() -> Bool)?

    func schedule(_ write: @escaping () -> Bool) {
        timer?.cancel()
        pending = write
        timer = Task { [weak self] in
            do { try await Task.sleep(for:.milliseconds(300)) } catch { return }
            self?.flush()
        }
    }

    @discardableResult func flush(replacingWith latest: (() -> Bool)? = nil) -> Bool {
        if let latest { pending = latest }
        timer?.cancel()
        timer = nil
        guard let write = pending else { return true }
        guard write() else { return false }
        pending = nil
        return true
    }

    func cancel() {
        timer?.cancel()
        timer = nil
        pending = nil
    }
}

final class Journal: ObservableObject {
    let disk: Storage
    @Published private(set) var data = Ledger()
    @Published var failure: Error?
    @Published var blocked = false
    var job: Job? { data.current }

    init(root: URL, seed: Bool = true) {
        disk = Storage(root: root)
        do {
            if FileManager.default.fileExists(atPath: disk.journal.path) {
                data = try disk.read()
                disk.sweep(data)
            } else if seed {
                try addSample()
            }
        } catch { blocked = true; failure = error }
    }
    func change(_ body: (inout Ledger) throws -> Void) throws {
        guard !blocked else { throw FieldError.write }
        var copy = data
        try body(&copy)
        try disk.persist(copy)
        data = copy
    }
    func edit(_ id: UUID, _ body: (inout Job) throws -> Void) throws {
        try change { book in
            guard let i = book.jobs.firstIndex(where: { $0.id == id }) else { throw FieldError.invalid }
            try body(&book.jobs[i])
        }
    }
    @discardableResult func run(_ action: () throws -> Void) -> Bool {
        do { try action(); return true } catch { failure = error; return false }
    }
    func resolve(_ id: UUID, job: UUID, state: StateCode, recheck: Bool, pro: Bool, now: Date = Date()) throws {
        try change { book in
            guard let i = book.jobs.firstIndex(where: { $0.id == job }), !book.jobs[i].archived else { throw FieldError.invalid }
            if recheck {
                guard book.canCheck(book.jobs[i],pro: pro) else { throw FieldError.pro }
                if !pro && !book.jobs[i].sample { book.usedPreview = true }
            }
            try book.jobs[i].resolve(id,state,recheck: recheck,at: now)
            if state == .verified && !book.jobs[i].sample {
                book.verifiedCount += 1
                if book.verifiedCount == 5 { book.reviewDue = true }
            }
        }
    }
}
