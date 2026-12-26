import Foundation

@main struct Samples {
    static func main() throws {
        let titles = ["Q4 Product Review","User Research Interview","Architecture Debrief"]
        let names = [["Maya Chen","Eli Park","Nora Reed"],["Alex Diaz","Jules Kim","Ivy Hill"],["Sam Lee","Ana Ruiz","Eden Ray"]]
        let lines = [
            ["How long does it take to find a quote with the new search in Fieldnote?","We’re down to eight seconds, from thirty. The speaker filters made the difference.","Let’s put that in the Q4 report. Can we include a clip from the Atlas interview?","Yes. I’ll clear the quote with the research team today."],
            ["Walk me through your last interview. When did you need your notes?","On the train. I remembered the voice but I couldn’t find the sentence.","What would make that easier?","I’d start with a name, then listen to the ten seconds before the quote."],
            ["The kubernets rollout stalled after the first node. What did we learn?","A cold cache doubled startup time. The readiness probe fired too soon.","We can prewarm the cache and stage one zone at a time.","Let’s test both changes against yesterday’s traffic trace."]]
        var items = [Project]()
        for i in 0..<3 {
            let audio = "sample\(i).wav"
            let data = try Data(contentsOf:URL(fileURLWithPath:"ios/TurnIndex/"+audio))
            let pcm = stride(from:44,to:data.count,by:2).map { j -> Float in
                let value = UInt16(data[j]) | UInt16(data[j+1])<<8
                return Float(Int16(bitPattern:value))/32768
            }
            let people = names[i].enumerated().map { Speaker(id:$0.offset,name:$0.element,color:$0.offset) }
            var p = Project(id:"sample\(i)",title:titles[i],audio:audio,sample:true,rate:16000,frames:pcm.count,speakers:people)
            p.consume(pcm)
            print(p.turns,p.percentages())
            precondition(p.turns.count==4)
            for j in p.turns.indices {
                p.turns[j].speaker = j%3
                p.turns[j].text = lines[i][j]
                p.turns[j].pinned = j==1
            }
            items.append(p)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys,.prettyPrinted]
        for path in ["ios/TurnIndex","android/app/src/main/assets"] {
            try encoder.encode(items).write(to:URL(fileURLWithPath:path+"/samples.json"))
        }
    }
}
