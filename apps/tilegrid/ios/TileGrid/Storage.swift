import Foundation

struct Storage {
    let file: URL
    var bak: URL { file.appendingPathExtension("bak") }
    func decode(_ data:Data) throws -> Binder {
        let b=try JSONDecoder().decode(Binder.self,from:data)
        guard b.valid else { throw CocoaError(.fileReadCorruptFile) }
        return b
    }
    func recover() -> Binder? {
        for url in [file,bak] {
            if let b=try? decode(Data(contentsOf:url)) { return b }
        }
        return nil
    }
    func write(_ binder:Binder) throws {
        let data=try JSONEncoder().encode(binder)
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        if let old=try? Data(contentsOf:file), (try? decode(old)) != nil {
            try old.write(to:bak,options:.atomic)
        } else if !FileManager.default.fileExists(atPath:bak.path) {
            try data.write(to:bak,options:.atomic)
        }
        try data.write(to:file,options:.atomic)
    }
}
struct Words {
    let lang: String
    private let source: Bundle
    init(_ lang:String) {
        self.lang=lang
        source=Bundle.main.path(forResource:lang,ofType:"lproj").flatMap(Bundle.init(path:)) ?? .main
    }
    func callAsFunction(_ key:String) -> String { source.localizedString(forKey:key,value:key,table:nil) }
    func title(_ r:Room) -> String { r.isSample ? self(r.id) : (r.name.isEmpty ? self("room") : r.name) }
    func area(_ p:Plan,_ unit:Int) -> String {
        area(p.area,unit)
    }
    func area(_ squareInches:Double,_ unit:Int) -> String {
        let amount=squareInches/(unit==2 ? 1550.0031000062 : 144)
        let formatted=String(format:unit==2 ? "%.2f" : "%.1f",locale:Locale(identifier:lang),amount)
        return formatted+(unit==2 ? " m²" : " ft²")
    }
}
