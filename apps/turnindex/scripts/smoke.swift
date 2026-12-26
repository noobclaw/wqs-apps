import Foundation
#if canImport(AVFoundation)
import AVFoundation
import CoreText
#endif

@main struct Smoke {
    static func main() async throws {
        let out = URL(fileURLWithPath:CommandLine.arguments[1])
        let root = URL(fileURLWithPath:"ios/TurnIndex")
        let samples = try JSONDecoder().decode([Project].self,from:Data(contentsOf:root.appendingPathComponent("samples.json")))
        #if canImport(AVFoundation)
        let fontURL = root.appendingPathComponent("SpaceGrotesk-SemiBold.ttf")
        let descriptors = CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as! [CTFontDescriptor]
        let face = CTFontCreateWithFontDescriptor(descriptors[0],24,nil)
        precondition(CTFontGetGlyphCount(face)>400 && CTFontCopyPostScriptName(face) as String == "SpaceGrotesk-SemiBold")
        #endif
        let journal = out.appendingPathComponent("checkpoint.json")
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
