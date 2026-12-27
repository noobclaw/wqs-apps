import Foundation
import CoreText
import CoreVideo
import CryptoKit

// Run from apps/lotmatte with scripts/check.sh on a Mac with command-line tools.
@main enum Check {
    static func main() throws {
        // scripts/check.sh --vision additionally requires a working Neural Engine.
        if CommandLine.arguments.contains("--vision") {
            do {
                let coverage = try PipelineFixtures.visionCoverage(URL(fileURLWithPath:"ios/LotMatte/sample0.png"))
                precondition(coverage > 0.25 && coverage < 0.75)
                print("Live Vision foreground fraction",coverage)
            } catch {
                print("Live Vision mask on sample0.png failed",error)
                exit(1)
            }
        }
        let floats = try PipelineFixtures.extracted(kCVPixelFormatType_OneComponent32Float)
        let bytes = try PipelineFixtures.extracted(kCVPixelFormatType_OneComponent8)
        precondition(floats == [0,64,128,191,255,26] && bytes == [0,1,2,10,11,12])
        for white in [true,false] {
            let errors = try PipelineFixtures.mismatches(white:white)
            precondition(errors == 0,"Mask mismatches: \(errors), white=\(white)")
        }
        let soft = try PipelineFixtures.softWhiteProduct()
        precondition(soft.retained > 0.85 && soft.backgroundPixels == 0)
        print("Noisy soft white product retained",soft.retained,"background pixels",soft.backgroundPixels)
        precondition(Format.fit(8064,6048) == (4096,3072))
        precondition(Format().size(8064,6048) == (4096,4096))
        precondition(Format(ratio:1).size(8064,6048) == (3276,4095))
        print("Padded float and byte masks, white highlights, shaded backdrop and 48 MP geometry passed")
        let dir = URL(fileURLWithPath:"scripts/.build/smoke")
        try? FileManager.default.removeItem(at:dir)
        let studio = try Studio(dir)
        let ttf = URL(fileURLWithPath:"ios/LotMatte/Sora-SemiBold.ttf")
        let font = CTFontCreateWithGraphicsFont(CGFont(CGDataProvider(url:ttf as CFURL)!)!,32,nil,nil)
        precondition(CTFontCopyPostScriptName(font) as String == "Sora-SemiBold")
        var ch = Array("LotMatte".utf16), glyphs = [CGGlyph](repeating:0,count:8)
        precondition(CTFontGetGlyphsForCharacters(font,&ch,&glyphs,8))
        let advance = CTFontGetAdvancesForGlyphs(font,.horizontal,&glyphs,nil,8)
        precondition(advance > 0)
        print("Sora width",advance)
        var state = Session()
        for i in 0..<100 {
            let input = URL(fileURLWithPath:"ios/LotMatte/sample\(i%3).png")
            state.jobs.append(try studio.add(input,name:"sample",sample:true))
        }
        let broken = studio.url(state.jobs[4].id)
        let data = try Data(contentsOf:broken)
        try Data().write(to:broken)
        for i in state.jobs.indices {
            state.jobs[i] = studio.process(state.jobs[i],state.format)
            try studio.persist(state)
        }
        let reloaded = try studio.load()
        precondition(reloaded.jobs == state.jobs && state.jobs.filter { $0.stage == .ready }.count == 99)
        try data.write(to:broken)
        state.jobs[4] = studio.process(state.jobs[4],state.format)
        precondition(state.jobs.allSatisfy { $0.stage == .ready && $0.coverage > 0.1 })
        try studio.persist(state)
        let archive = try Archive(studio.url("batch.zip"))
        for (i,job) in state.jobs.enumerated() {
            try autoreleasepool {
                let file = studio.url(state.format.name(i+1))
                try studio.export(job,state.format,to:file)
                let back = try Plate(Plate.read(file))
                precondition(back.pixels[3] == 0 && back.pixels[4*(back.w/2+back.w*(back.h/2))+3] == 255)
                try archive.add(file)
            }
        }
        try archive.finish()
        let file = studio.url(state.jobs[0].id)
        let original = try Data(contentsOf:file)
        let src = try Plate.read(file,limit:480)
        func alpha(_ recipe:Recipe) throws -> [UInt8] {
            try Plate(Plate.render(src,recipe:recipe,format:nil,vision:false).0).pixels
        }
        let erase = Stroke(keep:false,radius:0.07,points:[CGPoint(x:0.5,y:0.5)])
        let keep = Stroke(keep:true,radius:0.04,points:erase.points)
        var edit = Recipe(strokes:[erase])
        let prev = try alpha(edit)
        let index = 4*(src.width/2+src.width*(src.height/2))+3
        precondition(prev[index] == 0)
        edit.strokes.append(keep)
        let restored = try alpha(edit)
        precondition(restored[index] == 255)
        edit.strokes.removeLast()
        let undone = try alpha(edit)
        let after = try Data(contentsOf:file)
        precondition(undone == prev && SHA256.hash(data:after) == SHA256.hash(data:original))
        print("100 serial jobs, recovery, retry, RGBA readback, Keep/Erase, Undo and original hash passed")
    }
}
