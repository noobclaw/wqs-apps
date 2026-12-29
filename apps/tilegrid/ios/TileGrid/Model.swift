import Foundation

let patterns = ["grid", "half", "third", "diagonal", "herring"]
let shapes = ["rectangle", "ell", "tee", "custom"]
let units = ["feet", "inches", "metric"]
let languages = ["en","zh-Hant","zh-Hans","ja","ko","de","fr","es","pt-BR","it"]
let languageNames = ["English","繁體中文","简体中文","日本語","한국어","Deutsch","Français","Español","Português (Brasil)","Italiano"]
let joints = [1,2,3,4,6,8].map { Double($0)/16 }

enum SubscriptionTerm {
    static func isActive(revocationDate:Date?, expirationDate:Date?, now:Date) -> Bool {
        revocationDate == nil && (expirationDate.map { $0 > now } ?? true)
    }
}

struct P: Codable, Equatable {
    var x, y: Double
    init(_ x: Double,_ y: Double) { self.x=x; self.y=y }
}
struct Hole: Codable, Equatable {
    var name: String
    var x,y,w,h: Double
}
struct Room: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var name = ""
    var isSample = false
    var shape = 0, pattern = 0
    var w = 120.0, h = 96.0, notchW = 48.0, notchH = 40.0
    var vertices = [P(0,0),P(120,0),P(120,96),P(0,96)]
    var holes = [Hole]()
    var l = 12.0, b = 12.0, g = 0.125, depth = 0.375
    var center = true, x = 0.0, y = 0.0
    var waste = 10, perBox = 8, coverage = 0.0, trowel = 1

    var walls: [P] {
        let right = P(w,h), top = P(0,h), base = P(0,0)
        switch shape {
        case 1: return [base,P(w-notchW,0),P(w-notchW,notchH),P(w,notchH),right,top]
        case 2:
            let d = notchW/2
            return [P(d,0),P(w-d,0),P(w-d,notchH),P(w,notchH),right,top,P(0,notchH),P(d,notchH)]
        case 3: return vertices
        default: return [base,P(w,0),right,top]
        }
    }
    var origin: P { P(x+(center ? w/2 : 0), y+(center ? h/2 : 0)) }
    var valid: Bool {
        guard (0...3).contains(shape), (0...4).contains(pattern), (0...2).contains(trowel),
              (1...2400).contains(w), (1...2400).contains(h), (0.25...240).contains(l),
              (0.25...240).contains(b), (0...2).contains(g), (0.01...5).contains(depth),
              abs(x)<=10000, abs(y)<=10000, (0...50).contains(waste),
              (1...10000).contains(perBox), coverage == 0 || (0.01...10000).contains(coverage),
              (w+l+b)*(h+l+b)/((l+g)*(b+g)) <= 50000,
              name.count <= 100, holes.count <= 20, (3...64).contains(vertices.count),
              holes.allSatisfy({ $0.name.count<=60 && $0.x>=0 && $0.y>=0 && $0.w>0 && $0.h>0 && $0.x+$0.w<=w && $0.y+$0.h<=h })
        else { return false }
        if shape==1 || shape==2 { return notchW>0 && notchW<w && notchH>0 && notchH<h }
        if shape != 3 { return true }
        return vertices.map(\.x).min()==0 && vertices.map(\.y).min()==0 &&
            vertices.map(\.x).max()==w && vertices.map(\.y).max()==h && Geometry.simple(vertices)
    }
    static let demos = [
        Room(id:"bath",isSample:true,shape:1,pattern:4,w:148.5,h:120,
             holes:[Hole(name:"tub",x:0,y:90,w:60,h:30),Hole(name:"vanity",x:126.5,y:72,w:22,h:48)],
             l:23.875,b:7.875,x:0.375,y:-0.125),
        Room(id:"kitchen",isSample:true,pattern:1,w:216,h:24,l:6,b:3,perBox:80),
        Room(id:"entry",isSample:true,pattern:3,w:96,h:72)
    ]
}

