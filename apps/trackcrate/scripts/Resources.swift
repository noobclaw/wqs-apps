import AppKit
import AVFoundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let ios = root.appendingPathComponent("ios/TrackCrate")
let android = root.appendingPathComponent("android/app/src/main")
func save(_ bytes: Data, _ path:String) throws {
    let url = root.appendingPathComponent(path)
    try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
    try bytes.write(to:url)
}
let jack = NSImage(contentsOfFile:"design/icon-option-a.png")!.cgImage(forProposedRect:nil, context:nil,hints:nil)!
func png(_ n:Int, _ radius:Double, _ kind:String = "") -> Data {
    let c = CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:4*n,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    let d = CGFloat(n)
    let rect = CGRect(x:0,y:0,width:d,height:d)
    c.interpolationQuality = .high
    c.addPath(CGPath(roundedRect:rect,cornerWidth:d*radius,cornerHeight:d*radius,transform:nil))
    c.clip()
    c.setFillColor(red:0.086,green:0.055,blue:0.149,alpha:1)
    c.fill(rect)
    if kind != "background" {
        let inset = kind.isEmpty ? 0 : d*0.135
        c.draw(jack,in:rect.insetBy(dx:inset,dy:inset))
        if !kind.isEmpty {
            let p=c.data!.assumingMemoryBound(to:UInt8.self)
            for i in 0..<(n*n) {
                let k=4*i
                let dist = hypot(Double(i%n)-d/2,Double(i/n)-d/2)/d
                let a = kind == "monochrome" ? min(1,max(0,(Double(p[k+2])-79)/34)) : min(1,max(0,(0.363-dist)*20))
                for j in 0...2 {p[k+j] = UInt8(a*(kind == "monochrome" ? 255 : Double(p[k+j])))}
                p[k+3] = UInt8(255*a)
            }
        }
    }
    return NSBitmapImageRep(cgImage:c.makeImage()!).representation(using:.png,properties:[:])!
}
let hero=png(600,0.22)
try hero.write(to:ios.appendingPathComponent("jack_hero.png"))
try hero.write(to:android.appendingPathComponent("assets/jack_hero.png"))
for (suffix,size) in zip(["mdpi","hdpi","xhdpi","xxhdpi","xxxhdpi"],[48,72,96,144,192]) {
    let base="android/app/src/main/res/mipmap-\(suffix)/ic_launcher"
    try save(png(size,0.22),base+".png")
    try save(png(size,0.5),base+"_round.png")
    for k in ["foreground","monochrome","background"] {
        try save(png(size*9/4,0,k),base+"_"+k+".png")
    }
}

