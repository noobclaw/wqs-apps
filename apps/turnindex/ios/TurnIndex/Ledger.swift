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
struct Rule: Codable, Equatable, Identifiable {
    var id = UUID()
    init(wrong:String,right:String) { self.wrong = wrong; self.right = right }
    init(from decoder:Decoder) throws {
        let values = try decoder.container(keyedBy:CodingKeys.self)
        id = try values.decodeIfPresent(UUID.self,forKey:.id) ?? UUID()
        wrong = try values.decode(String.self,forKey:.wrong)
        right = try values.decode(String.self,forKey:.right)
    }
    var wrong: String
    var right: String
}
// Running means keep checkpoints small even when a turn spans multiple chunks.
struct Voice: Codable, Equatable {
    var pitch = 0.0
    var brightness = 0.0
    var count = 0
    mutating func include(_ voice:Voice) {
        guard voice.count > 0 else { return }
        count += 1
        pitch += (voice.pitch-pitch)/Double(count)
        brightness += (voice.brightness-brightness)/Double(count)
    }
    func distance(_ other:Voice) -> Double {
        hypot(pitch-other.pitch,0.4*(brightness-other.brightness))
    }
    // Normalized autocorrelation on ~4 kHz samples. Pick the first strong
    // local maximum to avoid mistaking a multiple of the period for F0.
    static func measure(_ samples:ArraySlice<Float>, rate:Int) -> Voice {
        let step = max(1,rate/4000)
        let hz = Double(rate)/Double(step)
        let x = stride(from:samples.startIndex,to:samples.endIndex,by:step).map { Double(samples[$0]) }
        guard x.count >= 16 else { return Voice() }
        var energy = 0.0, high = 0.0
        for j in 1..<x.count {
            energy += x[j]*x[j]
            let d = x[j]-x[j-1]
            high += d*d
        }
        var previous = 0.0, peak = 0.0
        let lo = max(2,Int(hz/450))
        let hi = min(x.count*2/3,Int(hz/75))
        guard lo <= hi else { return Voice() }
        for lag in lo...hi {
            var a = 0.0, b = 0.0, cross = 0.0
            for j in lag..<x.count {
                a += x[j]*x[j]
                b += x[j-lag]*x[j-lag]
                cross += x[j]*x[j-lag]
            }
            let correlation = cross/max(1e-15,sqrt(a*b))
            if peak > 0.75 && peak > previous && peak >= correlation {
                return Voice(pitch:log2(hz/Double(lag-1)),brightness:sqrt(high/max(energy,1e-15)),count:1)
            }
            previous = peak
            peak = correlation
        }
        return Voice()
    }
}
struct Analysis: Codable, Equatable {
    var noise = 0.0003
    var peak = 0.0
    var onset = Voice()
    var voice = Voice()
    var centers: [Int:Voice] = [:]
    mutating func classify(_ fallback:Int) -> Int {
        guard voice.count > 0 else { return fallback }
        let nearest = centers.keys.sorted().min { centers[$0]!.distance(voice) < centers[$1]!.distance(voice) }
        let id:Int
        if let nearest, centers.count >= 4 || centers[nearest]!.distance(voice) < 0.32 {
            id = nearest
        } else { id = (0..<4).first { centers[$0] == nil } ?? fallback }
        centers[id,default:Voice()].include(voice)
        return id
    }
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
    var analysis: Analysis?
    var workingAudio: String?
    var speakerLabel: String?
    var speechNotice: String?
    mutating func editSpeaker(_ id:Int,_ edit:(inout Speaker)->Void) {
        guard let i = speakers.firstIndex(where:{ $0.id == id }) else { return }
        edit(&speakers[i])
    }
    mutating func editTurn(_ id:Int,_ edit:(inout Turn)->Void) {
        guard let i = turns.firstIndex(where:{ $0.id == id }) else { return }
        edit(&turns[i])
    }
    func percentage(_ speaker:Speaker) -> Int {
        guard let i = speakers.firstIndex(where:{ $0.id == speaker.id }) else { return 0 }
        return percentages()[i]
    }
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
        guard from != to, speakers.contains(where:{$0.id == from}), speakers.contains(where:{$0.id == to}) else { return }
        for i in turns.indices where turns[i].speaker == from { turns[i].speaker = to }
        speakers.removeAll { $0.id == from }
        if let old = analysis?.centers.removeValue(forKey:from) {
            analysis?.centers[to,default:Voice()].include(old)
        }
        edited = true
    }
    private mutating func closeTurn(_ state:inout Analysis) {
        guard active >= 0 else { return }
        if voicedEnd-active >= 100 || !pendingWords.isEmpty {
            let id = state.classify(speakers.first?.id ?? 0)
            if !speakers.contains(where:{ $0.id == id }) {
                speakers.append(Speaker(id:id,name:(speakerLabel ?? "Speaker")+" "+String(id+1),color:id))
            }
            turns.append(Turn(startMs:active,endMs:voicedEnd,speaker:id,text:pendingWords.joined(separator:" ")))
        }
        pendingWords.removeAll()
        active = -1
        state.voice = Voice()
        state.onset = Voice()
        state.peak = 0
    }
    mutating func consume(_ pcm:[Float], eof:Bool = false) {
        var state = analysis ?? Analysis()
        let window = rate/50
        precondition(window > 0 && cursor+pcm.count <= frames)
        for pos in stride(from:0,to:pcm.count,by:window) {
            let n = min(window,pcm.count-pos)
            let samples = pcm[pos..<pos+n]
            var sum = 0.0
            for sample in samples { sum += Double(sample)*Double(sample) }
            let rms = sqrt(sum/Double(n))
            let bin = cursor*wave.count/frames
            wave[bin] = max(wave[bin],Int(min(1,rms*6)*100))
            let start = cursor*1000/rate
            cursor += n
            let end = cursor*1000/rate
            // Track background during pauses. A relative gate trims fading
            // tails of loud speech without imposing that gate on quiet voices.
            let feature = rms > 0.0005 ? Voice.measure(samples,rate:rate) : Voice()
            let gate = max(0.0005,state.noise*(feature.count > 0 ? 1.6 : 2.8))
            if rms <= gate || (active < 0 && feature.count == 0) {
                state.noise += (rms-state.noise)*(rms > gate ? 0.25 : 0.08)
            } else if rms > min(0.012,state.peak*0.15) || start-voicedEnd >= 180 {
                if active >= 0 && start-voicedEnd >= 180 && state.onset.count > 0 &&
                    feature.count > 0 && abs(feature.pitch-state.onset.pitch) > 0.14 {
                    closeTurn(&state)
                }
                if active < 0 { active = start }
                if state.onset.count == 0 { state.onset = feature }
                state.voice.include(feature)
                state.peak = max(state.peak,rms)
                voicedEnd = end
            }
            if active >= 0 && (end-voicedEnd >= 450 || end-active >= 15000) { closeTurn(&state) }
        }
        if eof { frames = cursor }
        if complete {
            closeTurn(&state)
            let used = Set(turns.map(\.speaker))
            speakers = used.isEmpty ? Array(speakers.prefix(1)) : speakers.filter { used.contains($0.id) }
        }
        analysis = state
    }
    mutating func addWord(_ text:String, at start:Int, length:Int) {
        let ms = min(max(0,start),max(0,duration-1))
        let limit = active >= 0 ? min(active,duration) : duration
        let end = min(limit,ms+max(1,length))
        if active >= 0 && ms >= active-80 {
            pendingWords.append(text)
        } else if let i = turns.lastIndex(where:{ $0.startMs <= ms+80 && $0.endMs >= ms-80 }) {
            let next = i+1 < turns.count ? turns[i+1].startMs : limit
            turns[i].endMs = max(turns[i].endMs,min(end,next))
            turns[i].text += (turns[i].text.isEmpty ? "" : " ")+text
        } else {
            let i = turns.firstIndex { $0.startMs > ms } ?? turns.endIndex
            let next = i < turns.count ? turns[i].startMs : limit
            let id = i > 0 ? turns[i-1].speaker : (speakers.first?.id ?? 0)
            turns.insert(Turn(startMs:ms,endMs:min(end,next),speaker:id,text:text),at:i)
        }
    }
    func quote(_ anonymous: Bool) -> String {
        let quote = turns.first { $0.pinned && !$0.text.isEmpty } ?? turns.first { !$0.text.isEmpty }
        var value = quote?.text ?? turns.first?.badge ?? clockText(duration)
        if anonymous {
            var names = [String:String]()
            for (index,s) in speakers.enumerated() {
                for name in [s.name]+s.name.split(separator:" ").map(String.init)
                    where name.contains(where: { $0.isLetter }) {
                    names[name.lowercased()] = alias(index)
                }
            }
            if !title.isEmpty { names[title.lowercased()] = "…" }
            let alternatives = names.keys.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern).joined(separator:"|")
            if !names.isEmpty, let regex = try? NSRegularExpression(pattern:#"(?i)(?<![\p{L}\p{N}_])("#+alternatives+#")(?![\p{L}\p{N}_])"#) {
                let original = value as NSString
                for match in regex.matches(in:value,range:NSRange(location:0,length:original.length)).reversed() {
                    let key = original.substring(with:match.range).lowercased()
                    value = (value as NSString).replacingCharacters(in:match.range,with:names[key] ?? "…")
                }
            }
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
    var deletedUsage: Int?
    mutating func delete(_ id:String) {
        guard let item = projects.first(where:{ $0.id == id && !$0.sample }) else { return }
        deletedUsage = (deletedUsage ?? 0)+item.duration
        projects.removeAll { $0.id == id }
        undo[id] = nil
    }
    mutating func removeRule(_ id:UUID) { rules.removeAll { $0.id == id } }
    mutating func editProject(_ id:String,selected:String,_ change:(inout Project)->Void) {
        guard id == selected, let i = projects.firstIndex(where:{ $0.id == id }) else { return }
        change(&projects[i])
        projects[i].edited = true
    }
    var used: Int { (deletedUsage ?? 0)+projects.filter { !$0.sample }.reduce(0) { $0+$1.duration } }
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
                for j in texts.indices where projects[i].turns.indices.contains(j) { projects[i].turns[j].text = texts[j] }
            }
        }
        undo.removeAll()
    }
    func save(_ url:URL) throws { try JSONEncoder().encode(self).write(to:url,options:.atomic) }
    static func recover(_ url:URL,fresh:Library) throws -> Library {
        if FileManager.default.fileExists(atPath:url.path) {
            do {
                let saved = try read(url)
                if !saved.projects.isEmpty && saved.projects.allSatisfy({ p in
                    guard (1000...384000).contains(p.rate), p.frames > 0, p.frames < Int.max/1001,
                          (0...p.frames).contains(p.cursor), !p.wave.isEmpty, !p.speakers.isEmpty,
                          p.speakers.allSatisfy({ (0...3).contains($0.color) }),
                          p.turns.allSatisfy({ $0.startMs >= 0 && $0.endMs > $0.startMs && $0.endMs <= p.duration })
                    else { return false }
                    return [p.audio,p.workingAudio,p.id].compactMap { $0 }.allSatisfy {
                        !$0.isEmpty && !$0.contains("/") && $0 != ".." && $0 != "."
                    }
                }) { return saved }
            } catch is DecodingError {}
            let backup = url.appendingPathExtension("bak")
            if FileManager.default.fileExists(atPath:backup.path) {
                try FileManager.default.moveItem(at:backup,to:backup.appendingPathExtension(UUID().uuidString))
            }
            try FileManager.default.moveItem(at:url,to:backup)
        }
        try fresh.save(url)
        return fresh
    }
    static func read(_ url:URL) throws -> Library { try JSONDecoder().decode(Self.self,from:Data(contentsOf:url)) }
}
