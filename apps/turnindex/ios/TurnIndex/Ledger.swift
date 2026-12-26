import Foundation

func clockText(_ ms: Int) -> String {
    String(format:"%02d:%02d",ms/60000,ms/1000%60)
}
struct Speaker: Codable, Identifiable, Equatable {
    var id: Int
    var name: String
    var color: Int
}
struct Turn: Codable, Identifiable, Equatable {
    var startMs: Int
    var endMs: Int
    var speaker: Int
    var text = ""
    var pinned = false
    var id: Int { startMs }
    var badge: String { "[" + clockText(startMs) + "]" }
}
struct Rule: Codable, Equatable {
    var wrong: String
    var right: String
}
struct Project: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var audio: String
    var sample: Bool
    var rate: Int
    var frames: Int
    var speakers: [Speaker]
    var turns: [Turn] = []
    var wave = Array(repeating:0,count:112)
    var cursor = 0
    var active = -1
    var voicedEnd = 0
    var pendingWords: [String] = []
    var edited = false
    var duration: Int { (frames*1000+rate-1)/rate }
    var complete: Bool { cursor >= frames }
    func person(_ turn: Turn) -> Speaker { speakers.first { $0.id == turn.speaker } ?? speakers[0] }
    func percentages() -> [Int] {
        let times = speakers.map { s in turns.reduce(0) { $0 + ($1.speaker == s.id ? $1.endMs-$1.startMs : 0) } }
        let total = times.reduce(0,+)
        var elapsed = 0, assigned = 0
        return times.map {
            elapsed += $0
            let through = (elapsed*100+total/2)/max(1,total)
            defer { assigned = through }
            return through-assigned
        }
    }
    mutating func merge(_ from: Int, into to: Int) {
        guard from != to, speakers.contains(where:{$0.id == to}) else { return }
        for i in turns.indices where turns[i].speaker == from { turns[i].speaker = to }
        speakers.removeAll { $0.id == from }
        edited = true
    }
    // Frame offsets and the open interval travel together in every checkpoint.
    mutating func consume(_ pcm: [Float]) {
        let window = rate/50
        precondition(window > 0 && cursor+pcm.count <= frames)
        for pos in stride(from:0,to:pcm.count,by:window) {
            let n = min(window,pcm.count-pos)
            var sum: Double = 0
            for sample in pcm[pos..<pos+n] {
                let x = Double(sample)
                sum += x*x
            }
            let rms = (sum/Double(n)).squareRoot()
            let bin = cursor*wave.count/frames
            wave[bin] = max(wave[bin],Int(min(1,rms*6)*100))
            let start = cursor*1000/rate
            cursor += n
            let end = cursor*1000/rate
            if rms > 0.012 {
                if active < 0 { active = start }
                voicedEnd = end
            }
            if active >= 0 && (end-voicedEnd >= 140 || cursor == frames || end-active >= 15000) {
                if voicedEnd-active >= 100 {
                    turns.append(Turn(startMs:active,endMs:voicedEnd,speaker:speakers[0].id,text:pendingWords.joined(separator:" ")))
                }
                pendingWords.removeAll()
                active = -1
            }
        }
    }
    func quote(_ anonymous: Bool) -> String {
        let quote = turns.first { $0.pinned && !$0.text.isEmpty } ?? turns.first { !$0.text.isEmpty }
        var value = quote?.text ?? turns.first?.badge ?? clockText(duration)
        if anonymous {
            for (index,s) in speakers.enumerated() {
                for name in [s.name]+s.name.split(separator:" ").map(String.init) where !name.isEmpty {
                    value = value.replacingOccurrences(of:name,with:alias(index),options:.caseInsensitive)
                }
            }
            value = value.replacingOccurrences(of:title,with:"…",options:.caseInsensitive)
        }
        return value
    }
    func alias(_ i: Int) -> String { "Speaker " + String(UnicodeScalar(65+i)!) }
    func lines() -> [(String,String)] {
        turns.map { ($0.badge+" "+person($0).name, $0.text) }
    }
    func transcript(markdown: Bool = false) -> String {
        let body = lines().map { header,text in
            (markdown ? "**"+header+"**" : header) + "\n" + text
        }.joined(separator:"\n\n")
        return (markdown ? "# " : "") + title + "\n\n" + body + "\n"
    }
}
struct Library: Codable, Equatable {
    var projects: [Project]
    var rules = [Rule(wrong:"field note",right:"Fieldnote"),Rule(wrong:"at less",right:"Atlas"),Rule(wrong:"kubernets",right:"Kubernetes")]
    var undo: [String:[String]] = [:]
    var first = Date().timeIntervalSince1970
    var last: Double = 0
    var anonymize = true
    var used: Int { projects.filter { !$0.sample }.reduce(0) { $0+$1.duration } }
    func permits(_ ms:Int,pro:Bool) -> Bool { pro || used+ms <= 1_200_000 }
    func review(_ now:Double, completed:Bool, blocked:Bool) -> Bool {
        completed && !blocked && now-first >= 300 && (last == 0 || now-last >= 30*86400)
    }
    mutating func apply(_ id:String?) {
        var prior: [String:[String]] = [:]
        for i in projects.indices where id == nil || projects[i].id == id {
            let old = projects[i].turns.map(\.text)
            for j in projects[i].turns.indices {
                for rule in rules where !rule.wrong.isEmpty {
                    projects[i].turns[j].text = projects[i].turns[j].text.replacingOccurrences(of:rule.wrong,with:rule.right)
                }
            }
            if old != projects[i].turns.map(\.text) {
                prior[projects[i].id] = old
                projects[i].edited = true
            }
        }
        if !prior.isEmpty { undo = prior }
    }
    mutating func restore() {
        for i in projects.indices {
            if let texts = undo[projects[i].id] {
                for j in texts.indices { projects[i].turns[j].text = texts[j] }
            }
        }
        undo.removeAll()
    }
    func save(_ url:URL) throws { try JSONEncoder().encode(self).write(to:url,options:.atomic) }
    static func read(_ url:URL) throws -> Library { try JSONDecoder().decode(Self.self,from:Data(contentsOf:url)) }
}
