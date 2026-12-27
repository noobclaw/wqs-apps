import Foundation
#if canImport(AVFoundation)
import AVFoundation
import CoreText
#endif

@main struct Smoke {
    #if canImport(AVFoundation)
    static func makeStereo(_ url:URL) throws {
        let writer = try AVAudioFile(forWriting:url,settings:[
            AVFormatIDKey:kAudioFormatLinearPCM, AVSampleRateKey:44100,
            AVNumberOfChannelsKey:2, AVLinearPCMBitDepthKey:16, AVLinearPCMIsFloatKey:false, AVLinearPCMIsBigEndianKey:false
        ])
        let b = AVAudioPCMBuffer(pcmFormat:writer.processingFormat,frameCapacity:4410)!
        b.frameLength = 4410
        for i in 0..<4410 {
            b.floatChannelData![0][i] = 0
            b.floatChannelData![1][i] = Float(0.25*sin(2*Double.pi*130*Double(i)/44100))
        }
        for _ in 0..<213 { try writer.write(from:b) }
    }
    static func stereoImport(_ root:URL) async throws {
        let url = root.appendingPathComponent("memo.caf")
        try makeStereo(url)
        let original = try Data(contentsOf:url)
        let imported = try LocalAudio.copy(url,to:root)
        let playback = root.appendingPathComponent(imported.audio)
        let stored = try Data(contentsOf:playback)
        precondition(stored == original && imported.rate == 16000 && imported.duration > 21000)
        let file = try AVAudioFile(forReading:root.appendingPathComponent(imported.workingAudio!))
        precondition(file.processingFormat.channelCount == 1 && file.length == imported.frames)
        let partial = try await LocalAudio.chunk(imported,url:playback,recognize:false)
        precondition(!partial.complete && partial.active >= 0)
        var final = try await LocalAudio.chunk(partial,url:playback,recognize:false)
        precondition(final.complete && final.cursor == imported.frames && final.active == -1 && final.turns.count >= 2)
        var estimate = partial
        estimate.frames += 777
        let short = try await LocalAudio.chunk(estimate,url:playback,recognize:false)
        precondition(short.complete && short.frames == imported.frames && short.turns == final.turns)
        final.frames += 1
        final.active = final.duration-250
        final.voicedEnd = final.duration-1
        let empty = try await LocalAudio.chunk(final,url:playback,recognize:false)
        precondition(empty.complete && empty.frames == imported.frames && empty.active == -1 && empty.turns.count == final.turns.count+1)
        precondition(LocalAudio.status(.denied,available:true).notice == "speech_denied")
        precondition(LocalAudio.status(.restricted,available:false).notice == "speech_restricted")
        precondition(LocalAudio.status(.authorized,available:false).notice == "speech_offline")
        precondition(LocalAudio.status(.authorized,available:true) == .authorized)
        let jp = Locale(identifier:"ja_JP")
        precondition(LocalAudio.locale("ja",supported:[jp]) == jp && LocalAudio.locale("ja",supported:[]) == .current)
        var sizes = [Int]()
        let source = (0..<9000).map { Float($0) }
        LocalAudio.slices(source) { slice in
            precondition(slice.format.sampleRate == 16000 && slice.format.channelCount == 1)
            precondition(slice.floatChannelData![0][0] == Float(sizes.count*4096))
            sizes.append(Int(slice.frameLength))
        }
        precondition(sizes == [4096,4096,808])
        print("Stereo 44.1 kHz PCM import reached 100%, including short and empty EOF recovery")
    }
    #endif
    static func acousticRegression() throws {
        func tone(_ hz:Double) -> [Float] {
            (0..<9600).map { Float(0.004*sin(2*Double.pi*hz*Double($0)/16000)) }
        }
        let low = tone(130), high = tone(260)
        let pause = [Float](repeating:0,count:8000)
        let pcm = low+pause+high+pause+low
        var p = Project(id:"test",title:"memo",audio:"test.wav",sample:false,rate:16000,frames:pcm.count,
                        speakers:[Speaker(id:0,name:"Speaker 1",color:0)])
        let initial = p
        p.consume(pcm)
        precondition(p.speakers.count == 2 && p.turns.map(\.speaker) == [0,1,0])
        var split = initial
        for i in stride(from:0,to:pcm.count,by:3200) {
            split.consume(Array(pcm[i..<min(pcm.count,i+3200)]))
            split = try JSONDecoder().decode(Project.self,from:JSONEncoder().encode(split))
        }
        precondition(split == p)
        var one = initial
        let quiet = low+Array(pause.prefix(4000))+low
        one.frames = quiet.count
        one.consume(quiet)
        precondition(one.turns.count == 1 && one.speakers.count == 1)
        var blank = initial
        blank.consume(pause)
        blank.addWord("hello",at:120,length:190)
        precondition(blank.turns == [Turn(startMs:120,endMs:310,speaker:0,text:"hello")])
        p.turns[0].text = "Speaker 1 has 10 minutes"
        precondition(p.quote(true) == "Speaker A has 10 minutes")
        p.merge(1,into:0)
        p.editSpeaker(1) { $0.name = "stale" }
        p.editTurn(99999) { $0.text = "stale" }
        precondition(p.speakers.count == 1 && p.speakers[0].name == "Speaker 1")
        var library = Library(projects:[p])
        let id = library.rules[0].id
        library.removeRule(id)
        library.removeRule(id)
        precondition(library.rules.count == 2)
        library.editProject(p.id,selected:"other") { $0.editTurn(0) { $0.text = "stale" } }
        precondition(library.projects[0] == p)
        library.delete(p.id)
        precondition(library.used == p.duration && library.projects.isEmpty)
        print("Checked two voices, quiet speech, short pauses, missed words, stale edits, deletion and anonymization")
    }
    static func main() async throws {
        let out = URL(fileURLWithPath:CommandLine.arguments[1])
        try acousticRegression()
        #if canImport(AVFoundation)
        try await stereoImport(out)
        #endif
        let root = URL(fileURLWithPath:"ios/TurnIndex")
        let samples = try JSONDecoder().decode([Project].self,from:Data(contentsOf:root.appendingPathComponent("samples.json")))
        #if canImport(AVFoundation)
        let fontURL = root.appendingPathComponent("SpaceGrotesk-SemiBold.ttf")
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as! [CTFontDescriptor]
        let face = CTFontCreateWithFontDescriptor(descriptors[0],24,nil)
        precondition(CTFontGetGlyphCount(face)>400 && CTFontCopyPostScriptName(face) as String == "SpaceGrotesk-SemiBold")
        #endif
        let journal = out.appendingPathComponent("checkpoint.json")
        let damaged = Data("{invalid".utf8)
        try damaged.write(to:journal)
        let recovered = try Library.recover(journal,fresh:Library(projects:samples))
        let quarantined = try Data(contentsOf:journal.appendingPathExtension("bak"))
        let reopened = try Library.read(journal)
        precondition(quarantined == damaged && reopened == recovered && recovered.projects == samples)
        for p in samples {
            let url = root.appendingPathComponent(p.audio)
            let data = try Data(contentsOf:url)
            #if canImport(AVFoundation)
            let blank = Project(id:"user",title:p.title,audio:p.audio,sample:false,rate:p.rate,frames:p.frames,speakers:p.speakers)
            let decoded = try await LocalAudio.chunk(blank,url:url,recognize:false)
            precondition(decoded.turns.map(\.startMs)==p.turns.map(\.startMs))
            let duration = try AVAudioPlayer(contentsOf:url).duration
            precondition(duration==4)
            #endif
            let pcm = stride(from:44,to:data.count,by:2).map { j -> Float in
                let value = UInt16(data[j]) | UInt16(data[j+1])<<8
                return Float(Int16(bitPattern:value))/32768
            }
            for windows in [1,7,19,64,100,200] {
                var next = Project(id:"user",title:p.title,audio:p.audio,sample:false,rate:16000,frames:pcm.count,speakers:p.speakers)
                while !next.complete {
                    let prior = next.turns
                    next.consume(Array(pcm[next.cursor..<min(pcm.count,next.cursor+320*windows)]))
                    try Library(projects:[next]).save(journal)
                    next = try Library.read(journal).projects[0]
                    precondition(next.turns.starts(with:prior))
                }
                precondition(next.wave==p.wave && next.turns.count>=3 && next.turns.count==p.turns.count)
                for (a,b) in zip(next.turns,p.turns) {
                    precondition(a.startMs==b.startMs && a.endMs==b.endMs && a.startMs<a.endMs)
                }
            }
            let read = try Data(contentsOf:url)
            precondition(data==read)
        }
        var lib = Library(projects:samples)
        lib.projects[0].speakers[0].name = "Dr. Sarah Lin"
        try lib.save(journal)
        lib = try Library.read(journal)
        let renamed = lib.projects[0].transcript()
        precondition(renamed.components(separatedBy:"Dr. Sarah Lin").count==3)
        lib.projects[0].merge(2,into:1)
        precondition(lib.projects[0].percentages().reduce(0,+)==100)
        precondition(!lib.projects[0].turns.contains { $0.speaker==2 })
        lib.apply(nil)
        precondition(lib.projects[2].transcript().contains("Kubernetes"))
        lib.restore()
        precondition(lib.projects[2].turns==samples[2].turns && lib.anonymize)
        precondition(lib.permits(1200000,pro:false) && !lib.permits(1200001,pro:false) && lib.permits(1200001,pro:true))
        precondition(!lib.review(lib.first+299,completed:true,blocked:false))
        precondition(!lib.review(lib.first+301,completed:true,blocked:true))
        precondition(lib.review(lib.first+301,completed:true,blocked:false))
        var projects = [Project]()
        for n in 0..<100 {
            var p = lib.projects[n%3]
            p.id = "project\(n)"
            p.speakers[0].name = "Dr. Sarah Lin & <Team>"
            p.turns[0].text = "A < B & 你好 \(n)"
            projects.append(p)
            for (suffix,bytes) in [("txt",Data(p.transcript().utf8)),("md",Data(p.transcript(markdown:true).utf8)),("docx",Export.docx(p))] {
                try bytes.write(to:out.appendingPathComponent(p.id+"."+suffix))
            }
        }
        let backup = try Export.backup(projects,rules:lib.rules)
        try backup.write(to:out.appendingPathComponent("TurnIndex-Backup.zip"))
        print("Resumed 3 WAVs at 6 chunk sizes, checked roster, glossary undo, quota and review timing")
    }
}
