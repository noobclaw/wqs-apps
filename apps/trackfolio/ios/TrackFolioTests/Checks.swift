import Foundation
#if canImport(TrackFolio)
    @testable import TrackFolio
#endif

enum Checks {
    struct Violation: Error { let line: Int }
    static func expect(_ value: Bool, line: Int = #line) throws {
        if !value { throw Violation(line: line) }
    }
    static func samplesCheck(_ read: (String) throws -> Data) throws {
        for i in samples.indices {
            var t = try RouteReader.parse(read(samples[i]))
            t.isSample = true
            let a = Analysis(t)
            try expect(abs(a.total - [14600.0, 8400.0, 22100.0][i]) < 12)
            try expect(t.points.count == [451, 271, 451][i])
            try expect(t.marks.count == [6, 3, 0][i])
            if i == 0 {
                try expect(abs(a.gain - 892) < 0.1 && a.duration == 15750)
                try expect(a.steep > 0 && a.fastest > 0)
            }
            if i == 2 { try expect(t.points[1].lat != t.points[0].lat && t.points[1].ele != nil) }
            var edited = t.trim(5...220, keep: true)
            let count = edited.marks.count
            edited.marks.append(Mark(point: edited.points[7], name: "A & B", note: "<ridge>"))
            edited.marks[count].name = "C & D"
            for kml in [false, true] {
                let restored = try RouteReader.parse(edited.export(kml: kml))
                try expect(restored.points == edited.points && restored.marks.last?.name == "C & D")
                try expect(restored.marks.last?.note == "<ridge>")
            }
            edited.marks.removeLast()
            try expect(edited.marks.count == count && t.trim(0...220, keep: false).marks.isEmpty)
            let parts = edited.split(85)
            let joined = parts[0].merge(parts[1])
            try expect(joined.points == edited.points && joined.isSample)
            let back = joined.reverse()
            try expect(
                back.points.first?.lat == joined.points.last?.lat && back.reverse().points == joined.points)
            for kml in [false, true] {
                try expect(try RouteReader.parse(back.export(kml: kml)).points == back.points)
            }
            var user = edited
            user.isSample = false
            try expect(!edited.merge(user).isSample)
        }
    }
    static func formats() throws {
        try offsetTimestamps()
        try emptyPointFields()
        let gpx = """
            <gpx version="1.0"><wpt lat="1" lon="2"><name>hut</name><cmt>tea</cmt></wpt>
            <trk><trkseg><trkpt lat="1" lon="2"/><trkpt lat="0" lon="2"/></trkseg></trk></gpx>
            """
        let a = Analysis(try RouteReader.parse(Data(gpx.utf8)))
        try expect(a.track.marks.first?.note == "tea" && abs(a.total - 111194.927) < 0.1)
        let tcx = """
            <TrainingCenterDatabase><Track>
            <Trackpoint><Time>2026-01-01T00:00:00Z</Time><Position><LatitudeDegrees>-12</LatitudeDegrees>
            <LongitudeDegrees>50</LongitudeDegrees></Position><AltitudeMeters>64</AltitudeMeters></Trackpoint>
            <Trackpoint><Time>2026-01-01T00:00:20Z</Time><Position><LatitudeDegrees>-12.001</LatitudeDegrees>
            <LongitudeDegrees>50</LongitudeDegrees></Position><AltitudeMeters>74</AltitudeMeters></Trackpoint>
            </Track></TrainingCenterDatabase>
            """
        let b = Analysis(try RouteReader.parse(Data(tcx.utf8)))
        try expect(b.duration == 20 && b.gain == 10 && b.track.points.count == 2)
        try expect(abs(b.grade[1] - 8.993) < 0.01 && abs(b.speed[1] - 20.015) < 0.01)
        let zipped = try Archive.pack(["folder/doc.kml": b.track.export(kml: true)])
        try expect(try RouteReader.parse(zipped).points == b.track.points)
        for bad in ["", "<gpx/>", "<gpx><trkpt", "<gpx><trkpt lat='92' lon='3'/></gpx>"] {
            try expect((try? RouteReader.parse(Data(bad.utf8))) == nil)
        }
        let mixed = Track(
            name: "Mixed",
            points: [
                Point(lat: 0.000000023, lon: 12, ele: 0.000003, start: true),
                Point(lat: 1, lon: 1, time: "2026-01-01T12:00:00Z"), Point(lat: 2, lon: 2),
            ])
        for kml in [true, false] {
            let xml = mixed.export(kml: kml)
            try expect(try RouteReader.parse(xml).points == mixed.points)
            if !kml { try expect(!String(decoding: xml, as: UTF8.self).contains("e-")) }
        }
        let profile = [0, 1, -1, 2, 1, 4, 5, 4, 6, 4, 3, 1, 2]
        let points = profile.enumerated().map { Point(lat: 1, lon: Double($0.offset), ele: Double($0.element)) }
        let h = Analysis(Track(name: "A", points: points))
        try expect(h.gain == 6 && h.loss == 5)
        let u = Units(imperial: true)
        try expect(u.length(1000, digits: 6) == "0.621371 mi" && u.altitude(1000) == "3281 ft")
        try expect(Units(imperial: false).length(1000) == "1.0 km")
    }
    static func offsetTimestamps() throws {
        let gpx = """
            <gpx><trk><trkseg>
            <trkpt lat="0" lon="2"><time>2026-01-01T09:00:00+02:00</time></trkpt>
            <trkpt lat="0.001" lon="2"><time>2026-01-01T02:00:20-05:00</time></trkpt>
            </trkseg></trk></gpx>
            """
        let a = Analysis(try RouteReader.parse(Data(gpx.utf8)))
        try expect(a.duration == 20 && abs(a.speed[1] - 20.015) < 0.01)
    }
    static func emptyPointFields() throws {
        let gpx = """
            <gpx><trk><trkseg>
            <trkpt lat="1" lon="2"><ele/><time/></trkpt>
            <trkpt lat="2" lon="2"><ele>64</ele><time>2026-01-01T00:00:20Z</time></trkpt>
            </trkseg></trk></gpx>
            """
        let tcx = """
            <TrainingCenterDatabase><Track>
            <Trackpoint><Time> </Time><Position><LatitudeDegrees>1</LatitudeDegrees>
            <LongitudeDegrees>2</LongitudeDegrees></Position><AltitudeMeters/></Trackpoint>
            <Trackpoint><Position><LatitudeDegrees/><LongitudeDegrees/></Position></Trackpoint>
            <Trackpoint><Time>2026-01-01T00:00:20Z</Time><Position><LatitudeDegrees>2</LatitudeDegrees>
            <LongitudeDegrees>2</LongitudeDegrees></Position><AltitudeMeters>64</AltitudeMeters></Trackpoint>
            </Track></TrainingCenterDatabase>
            """
        let expected = [
            Point(lat: 1, lon: 2, start: true),
            Point(lat: 2, lon: 2, ele: 64, time: "2026-01-01T00:00:20Z"),
        ]
        for xml in [gpx, tcx] {
            try expect(try RouteReader.parse(Data(xml.utf8)).points == expected)
        }
    }
    static func subscription() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let past = now.addingTimeInterval(-1)
        let future = now.addingTimeInterval(1)
        func grants(_ expiry: Date?, revoked: Date? = nil, id: String = Store.productID) -> Bool {
            Store.grantsPro(productID: id, revocationDate: revoked, expirationDate: expiry, now: now)
        }
        try expect(!grants(past))
        try expect(!grants(now))
        try expect(grants(future))
        try expect(grants(nil))
        try expect(!grants(future, revoked: past))
        try expect(!grants(future, id: "other"))
    }
    static func quota() throws {
        var q = Limits(used: 0, installed: 1, active: 300, reviewed: 0)
        for _ in 0..<10 { try expect(!q.complete(success: true, sample: true, pro: false, now: 300000)) }
        try expect(!q.complete(success: false, sample: false, pro: false, now: 300000) && q.used == 0)
        try expect(!q.complete(success: true, sample: false, pro: false, now: 259200))
        q.active = 299
        try expect(!q.complete(success: true, sample: false, pro: true, now: 259201))
        q.active = 300
        try expect(q.complete(success: true, sample: false, pro: false, now: 259201))
        try expect(!q.allowed(false, false) && q.allowed(true, false))
        try expect(!q.complete(success: true, sample: false, pro: false, now: 4000000))
        try expect(!q.complete(success: true, sample: false, pro: true, now: 2851200))
        try expect(q.complete(success: true, sample: false, pro: true, now: 2851201))
    }
    static func persistence(_ root: URL) throws {
        let vault = Vault(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let t = Track(name: "Alps", points: [Point(lat: 1, lon: 1), Point(lat: 2, lon: 3)])
        let data = t.export(kml: false)
        try vault.save(t, raw: data)
        try vault.index([t])
        try expect(try vault.load().first?.points == t.points)
        try Data("bad".utf8).write(to: root.appendingPathComponent("library.json"))
        try expect(try vault.load().count == 1)
        try expect(try Data(contentsOf: root.appendingPathComponent("library.json.bak")) == Data("bad".utf8))
        let archive = try vault.backup()
        try vault.remove(t)
        try expect(try vault.restore(archive, existing: []).first?.id == t.id)
        try expect(try Data(contentsOf: root.appendingPathComponent(t.id + ".raw")) == data)
        try expect(try vault.restore(archive, existing: [t]).count == 1)
        var local = t
        local.name = "Edited"
        try vault.save(local)
        let versions = try vault.restore(archive, existing: [local])
        try expect(versions.count == 2 && versions[0].name == t.name && versions[0].id != t.id)
        try expect(try vault.load().last == local)
        try Vault.exclude(root)
        let excluded = try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        #if os(macOS) || targetEnvironment(simulator)
            // The host sandbox may report false even with the exclusion metadata on disk.
            let metadata = getxattr(root.path, "com.apple.metadata:com_apple_backup_excludeItem", nil, 0, 0, 0)
            try expect(excluded == true || metadata > 0)
        #else
            try expect(excluded == true)
        #endif
    }
    static func benchmark(limit: Double) throws {
        var xml = "<gpx version=\"1.1\"><trk><trkseg>"
        for i in 0..<50000 {
            if i == 25000 { xml += "</trkseg><trkseg>" }
            let stamp = String(format: "%02d:%02d:%02d", i / 3600, i / 60 % 60, i % 60)
            xml +=
                "<trkpt lat=\"46.\(100000+i)\" lon=\"11.01\"><ele>\(1600+i%500)</ele><time>2026-07-01T\(stamp)Z</time></trkpt>"
        }
        let bytes = Data((xml + "</trkseg></trk></gpx>").utf8)
        let begin = ProcessInfo.processInfo.systemUptime
        let a = Analysis(try RouteReader.parse(bytes))
        let seconds = ProcessInfo.processInfo.systemUptime - begin
        print("50,000 GPX points, \(a.visible.count) vertices, \(seconds) s")
        try expect(a.track.points.count == 50000 && a.visible.count < 3000)
        try expect(
            a.track.points[25000].start && a.duration == 49998 && a.gain > 0 && a.loss > 0 && a.total > 5500)
        try expect(seconds < limit)
        try expect(try RouteReader.parse(a.track.export(kml: false)).points == a.track.points)
    }
}
