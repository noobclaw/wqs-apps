import Foundation
import CoreGraphics
import CoreVideo
#if os(iOS)
import XCTest
@testable import LotMatte
#endif

// Shared by XCTest and the command-line Mac smoke suite.
enum PipelineFixtures {
    static func extracted(_ type: OSType) throws -> [UInt8] {
        var value: CVPixelBuffer?
        let attributes = [kCVPixelBufferBytesPerRowAlignmentKey:64] as CFDictionary
        guard CVPixelBufferCreate(nil,3,2,type,attributes,&value) == kCVReturnSuccess,
              let buffer = value, CVPixelBufferLockBaseAddress(buffer,[]) == kCVReturnSuccess
        else { throw StudioError.image }
        do {
            defer { CVPixelBufferUnlockBaseAddress(buffer,[]) }
            guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw StudioError.image }
            for y in 0..<2 {
                let row = base.advanced(by:y*CVPixelBufferGetBytesPerRow(buffer))
                for x in 0..<3 {
                    if type == kCVPixelFormatType_OneComponent32Float {
                        let samples: [Float] = [0,0.25,0.5,0.75,1,0.1]
                        row.assumingMemoryBound(to:Float.self)[x] = samples[y*3+x]
                    } else {
                        row.assumingMemoryBound(to:UInt8.self)[x] = UInt8(10*y+x)
                    }
                }
            }
        }
        guard let mask = Plate.extractMask(from:buffer) else { throw StudioError.image }
        return mask
    }

    private static func blankPlate(_ w: Int, _ h: Int) throws -> Plate {
        guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                                  space:Plate.rgb,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let image = ctx.makeImage() else { throw StudioError.image }
        return try Plate(image)
    }

    static func softWhiteProduct() throws -> (retained: Double, backgroundPixels: Int) {
        let w = 160, h = 120
        var plate = try blankPlate(w,h)
        var seed = 42
        func depth(_ x: Int, _ y: Int) -> Int { min(x-32,127-x,y-24,95-y) }
        for i in 0..<w*h {
            // Four intermediate shades and deterministic ±3 camera noise.
            let step = min(5,max(0,depth(i%w,i/w)+5))
            seed = (seed*25173+13849) % 65536
            let shade = UInt8(228 + (22*step+2)/5 + seed%7 - 3)
            for k in 0..<3 { plate.pixels[4*i+k] = shade }
            plate.pixels[4*i+3] = 255
        }
        let mask = plate.segment()
        var retained = 0, background = 0
        for i in mask.indices {
            let d = depth(i%w,i/w)
            if d >= 0 && mask[i] == 255 { retained += 1 }
            if d <= -5 && mask[i] != 0 { background += 1 }
        }
        return (Double(retained)/Double(96*72),background)
    }

    static func mismatches(white: Bool) throws -> Int {
        let w = 160, h = 120
        var plate = try blankPlate(w,h)
        func subject(_ x: Int, _ y: Int) -> Bool {
            if white { return (33...126).contains(x) && (20...99).contains(y) }
            return (x-76)*(x-76)+(y-55)*(y-55) <= 40*40
        }
        for y in 0..<h {
            for x in 0..<w {
                let p = 4*(y*w+x)
                let shade = UInt8(white ? 220+(x+y)/10 : 40+x+y/3)
                var color = [shade,shade,shade]
                if subject(x,y) {
                    if white {
                        // The center patch is exactly the backdrop median.
                        let v: UInt8 = (64...88).contains(x) && (34...79).contains(y) ? 234 : (x < 54 ? 249 : 255)
                        color = [v,v,v]
                    } else { color = [204,52,35] }
                }
                for k in 0..<3 { plate.pixels[p+k] = color[k] }
                plate.pixels[p+3] = 255
            }
        }
        let mask = plate.segment()
        return mask.indices.filter { mask[$0] != (subject($0%w,$0/w) ? 255 : 0) }.count
    }

    static func visionCoverage(_ file: URL) throws -> Double {
        let image = try Plate.read(file)
        guard let mask = try Plate.requestMask(image), mask.count == image.width*image.height else { throw StudioError.image }
        var strong = 0, total = 0
        for y in (image.height*4/10)..<(image.height*7/10) {
            for x in (image.width*3/10)..<(image.width*6/10) {
                total += 1
                if mask[y*image.width+x] >= 230 { strong += 1 }
            }
        }
        guard strong*10 >= total*9 else { throw StudioError.image }
        return Double(mask.filter { $0 > 128 }.count)/Double(mask.count)
    }
}

#if os(iOS)
final class PipelineTests: XCTestCase {
    func testScaledVisionMaskBothPixelFormatsAndPaddedRows() throws {
        XCTAssertEqual(try PipelineFixtures.extracted(kCVPixelFormatType_OneComponent32Float),[0,64,128,191,255,26])
        XCTAssertEqual(try PipelineFixtures.extracted(kCVPixelFormatType_OneComponent8),[0,1,2,10,11,12])
    }
    #if !targetEnvironment(simulator)
    func testLiveVisionOnSample() throws {
        let file = try XCTUnwrap(Bundle.main.url(forResource:"sample0",withExtension:"png"))
        let coverage = try PipelineFixtures.visionCoverage(file)
        XCTAssertGreaterThan(coverage,0.25)
        XCTAssertLessThan(coverage,0.75)
    }
    #endif
    func testNoWhiteProductHoles() throws { XCTAssertEqual(try PipelineFixtures.mismatches(white:true),0) }
    func testNoisySoftWhiteProduct() throws {
        let result = try PipelineFixtures.softWhiteProduct()
        XCTAssertGreaterThan(result.retained,0.85)
        XCTAssertEqual(result.backgroundPixels,0)
    }
    func testShadedBackdropRemoved() throws { XCTAssertEqual(try PipelineFixtures.mismatches(white:false),0) }
    func test48MPExportGeometry() {
        XCTAssertTrue(Format.fit(8064,6048) == (4096,3072))
        XCTAssertTrue(Format().size(8064,6048) == (4096,4096))
        XCTAssertTrue(Format(ratio:1).size(8064,6048) == (3276,4095))
        XCTAssertTrue(Format(ratio:2).size(6048,8064) == (3072,4096))
    }
    func testDemoDoesNotSpendAnyOfFiveExports() {
        let session = Session(jobs:[Job(id:"demo",name:"sample",sample:true)])
        let ids = ["demo","1","2","3","4","5"]
        XCTAssertTrue(session.permits(ids,pro:false))
        XCTAssertEqual(session.billable(ids).count,5)
        XCTAssertFalse(session.permits(ids+["6"],pro:false))
    }
}
#endif