struct Binder: Codable, Equatable {
    var rooms = Room.demos
    var selected = "bath", unit = 0, lang = "en"
    var room: Room { rooms.first { $0.id==selected } ?? Room() }
    var valid: Bool {
        guard units.indices.contains(unit), languages.contains(lang), rooms.contains(where:{$0.id==selected}),
              Set(rooms.map(\.id)).count==rooms.count else { return false }
        return rooms.allSatisfy { r in
            if !r.valid { return false }
            if !r.isSample { return UUID(uuidString:r.id) != nil }
            guard var demo = Room.demos.first(where:{$0.id==r.id}) else { return false }
            demo.x=r.x; demo.y=r.y; demo.center=r.center
            demo.perBox=r.perBox; demo.coverage=r.coverage; demo.waste=r.waste; demo.trowel=r.trowel
            return demo==r
        }
    }
    func allows(_ pro: Bool) -> Bool {
        let own = rooms.filter { !$0.isSample }
        return pro || (own.count<=1 && own.allSatisfy { $0.pattern<3 && $0.holes.isEmpty })
    }
    mutating func put(_ r: Room) {
        if let n = rooms.firstIndex(where:{$0.id==r.id}) { rooms[n]=r } else { rooms.append(r) }
        selected=r.id
    }
    mutating func remove(_ r: Room) {
        rooms.removeAll { $0.id==r.id }
        if rooms.isEmpty { rooms=[Room()] }
        if r.id==selected { selected=rooms[0].id }
    }
}

enum Measure {
    static func decimal(_ v: Double) -> String {
        String(format:"%.4f",locale:Locale(identifier:"en_US_POSIX"),v)
            .replacingOccurrences(of:"\\.?0+$",with:"",options:.regularExpression)
    }
    static func show(_ v: Double,_ unit: Int) -> String {
        if unit==2 { return decimal(v*25.4)+" mm" }
        let n=Int((abs(v)*16).rounded()), feet = unit==0 ? n/192 : 0
        let inch=n/16-feet*12, f=n%16
        let d=[16,8,4,2,1].first { f%$0==0 }!
        let frac=f==0 ? "" : "\(f/d)/\(16/d)"
        let whole=inch==0 && f>0 ? "" : String(inch)+(f>0 ? "-" : "")
        return (v<0 && n>0 ? "-" : "")+(feet>0 ? "\(feet)' " : "")+whole+frac+"\""
    }
    static func parse(_ input: String,_ unit: Int) -> Double? {
        var s=input.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:",",with:".").replacingOccurrences(of:"′",with:"'")
            .replacingOccurrences(of:"″",with:"\"")
            .replacingOccurrences(of:"’",with:"'").replacingOccurrences(of:"”",with:"\"")
        let sign = s.hasPrefix("-") ? -1.0 : 1.0
        if sign<0 { s.removeFirst() }
        if s.hasSuffix("mm") || s.hasSuffix("cm") {
            let factor=s.hasSuffix("cm") ? 2.54 : 25.4
            return Double(s.dropLast(2).trimmingCharacters(in:.whitespaces)).map { sign*$0/factor }
        }
        if unit==2 && !s.contains("'") && !s.contains("\"") { return Double(s).map { sign*$0/25.4 } }
        if s.hasSuffix("\"") { s.removeLast() }
        var total=0.0
        if let p=s.firstIndex(of:"'") {
            guard let feet=Double(s[..<p]) else { return nil }
            total=feet*12; s=String(s[s.index(after:p)...])
            if s.isEmpty { return sign*total }
        }
        let fields=s.split { $0==" " || $0=="-" }
        guard let last=fields.last, fields.count<=2 else { return nil }
        if fields.count==2 {
            guard let a=Double(fields[0]),last.contains("/") else { return nil }
            total+=a
        }
        let parts=last.split(separator:"/",omittingEmptySubsequences:false)
        guard parts.count<=2,let a=Double(parts[0]),let b=Double(parts.count==2 ? parts[1] : "1"),b>0 else { return nil }
        return sign*(total+a/b)
    }
}

struct ReviewClock: Codable {
    var first: Double
    var active=0.0
    var last: Double?
    func due(_ now: Double) -> Bool {
        now-first>=3*86400 && active>=300 && now-(last ?? first-30*86400)>=30*86400
    }
}
