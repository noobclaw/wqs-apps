import UIKit
import SwiftUI

enum Drawing {
    static let blue=UIColor(red:0.12,green:0.306,blue:0.62,alpha:1)
    static let amber=UIColor(red:0.88,green:0.54,blue:0.12,alpha:1)
    static let ink=UIColor(red:0.09,green:0.18,blue:0.29,alpha:1)
    static func label(_ text:String,_ x:Double,_ y:Double,_ width:Double,_ size:Double,_ color:UIColor,center:Bool=false) {
        let font=UIFont.monospacedSystemFont(ofSize:size,weight:.semibold)
        let length=(text as NSString).size(withAttributes:[.font:font]).width
        let fit=min(1,width/max(1,length))
        let pt=CGPoint(x:center ? x-length*fit/2 : x,y:y)
        (text as NSString).draw(at:pt,withAttributes:[.font:font.withSize(size*fit),.foregroundColor:color])
    }
    static func scale(_ room:Room,_ size:CGSize,_ margin:Double)->Double {
        max(0.001,min((size.width-margin*2)/room.w,(size.height-margin*2)/room.h))
    }
    static func map(_ c:CGContext,_ p:Plan,_ t:Words,_ u:Int,_ size:CGSize,
                    margin:Double=36,dark:Bool=false,hero:Bool=false,privateMode:Bool=false,
                    fixed:Double?=nil,origin:Bool=false) {
        let r=p.room, s=fixed ?? scale(r,size,margin)
        let left=(size.width-r.w*s)/2, bottom=(size.height+r.h*s)/2
        let pen:UIColor=dark || hero ? .white : ink
        let paper=hero ? blue : (dark ? UIColor(white:0.1,alpha:1) : UIColor(red:0.965,green:0.953,blue:0.925,alpha:1))
        func pt(_ v:P)->CGPoint { CGPoint(x:left+v.x*s,y:bottom-v.y*s) }
        func path(_ a:[P]) {
            c.move(to:pt(a[0]))
            for v in a.dropFirst() { c.addLine(to:pt(v)) }
            c.closePath()
        }
        c.saveGState()
        c.setFillColor(paper.cgColor); c.fill(CGRect(origin:.zero,size:size))
        c.setStrokeColor(pen.withAlphaComponent(0.09).cgColor); c.setLineWidth(0.55)
        for i in stride(from:0.0,to:max(size.width,size.height),by:max(10,margin/3)) {
            c.move(to:CGPoint(x:i,y:0)); c.addLine(to:CGPoint(x:i,y:size.height))
            c.move(to:CGPoint(x:0,y:i)); c.addLine(to:CGPoint(x:size.width,y:i))
        }
        c.strokePath()
        path(r.walls); c.setFillColor((dark ? ink : UIColor.white).cgColor); c.fillPath()
        let tint=hero ? blue : (r.pattern==1 ? UIColor(red:0.77,green:0.34,blue:0.23,alpha:1) : blue)
        for tile in p.tiles {
            let tone=tile.sliver ? amber : tint.withAlphaComponent(hero ? 0.87 : (tile.vertical ? 0.56 : 0.32))
            c.setFillColor(tone.cgColor)
            for part in tile.parts { path(part) }
            c.fillPath()
        }
        c.setStrokeColor(pen.cgColor); c.setLineWidth(max(1.5,margin/24))
        path(r.walls); c.strokePath()
        c.saveGState(); path(r.walls); c.clip()
        for h in r.holes {
            let rect=CGRect(origin:pt(P(h.x,h.y+h.h)),size:CGSize(width:h.w*s,height:h.h*s))
            c.setFillColor(paper.cgColor); c.fill(rect); c.stroke(rect)
            c.saveGState(); c.clip(to:rect)
            c.setStrokeColor(pen.withAlphaComponent(0.15).cgColor)
            for dx in stride(from:-rect.height,to:rect.width,by:8) {
                c.move(to:CGPoint(x:rect.minX+dx,y:rect.minY))
                c.addLine(to:CGPoint(x:rect.minX+dx+rect.height,y:rect.maxY))
            }
            c.strokePath(); c.restoreGState()
            if !privateMode && margin>0 { label(t(h.name),rect.midX,rect.midY-margin/7,max(1,rect.width-4),margin*0.29,pen,center:true) }
        }
        c.restoreGState()
        if margin>0 {
            c.setFillColor(amber.cgColor)
            for tile in p.tiles where tile.sliver {
                let a=pt(tile.parts[0][0]), d=margin*0.1
                c.fillEllipse(in:CGRect(x:a.x-d,y:a.y-d,width:2*d,height:2*d))
            }
            func rule(_ text:String,_ length:Double) {
                c.setLineWidth(0.7)
                for j in [0.0,length] {
                    c.move(to:CGPoint(x:j-3,y:3)); c.addLine(to:CGPoint(x:j+3,y:-3))
                    c.move(to:CGPoint(x:j,y:0)); c.addLine(to:CGPoint(x:j==0 ? length*0.22 : length*0.78,y:0))
                }
                c.strokePath()
                label(text,length/2,-margin/5,length*0.54,margin*0.32,pen,center:true)
            }
            c.saveGState(); c.translateBy(x:left,y:bottom-r.h*s-margin/2)
            rule(Measure.show(r.w,u),r.w*s); c.restoreGState()
            c.saveGState(); c.translateBy(x:left-margin/2,y:bottom); c.rotate(by: -.pi/2)
            rule(Measure.show(r.h,u),r.h*s); c.restoreGState()
            if r.shape==1 || r.shape==2 {
                let cut=r.notchW/(r.shape==2 ? 2 : 1)
                c.saveGState(); c.translateBy(x:left+(r.w-cut)*s,y:bottom-r.notchH*s+margin/2)
                rule(Measure.show(cut,u),cut*s); c.restoreGState()
                let foot=r.w-r.notchW
                c.saveGState()
                c.translateBy(x:left+(r.shape==2 ? cut*s : 0),y:bottom+margin/2)
                rule(Measure.show(foot,u),foot*s); c.restoreGState()
                let side=r.h-r.notchH
                c.saveGState(); c.translateBy(x:left+r.w*s+margin/2,y:bottom-r.notchH*s)
                c.rotate(by: -.pi/2); rule(Measure.show(side,u),side*s); c.restoreGState()
            }
        }
        if origin {
            let a=pt(r.origin)
            c.setFillColor(blue.cgColor)
            let rect=CGRect(x:a.x-10,y:a.y-10,width:20,height:20)
            c.fillEllipse(in:rect); c.setStrokeColor(UIColor.white.cgColor); c.strokeEllipse(in:rect)
            c.setLineWidth(1.4)
            c.stroke(CGRect(x:a.x-3.5,y:a.y-1,width:7,height:6))
            c.addArc(center:CGPoint(x:a.x,y:a.y-1),radius:2.5,startAngle:.pi,endAngle:0,clockwise:false)
            c.strokePath()
        }
        c.restoreGState()
    }

