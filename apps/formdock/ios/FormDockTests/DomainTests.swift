import CoreGraphics
import Foundation

#if canImport(XCTest)
    import XCTest
    @testable import FormDock
    final class DomainTests: XCTestCase {
        func testFLD01And02() throws { try Checks.fields() }
        func testDAT01And02() throws { try Checks.storage() }
        func testCHK01() throws { try Checks.inspection() }
        func testIAP01() throws { try Checks.quota() }
        func testREV01() throws { try Checks.review() }
    }
#endif

enum Checks {
    struct Mismatch: Error { let line: UInt }
    static func check(_ test: @autoclosure () throws -> Bool, line: UInt = #line) throws {
        if try !test() { throw Mismatch(line: line) }
    }
    static func temp() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }
    static let signature = Autograph(
        kind: .initials, ink: .slate,
        strokes: [
            [Sample(x: 0.1, y: 0.2), Sample(x: 0.5, y: 1), Sample(x: 0.75, y: 0.34)]
        ])
    static var draft: Draft { Draft(name: "lease.pdf", count: 5, sha256: "", hasDigitalSignature: false) }
    static let profiles = [
        Profile(name: "Personal", values: ["fullName": "Zoë"]),
        Profile(name: "Business", custom: ["Office": "北區"]),
    ]
    static func fields() throws {
        var text = Field(page: 0, kind: .text, value: profiles[1].custom["Office"]!, reused: true)
        text.move(dx: 4, dy: -2, resize: false)
        try check(text.xNorm == 1 - text.wNorm && text.yNorm == 0)
        text.move(dx: -0.2, dy: 0.2, resize: true)
        try check(text.wNorm == 0.3 && text.hNorm == 0.26)
        text.value = "新"
        try check(profiles[1].custom["Office"] == "北區")
        var d = draft
        for kind: Kind in [.text, .date, .initials, .signature, .check] {
            var sign = signature
            sign.kind = kind
            let f = Field(
                page: 0, kind: kind, value: "é", autograph: [.initials, .signature].contains(kind) ? sign : nil)
            d.fields = [f]
            d.duplicate(f, pages: [0, 0, 1, 3, 4, 3, -1, 5])
            try check(d.fields.map(\.page) == [0, 1, 3, 4])
            try check(
                d.fields.allSatisfy {
                    $0.rect(in: CGSize(width: 500, height: 900)) == f.rect(in: CGSize(width: 500, height: 900))
                })
            try check(Set(d.fields.map(\.id)).count == 4)
            d.fields = [f]
            d.duplicate(f, pages: Array(0..<5))
            try check(d.fields.count == 5 && d.fields[0] == f)
            d.fields.removeFirst()
            try check(!d.fields.contains(f))
        }
    }

    static func storage() throws {
        let root = try temp()
        defer { try? FileManager.default.removeItem(at: root) }
        let expired = root.appendingPathComponent(UUID().uuidString)
        let recent = root.appendingPathComponent(UUID().uuidString)
        let fm = FileManager.default
        for folder in [expired, recent] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
            try Data("private".utf8).write(to: folder.appendingPathComponent("FormDock-Vault.json"))
        }
        try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-90000)], ofItemAtPath: expired.path)
        Disk.sweepTemporaryFiles(in: root)
        try check(!fm.fileExists(atPath: expired.path) && fm.fileExists(atPath: recent.path))
        let file = root.appendingPathComponent("vault.json")
        let vault = Vault(profiles: profiles, signatures: [signature])
        try vault.save(to: file)
        let data = try Data(contentsOf: file)
        try FileManager.default.removeItem(at: file)
        try check(try Vault.restore(data, to: file) == vault)
        var invalid = vault
        invalid.signatures[0].strokes[0][0].x = 1.5
        var duplicate = vault
        duplicate.profiles.append(profiles[0])
        for broken in [Data("[".utf8), try JSONEncoder().encode(invalid), try JSONEncoder().encode(duplicate)] {
            let before = try Data(contentsOf: file)
            try check((try? Vault.restore(broken, to: file)) == nil)
            try check(try Data(contentsOf: file) == before)
        }
        var d = draft
        let source = root.appendingPathComponent("protected")
        try Disk.protect(data, at: source)
        d.sha256 = Disk.digest(data)
        try check((try? Disk.protect(Data(), at: source)) == nil)
        try check(try Disk.source(source, d) == data)
        for f in [
            Field(page: 0, kind: .text, value: "Émilie"), Field(page: 1, kind: .initials, autograph: signature),
            Field(page: 2, kind: .check),
        ] {
            d.fields.append(f)
            d.fields[d.fields.count - 1].move(dx: 0.11, dy: 0.13, resize: false)
            let draftFile = root.appendingPathComponent("lease.draft")
            try Disk.save(d, to: draftFile)
            try check(try Disk.load(Draft.self, draftFile) == d)
        }
    }

    static func inspection() throws {
        var fields = (0..<3).map { Field(page: $0, kind: .text, value: "Test") }
        let result = Inspection(count: 4, fields: fields)
        try check(result.filledPages == 3 && result.blankPages == [4] && !result.hasSignature && !result.ready)
        fields.append(Field(page: 3, kind: .initials, autograph: signature))
        try check(Inspection(count: 4, fields: fields).ready)
    }

    static func quota() throws {
        let root = try temp()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("ledger")
        var ledger = Ledger()
        let first = UUID()
        let second = UUID()
        let third = UUID()
        do { try ledger.record(first, pro: false, file: file) { throw Failure.verification } } catch Failure
            .verification
        {}
        try check(ledger.remaining == 2)
        for id in [first, first, second, first] { try ledger.record(id, pro: false, file: file) {} }
        ledger = try Disk.load(Ledger.self, file)
        try check(ledger.remaining == 0 && ledger.exports.count == 2 && ledger.allowed(first, pro: false))
        var invoked = false
        do { try ledger.record(third, pro: false, file: file) { invoked = true } } catch Failure.limit {}
        try check(!invoked && !ledger.allowed(third, pro: false))
        try ledger.record(third, pro: true, file: file) { invoked = true }
        try check(invoked)
    }
    static func review() throws {
        let now = Date()
        var ledger = Ledger(firstLaunch: now.addingTimeInterval(-299), successes: 2)
        try check(!ledger.shouldAsk(now: now, success: true, paywall: false))
        ledger.firstLaunch = now.addingTimeInterval(-301)
        try check(!ledger.shouldAsk(now: now, success: false, paywall: false))
        try check(!ledger.shouldAsk(now: now, success: true, paywall: true))
        try check(ledger.shouldAsk(now: now, success: true, paywall: false))
        ledger.lastPrompt = now
        try check(!ledger.shouldAsk(now: now.addingTimeInterval(29 * 86400), success: true, paywall: false))
        try check(ledger.shouldAsk(now: now.addingTimeInterval(30 * 86400), success: true, paywall: false))
    }
}
