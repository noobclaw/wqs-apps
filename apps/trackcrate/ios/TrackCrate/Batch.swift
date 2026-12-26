import Foundation

struct Item: Codable,Identifiable {
    var id=UUID()
    var name:String
    var source:String
    var size:Int64
    var tracks:[Track]
    var index=0
    var selected=true
    var failed=false
    var report:Report?
    var track:Track? { tracks.indices.contains(index) ? tracks[index] : nil }
    func input(_ root:URL)->URL { root.appendingPathComponent(source) }
    func result(_ root:URL,_ kind:Kind)->URL {root.appendingPathComponent(id.uuidString+"."+kind.rawValue)}
    static func read(_ url:URL,_ name:String)->Item {
        let tracks=(try? Engine.inspect(url)) ?? []
        return Item(name:name,source:url.lastPathComponent,size:url.size,tracks:tracks,failed:tracks.isEmpty)
    }
}
struct Batch:Codable {
    var items=[Item]()
    var format=Format()
    var prefix="track"
    var used=0
    var left:Int {max(0,3-used)}
    var selection:[Item] {items.filter(\.selected)}
    func save(_ root:URL)throws {
        try JSONEncoder().encode(self).write(to:root.appendingPathComponent("queue.json"),options:.atomic)
    }
    static func load(_ root:URL)throws->Batch {
        try JSONDecoder().decode(Batch.self,from:Data(contentsOf:root.appendingPathComponent("queue.json")))
    }
    func filename(_ i:Int,_ kind:Kind)->String {
        let safe=String(prefix.filter {$0.isLetter || $0.isNumber || "-_".contains($0)}.prefix(48))
        return (safe.isEmpty ? "track" : safe)+String(format:"-%03d.",i+1)+kind.rawValue
    }
    @discardableResult
    mutating func run(_ root:URL,pro:Bool,retry:Bool=false,extractor:(URL,URL,Int,Format)throws->Report=Engine.extract,update:(Batch,Int)->Void={_,_ in})throws->Bool {
        for i in items.indices where items[i].selected && (!retry || items[i].failed) {
            guard pro || left>0 else {return false}
            update(self,i)
            let source=items[i].input(root)
            do {
                let tracks=try Engine.inspect(source)
                items[i].tracks=tracks
                let report=try extractor(source,items[i].result(root,format.kind),items[i].index,format)
                items[i].report=report
                items[i].failed=false
                if !pro {used += 1}
            } catch {
                items[i].failed=true
                items[i].report=nil
            }
            try save(root)
        }
        return true
    }
    func exports(_ root:URL)throws->[URL] {
        let folder=root.appendingPathComponent("Exports").appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        var output=[URL]()
        for (i,item) in items.enumerated() where item.selected {
            guard let report=item.report else {continue}
            let target=folder.appendingPathComponent(filename(i,report.kind))
            try FileManager.default.linkItem(at:item.result(root,report.kind),to:target)
            output.append(target)
        }
        guard !output.isEmpty else {throw Failure.empty}
        return output
    }
    static func shouldReview(elapsed:Double,since:Double,error:Bool,busy:Bool,paywall:Bool)->Bool {
        elapsed>=300 && since>=2592000 && !error && !busy && !paywall
    }
}

// ZIP32 stored entries using a data descriptor so only one block is buffered.
enum Archive {
    static let table = (0..<256).map { n -> UInt32 in
        var x=UInt32(n)
        for _ in 0..<8 {x=(x>>1) ^ (x&1==0 ? 0 : 0xedb88320)}
        return x
    }
    static func zip(_ urls:[URL])throws->URL {
        guard let first=urls.first,urls.count<65535 else {throw Failure.empty}
        let target=first.deletingLastPathComponent().appendingPathComponent("TrackCrate.zip")
        try Data().write(to:target)
        let out=try FileHandle(forWritingTo:target)
        defer {try? out.close()}
        var directory=Data()
        for url in urls {
            let offset=Int64(try out.offset())
            guard offset+url.size+1024<Int64(UInt32.max) else {throw Failure.tooLarge}
            var fields=Data()
            for n in [20,0x808,0,0,33] {fields.word(n)}
            let name=Data(url.lastPathComponent.utf8)
            var local=Data()
            local.long(0x04034b50)
            local.append(fields)
            local.append(Data(count:12))
            local.word(name.count)
            local.word(0)
            local.append(name)
            try out.write(contentsOf:local)
            var crc=UInt32.max
            let file=try FileHandle(forReadingFrom:url)
            defer {try? file.close()}
            while let bytes=try file.read(upToCount:65536), !bytes.isEmpty {
                for b in bytes {crc=(crc>>8)^table[Int((crc^UInt32(b))&255)]}
                try out.write(contentsOf:bytes)
            }
            var descriptor=Data()
            descriptor.long(0x08074b50)
            descriptor.le(~crc)
            descriptor.long(url.size)
            descriptor.long(url.size)
            try out.write(contentsOf:descriptor)
            directory.long(0x02014b50)
            directory.word(20)
            directory.append(fields)
            directory.append(descriptor.dropFirst(4))
            directory.word(name.count)
            directory.append(Data(count:12))
            directory.long(offset)
            directory.append(name)
        }
        let start=Int64(try out.offset())
        guard start+Int64(directory.count)<Int64(UInt32.max) else {throw Failure.tooLarge}
        var end=Data()
        end.long(0x06054b50)
        end.long(0)
        end.word(urls.count)
        end.word(urls.count)
        end.long(Int64(directory.count))
        end.long(start)
        end.word(0)
        try out.write(contentsOf:directory+end)
        return target
    }
}