    static func card(_ p:Plan,_ t:Words,_ u:Int,_ hide:Bool=true,_ pro:Bool=false)->UIImage {
        let format=UIGraphicsImageRendererFormat()
        format.scale=1; format.opaque=true
        return UIGraphicsImageRenderer(size:CGSize(width:1080,height:1350),format:format).image { ctx in
            blue.setFill(); ctx.fill(CGRect(x:0,y:0,width:1080,height:1350))
            label(hide ? "TileGrid" : t.title(p.room),60,55,960,64,.white)
            let c=ctx.cgContext
            c.saveGState(); c.translateBy(x:0,y:180)
            map(c,p,t,u,CGSize(width:1080,height:900),margin:104,hero:true,privateMode:hide)
            c.restoreGState()
            let bom=p.bom(pro,u==2)
            label("\(t.area(p,u))  /  \(t("boxes"))  \(bom.boxes)",60,1130,960,46,.white)
            label("TileGrid   ·   \(t("total"))  \(bom.total)",60,1230,960,38,.white)
        }
    }
    static func pdf(_ p:Plan,_ t:Words,_ u:Int)->Data {
        let r=p.room, b=p.bom(true,u==2)
        let required=ceil(max(72*r.w/500,72*r.h/510))
        let scales:[Double]=u==2 ? [5,10,20,25,50,100,200,500] : [4,8,12,16,24,32,48,64,96,128,192,384]
        let ratio=scales.first { $0>=required } ?? required
        let cuts=p.tiles.filter { !$0.whole }
        func dim(_ v:Double)->String { Measure.show(v,u) }
        let specs="\(dim(r.l)) × \(dim(r.b)) × \(dim(r.depth))   /   \(t("joint")) \(dim(r.g))"
        return UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:612,height:792)).pdfData { ctx in
            ctx.beginPage()
            label("TileGrid   /   \(t.title(r))",32,25,545,20,blue)
            label("\(t(patterns[r.pattern]))    1 : \(Int(ratio))    \(t.area(p,u))",32,57,545,13,ink)
            let c=ctx.cgContext
            c.saveGState(); c.translateBy(x:0,y:90)
            map(c,p,t,u,CGSize(width:612,height:610),margin:44,fixed:72/ratio)
            c.restoreGState()
            label(specs,32,715,545,13,ink)
            label("\(t("slivers")) <25%   \(p.slivers)    X \(dim(r.x))   Y \(dim(r.y))",32,744,545,13,amber)
            let capacity = r.coverage>0 ? t("coverage")+" "+Measure.decimal(r.coverage*(u==2 ? 0.09290304 : 1))+(u==2 ? " m²" : " ft²") : t("perbox")+" "+String(r.perBox)
            let lines=[
                "\(t("whole")) \(p.whole)    \(t("cuts")) \(p.cuts)    \(t("reuse")) \(p.reuse)",
                "\(t("total")) \(b.total)    \(t("waste")) \(r.waste)%    \(t("boxes")) \(b.boxes)    \(capacity)",
                "\(t("mortar")) \(b.mortar) × \(u==2 ? "20 kg" : "50 lb")    \(t("trowel")) \(dim(joints[r.trowel+3]))",
                "\(t("grout")) \(Measure.decimal(b.weight)) \(u==2 ? "kg" : "lb")    \(b.bags) × \(u==2 ? "5 kg" : "10 lb")"
            ]
            for start in stride(from:0,to:max(1,cuts.count),by:30) {
                ctx.beginPage()
                label("\(t("materials"))   /   \(t.title(r))",32,25,545,18,blue)
                for (n,line) in lines.enumerated() { label(line,32,60+Double(n)*20,545,12,ink) }
                label("\(t("cutlist"))    L × W    /    X, Y    /    °",32,155,545,15,blue)
                for i in start..<min(start+30,cuts.count) {
                    let a=cuts[i]
                    let point=a.parts[0][0]
                    let angle=(r.pattern>=3 ? 45 : 0)+(a.vertical ? 90 : 0)
                    let line="C-\(i+1)    \(dim(a.w)) × \(dim(a.h))    /    \(dim(point.x)), \(dim(point.y))   /   \(angle)°"
                    label(line,32,186+Double(i-start)*19,545,11,a.sliver ? amber : ink)
                }
            }
        }
    }
}
