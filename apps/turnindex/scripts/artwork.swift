import Foundation
import CoreGraphics
import ImageIO

let input = URL(fileURLWithPath:"design/icon-option-a.png")
let dial = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(input as CFURL,nil)!,0,nil)!
let res = "android/app/src/main/res/"
func render(_ file:String,_ n:Int,_ kind:String) {
    let box = CGRect(x:0,y:0,width:n,height:n)
    let ctx = CGContext(data:nil,width:n,height:n,bitsPerComponent:8,bytesPerRow:n*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    let w = box.width
    ctx.interpolationQuality = .high
    if kind == "foreground" || kind == "background" {
        if kind == "background" {
            ctx.draw(dial,in:box.insetBy(dx:-w*2,dy:-w*2).offsetBy(dx:w*2,dy:w*2))
        } else {
            ctx.clip(to:box)
            ctx.addEllipse(in:box.insetBy(dx:w*0.201,dy:w*0.201))
            ctx.clip()
            ctx.draw(dial,in:box.insetBy(dx:w*0.098,dy:w*0.098))
        }
    } else if kind == "monochrome" {
        ctx.setStrokeColor(gray:1,alpha:1)
        ctx.setLineWidth(w*0.036)
        ctx.strokeEllipse(in:box.insetBy(dx:w*0.232,dy:w*0.232))
        ctx.setFillColor(gray:1,alpha:1)
        ctx.fillEllipse(in:box.insetBy(dx:w*0.285,dy:w*0.285))
        ctx.setBlendMode(.clear)
        ctx.setLineCap(.round)
        ctx.move(to:CGPoint(x:w*0.55,y:w*0.58))
        ctx.addLine(to:CGPoint(x:w*0.60,y:w*0.66))
        ctx.strokePath()
    } else {
        let r = w * (kind=="round" ? 0.5:0.23)
        ctx.addPath(CGPath(roundedRect:box,cornerWidth:r,cornerHeight:r,transform:nil))
        ctx.clip()
        ctx.draw(dial,in:box)
    }
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath:file) as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dest,ctx.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(dest))
}
render("ios/TurnIndex/dial_hero.png",600,"hero")
for (density,scale) in zip(["mdpi","hdpi","xhdpi","xxhdpi","xxxhdpi"],[2,3,4,6,8]) {
    let dir = res+"mipmap-"+density+"/"
    try FileManager.default.createDirectory(atPath:dir,withIntermediateDirectories:true)
    for kind in ["foreground","background","monochrome"] { render(dir+"ic_launcher_"+kind+".png",54*scale,kind) }
    render(dir+"ic_launcher_round.png",24*scale,"round")
    render(dir+"ic_launcher.png",24*scale,"legacy")
}
