import AppKit
let res = "android/app/src/main/res/mipmap-"
let icon = NSImage(contentsOfFile:"design/icon-option-a.png")!
icon.size = NSSize(width:1024,height:1024)
for (bucket, scale) in zip(["mdpi","hdpi","xhdpi","xxhdpi","xxxhdpi"],[1,1.5,2,3,4]) {
    let dir = res+bucket
    try FileManager.default.createDirectory(atPath:dir,withIntermediateDirectories:true)
    for suffix in ["","_round","_foreground","_background","_monochrome"] {
        let adaptive = suffix != "" && suffix != "_round"
        let n = Int(scale * (adaptive ? 108 : 48))
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        context.cgContext.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        let rect = NSRect(x:0,y:0,width:1024,height:1024)
        if suffix == "_round" { NSBezierPath(ovalIn:rect).addClip() }
        if suffix == "_background" {
            icon.draw(in:rect,from:NSRect(x:12,y:0,width:100,height:1024),operation:.copy,fraction:1)
        } else if adaptive {
            context.cgContext.translateBy(x:142,y:142)
            context.cgContext.scaleBy(x:0.73,y:0.73)
            let path = NSBezierPath(roundedRect:NSRect(x:256,y:187,width:577,height:653),xRadius:70,yRadius:70)
            path.append(NSBezierPath(roundedRect:NSRect(x:169,y:378,width:160,height:285),xRadius:40,yRadius:40))
            path.windingRule = .nonZero
            path.addClip()
            if suffix == "_monochrome" {
                NSColor.white.setFill()
                NSRect(x:0,y:0,width:1024,height:508).fill()
                NSRect(x:0,y:553,width:1024,height:471).fill()
                NSRect(x:0,y:500,width:245,height:70).fill()
            } else { icon.draw(in:rect) }
        } else { icon.draw(in:rect) }
        NSGraphicsContext.current = nil
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:dir+"/ic_launcher"+suffix+".png"))
    }
}
