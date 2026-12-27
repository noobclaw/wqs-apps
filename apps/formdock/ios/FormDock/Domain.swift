import CoreGraphics
import CryptoKit
import Foundation

enum Failure: Error { case invalid, damaged, verification, locked, limit }

enum Ink: String, Codable, CaseIterable { case black, blue, slate }
enum Kind: String, Codable { case text, date, check, signature, initials }
struct Sample: Codable, Equatable {
    var x, y: CGFloat
}

struct Autograph: Identifiable, Codable, Equatable {
    var id = UUID()
    var kind: Kind
    var ink: Ink
    var strokes: [[Sample]]
    var aspect: CGFloat = 2.5

    var valid: Bool {
        [.signature, .initials].contains(kind) && (0.01...100).contains(aspect) && !strokes.isEmpty
            && strokes.allSatisfy { stroke in
                !stroke.isEmpty && stroke.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) }
            } && strokes.contains { stroke in stroke.contains(where: { point in point != stroke.first }) }
    }
}

struct Profile: Identifiable, Codable, Equatable {
    static let keys = ["fullName", "company", "email", "phone", "address", "title", "tax", "today"]
    var id = UUID()
    var name: String
    var values: [String: String] = [:]
    var custom: [String: String] = [:]
}

struct Vault: Codable, Equatable {
    var version = 1
    var profiles: [Profile]
    var signatures: [Autograph] = []

    func validate() throws {
        guard version == 1, !profiles.isEmpty,
            Set(profiles.map(\.id)).count == profiles.count,
            Set(signatures.map(\.id)).count == signatures.count,
            signatures.allSatisfy(\.valid),
            profiles.allSatisfy({ p in
                !p.name.trimmed.isEmpty && Set(p.values.keys).isSubset(of: Profile.keys.dropLast())
                    && p.custom.keys.allSatisfy { !$0.trimmed.isEmpty }
            })
        else { throw Failure.invalid }
    }

    func save(to file: URL) throws {
        try validate()
        try Disk.save(self, to: file)
    }

    static func restore(_ bytes: Data, to file: URL) throws -> Vault {
        let candidate = try JSONDecoder().decode(Self.self, from: bytes)
        try candidate.save(to: file)
        return candidate
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct Field: Identifiable, Codable, Equatable {
    var id = UUID()
    var page: Int
    var kind: Kind
    var value = ""
    var autograph: Autograph?
    var xNorm: CGFloat = 0.1
    var yNorm: CGFloat = 0.45
    var wNorm: CGFloat = 0.5
    var hNorm: CGFloat = 0.06
    var reused = false

    func rect(in size: CGSize) -> CGRect {
        let origin = CGPoint(x: xNorm * size.width, y: yNorm * size.height)
        let dimensions = CGSize(width: wNorm * size.width, height: hNorm * size.height)
        return CGRect(origin: origin, size: dimensions)
    }

    mutating func move(dx: CGFloat, dy: CGFloat, resize: Bool) {
        if resize {
            wNorm = min(1 - xNorm, max(0.025, wNorm + dx))
            hNorm = min(1 - yNorm, max(0.012, hNorm + dy))
        } else {
            xNorm = max(0, min(1 - wNorm, xNorm + dx))
            yNorm = max(0, min(1 - hNorm, yNorm + dy))
        }
    }
}

enum PageState: String { case signed, filled, blank }
struct Inspection {
    let states: [PageState]
    var blankPages: [Int] { states.indices.compactMap { states[$0] == .blank ? $0 + 1 : nil } }
    var filledPages: Int { states.count - blankPages.count }
    var hasSignature: Bool { states.contains(.signed) }
    var ready: Bool { hasSignature && !states.contains(.blank) }

    init(count: Int, fields: [Field]) {
        var pages = Array(repeating: PageState.blank, count: count)
        for item in fields where pages.indices.contains(item.page) {
            if item.autograph != nil {
                pages[item.page] = .signed
            } else if pages[item.page] == .blank {
                pages[item.page] = .filled
            }
        }
        states = pages
    }
}

struct Draft: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var count: Int
    var sha256: String
    var hasDigitalSignature: Bool
    var fields: [Field] = []
    var updated = Date()
    var verified = false
    var page = 0
    var demo = false
    var inspection: Inspection { Inspection(count: count, fields: fields) }
    var status: String { verified && inspection.hasSignature ? "signed" : inspection.ready ? "ready" : "needs" }

    mutating func duplicate(_ item: Field, pages: [Int]) {
        for target in Set(pages).sorted() where target != item.page && (0..<count).contains(target) {
            var copy = item
            copy.id = UUID()
            copy.page = target
            fields.append(copy)
        }
    }
}

struct Ledger: Codable, Equatable {
    var exports: Set<UUID> = []
    var firstLaunch = Date()
    var lastPrompt: Date?
    var successes = 0
    var remaining: Int { max(0, 2 - exports.count) }

    func allowed(_ id: UUID, pro: Bool) -> Bool {
        pro || remaining > 0 || exports.contains(id)
    }

    mutating func record(_ id: UUID, pro: Bool, file: URL, verify: () throws -> Void) throws {
        guard allowed(id, pro: pro) else { throw Failure.limit }
        try verify()
        var next = self
        next.exports.insert(id)
        next.successes += 1
        try Disk.save(next, to: file)
        self = next
    }

    func shouldAsk(now: Date, success: Bool, paywall: Bool) -> Bool {
        success && !paywall && successes >= 2 && now.timeIntervalSince(firstLaunch) >= 300
            && now.timeIntervalSince(lastPrompt ?? .distantPast) >= 30 * 86400
    }
}

enum Disk {
    static func sweepTemporaryFiles(in folder: URL = FileManager.default.temporaryDirectory) {
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-86400)
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        else { return }
        for item in items where UUID(uuidString: item.lastPathComponent) != nil {
            guard let modified = try? item.resourceValues(forKeys: keys).contentModificationDate,
                modified < cutoff else { continue }
            try? fm.removeItem(at: item)
        }
    }

    // The picker imports as a copy. Never unlink an external document or a saved original.
    static func removeInboxCopy(_ url: URL) {
        let fm = FileManager.default
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
        let inbox = URL.documentsDirectory.appendingPathComponent("Inbox").resolvingSymlinksInPath().path
        let temp = fm.temporaryDirectory.resolvingSymlinksInPath().path
        guard url.isFileURL, parent == inbox || parent == temp || parent.hasPrefix(temp + "/") else { return }
        try? fm.removeItem(at: url)
    }

    static func save<T: Encodable>(_ value: T, to url: URL) throws {
        let data = try JSONEncoder().encode(value)
        #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
            try data.write(to: url, options: .atomic)
        #endif
    }

    static func load<T: Decodable>(_ type: T.Type, _ file: URL) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: file))
    }

    static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func protect(_ data: Data, at file: URL) throws {
        try data.write(to: file, options: .withoutOverwriting)
        do {
            try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: file.path)
            guard try Data(contentsOf: file, options: .mappedIfSafe) == data else { throw Failure.damaged }
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    static func source(_ file: URL, _ draft: Draft) throws -> Data {
        let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
        guard digest(bytes) == draft.sha256 else { throw Failure.damaged }
        return bytes
    }
}
