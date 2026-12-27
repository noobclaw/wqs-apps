import SwiftUI
import UIKit

func mb(_ size:Double)->String { String(format:size<1e6 ? "%.3f MB":"%.1f MB",size/1e6) }
func timeLabel(_ seconds:Double)->String {String(format:"%02d:%02d",Int(seconds)/60,Int(seconds)%60)}
struct Payload:Equatable {
    let source:Double, result:Double, peaks:[Double], names:String, formats:String, completed:Bool
    var change:Int {source>0 ? Int(((result/source-1)*100).rounded()) : 0}
    var percent:String { String(format:"%+d%%",change) }
    init(_ batch:Batch,preview:[Double]=[],actual:Bool=true) {
        let rows=batch.selection
        let ready=actual && !rows.isEmpty && rows.allSatisfy {$0.report != nil}
        completed=ready
        source=rows.reduce(0){$0+Double($1.size)}
        result=rows.reduce(0) { sum,row in
            if ready {return sum+Double(row.report?.bytes ?? 0)}
            return sum+(row.track.map(batch.format.estimate) ?? 0)
        }
        let values=rows.compactMap {$0.report?.peaks}.flatMap {$0}
        if values.isEmpty {peaks=preview}
        else {peaks=(0..<80).map{values[$0*values.count/80]}}
        names=rows.map(\.name).joined(separator:" · ")
        formats=ready ? Set(rows.compactMap {$0.report?.kind.rawValue.uppercased()}).sorted().joined(separator:" / ") : batch.format.kind.rawValue.uppercased()
    }
    func card(_ label:String,hideFilenames:Bool=true)->UIImage {
        let config=UIGraphicsImageRendererFormat()
        config.scale=1
        config.opaque=true
        return UIGraphicsImageRenderer(size:CGSize(width:1080,height:1350),format:config).image { ctx in
            let c=ctx.cgContext
            let colors=[UIColor(rgb:0xB396FF).cgColor,UIColor(rgb:0x6D28D9).cgColor,UIColor(rgb:0x211043).cgColor]
            c.drawLinearGradient(CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors as CFArray,locations:nil)!,start:.zero,end:CGPoint(x:680,y:1350),options:.drawsAfterEndLocation)
            func text(_ s:String,_ y:CGFloat,_ size:CGFloat) {
                let p=NSMutableParagraphStyle()
                p.alignment = .center
                p.lineBreakMode = .byTruncatingTail
                let font=UIFont(name:"PlusJakartaSans-SemiBold",size:size) ?? .boldSystemFont(ofSize:size)
                (s as NSString).draw(in:CGRect(x:48,y:y,width:984,height:size*1.5),withAttributes:[.font:font,.foregroundColor:UIColor.white,.paragraphStyle:p])
            }
            text("TrackCrate",80,68)
            text("\(abs(change))%",215,218)
            text(label,518,62)
            c.setFillColor(UIColor.white.cgColor)
            for (i,v) in peaks.enumerated() {
                let h=CGFloat(10+min(1,v*1.6)*240)
                c.fill(CGRect(x:65+950*CGFloat(i)/CGFloat(peaks.count),y:790-h/2,width:7,height:h))
            }
            text("\(mb(source))  →  \(mb(result))",962,55)
            text(formats,1065,45)
            if !hideFilenames {text(names,1140,34)}
            text("Made with TrackCrate",1240,36)
        }
    }
}
extension UIColor {
    convenience init(rgb:Int) {
        self.init(red:CGFloat(rgb>>16)/255,green:CGFloat(rgb>>8 & 255)/255,blue:CGFloat(rgb & 255)/255,alpha:1)
    }
}
extension Color {
    static func adaptive(_ a:Int,_ b:Int)->Color {
        Color(uiColor:UIColor {UIColor(rgb:$0.userInterfaceStyle == .dark ? b:a)})
    }
    static let canvas=adaptive(0xF5F4F8,0x131218), panel=adaptive(0xFFFFFF,0x1D1B26)
    static let plum=adaptive(0x6D28D9,0xA78BFA), line=adaptive(0xDDD7EA,0x363147)
    static let muted=adaptive(0x5C5670,0xA6A0BA), ink=adaptive(0x161321,0xF3F1FA)
    static let soft=adaptive(0xEAE7F2,0x282534), mintCheck=adaptive(0x0F9D6E,0x34D399)
    static let amber=adaptive(0xB45309,0xFBBF24)
}
struct BitratePayloadMeter:View {
    let data:Payload
    var body:some View {
        Canvas { c,size in
            let w=(size.width-24)/2, maxValue=max(data.source,data.result,1)
            for i in 0...1 {
                let x=CGFloat(i)*(w+24)
                let width=w*CGFloat((i==0 ? data.source:data.result)/maxValue)
                for (length,color) in [(w,Color.soft),(width,i==0 ? Color.muted:Color.plum)] {
                    c.fill(Path(roundedRect:CGRect(x:x,y:0,width:length,height:6),cornerRadius:3),with:.color(color))
                }
            }
            let n=max(1,data.peaks.count)
            let step=size.width/CGFloat(n)
            for (i,v) in data.peaks.enumerated() {
                let height=CGFloat(3+min(1,v*1.6)*48)
                let rect=CGRect(x:CGFloat(i)*step,y:44-height/2,width:step*0.63,height:height)
                c.fill(Path(roundedRect:rect,cornerRadius:2),with:.color(Color.plum.opacity(i<n/2 ? 1:0.52)))
            }
        }.frame(height:72).clipped()
    }
}
