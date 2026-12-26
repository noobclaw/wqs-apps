import Foundation

private extension Data {
    mutating func u16(_ x:Int) { append(UInt8(truncatingIfNeeded:x)); append(UInt8(truncatingIfNeeded:x>>8)) }
    mutating func u32(_ x:Int) { u16(x); u16(x>>16) }
    var crc: Int {
        var value = UInt32.max
        for b in self {
            value ^= UInt32(b)
            for _ in 0..<8 { value = (value>>1) ^ (value&1 == 1 ? 0xedb88320 : 0) }
        }
        return Int(~value)
    }
}
enum Export {
    // ZIP method 0 (stored), UTF-8 member names and standard central directory.
    static func archive(_ files: [(String,Data)]) -> Data {
        var out = Data(), directory = Data()
        for (name,bytes) in files {
            let path = Data(name.utf8), offset = out.count
            var header = Data()
            for field in [20,2048,0,0,33] { header.u16(field) }
            header.u32(bytes.crc)
            header.u32(bytes.count); header.u32(bytes.count)
            header.u16(path.count); header.u16(0)
            out.u32(0x04034b50); out.append(header); out.append(path); out.append(bytes)
            directory.u32(0x02014b50); directory.u16(20); directory.append(header)
            directory.append(Data(repeating:0,count:10))
            directory.u32(offset); directory.append(path)
        }
        let offset = out.count
        out.append(directory)
        out.u32(0x06054b50); out.u32(0); out.u16(files.count); out.u16(files.count)
        out.u32(directory.count); out.u32(offset); out.u16(0)
        return out
    }
    static func docx(_ p:Project) -> Data {
        let types = #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>"#
        let rels = #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>"#
        func paragraph(_ value:String,_ bold:Bool) -> String {
            let text = value.unicodeScalars.filter { $0.value >= 32 || [9,10,13].contains($0.value) }
            let escaped = String(text).replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\n",with:"</w:t><w:br/><w:t>")
            return "<w:p><w:r>" + (bold ? "<w:rPr><w:b/></w:rPr>" : "") + "<w:t xml:space=\"preserve\">"+escaped+"</w:t></w:r></w:p>"
        }
        var xml = #"<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>"# + paragraph(p.title,true)
        for (header,text) in p.lines() { xml += paragraph(header,true)+paragraph(text,false) }
        xml += "</w:body></w:document>"
        return archive([("[Content_Types].xml",Data(types.utf8)),("_rels/.rels",Data(rels.utf8)),("word/document.xml",Data(xml.utf8))])
    }
    static func backup(_ projects:[Project],rules:[Rule]) throws -> Data {
        var files = [("metadata.json",try JSONEncoder().encode(rules))]
        for p in projects {
            files.append((p.id+".json",try JSONEncoder().encode(p)))
            files.append((p.id+".txt",Data(p.transcript().utf8)))
        }
        return archive(files)
    }
}
