import Foundation
#if canImport(UIKit)
@testable import TileGrid
#endif

enum Checks {
    static func geometry() {
        let expected = [
            [120,68,4,0],[131,69,15,2],[133,71,19,0],[122,106,41,6],[138,97,42,1],
            [81,55,4,0],[85,63,15,2],[85,67,19,0],[73,103,40,5],[84,95,40,1],
            [69,67,4,0],[79,69,15,2],[81,71,19,0],[77,100,40,4],[91,88,38,0]
        ]
        for s in 0...2 {
            for n in 0...4 {
                var r=Room(shape:s,pattern:n,w:96,h:72,holes:[Hole(name:"tub",x:5,y:43,w:24,h:16)],l:12,b:3)
                let p=Geometry.compute(r)
                precondition([p.whole,p.cuts,p.reuse,p.slivers]==expected[s*5+n])
                precondition(p.area==(s==0 ? 6528.0 : 4608.0))
                for tile in p.tiles {
                    for v in tile.parts.joined() {
                        precondition(v.x<=5.000001 || v.x>=28.999999 || v.y<=43.000001 || v.y>=58.999999)
                    }
                }
                checkSpacing(p)
                r.g=0
                let filled=Geometry.compute(r)
                precondition(abs(filled.tiles.reduce(0){$0+$1.area}-p.area)<1e-6)
            }
        }
        let room=Room(pattern:4,w:240,h:240,l:12,b:3)
        checkSpacing(Geometry.compute(room))
        for length in [2.0, 4.25, 6, 12, 23.875] {
            for width in [1.5,3.5,6,14] {
                for g in [0.0,0.125,0.234] {
                    let r=Room(shape:3,pattern:4,w:90,h:120, vertices:[P(0,0),P(90,0),P(80,50),P(43,43),P(60,120),P(0,100)],holes:[Hole(name:"A",x:1,y:0,w:35,h:70),Hole(name:"B",x:21,y:20,w:35,h:12)],l:length,b:width,g:g,x:-100,y:400)
                    let p=Geometry.compute(r)
                    let area=p.tiles.reduce(0) { $0+$1.area }
                    precondition(g != 0 || abs(area-p.area)<1e-5)
                    Checks.checkSpacing(p)
                }
            }
        }

        var custom=Room(shape:3,w:100,h:100,vertices:[P(0,0),P(100,0),P(0,100)],
                        holes:[Hole(name:"a",x:40,y:40,w:20,h:20),Hole(name:"b",x:40,y:40,w:5,h:5)],g:0)
        precondition(custom.valid)
        let triangle=Geometry.compute(custom)
        precondition(abs(triangle.tiles.reduce(0){$0+$1.area}-4800)<1e-6)
        custom.vertices=[P(0,0),P(100,100),P(100,0),P(0,100)]
        precondition(!custom.valid)
    }
    static func checkSpacing(_ p:Plan) {
        let r=p.room,L=r.l+r.g,W=r.b+r.g
        let tiles=p.tiles.sorted { $0.base.x<$1.base.x }
        for (i,a) in tiles.enumerated() {
            let x=a.base.x, y=a.base.y
            let right=x+(a.vertical ? W : L), top=y+(a.vertical ? L : W)
            if r.pattern==4 {
                let u=x-(a.vertical ? L : 0)
                let row=(u+y)/(2*L), col=(y-u)/(2*W)
                precondition(abs(row.rounded()*L-col.rounded()*W-u)<0.01)
                precondition(abs(row.rounded()*L+col.rounded()*W-y)<0.01)
            }
            for b in tiles.dropFirst(i+1) {
                if b.base.x>=right-1e-7 { break }
                let h=b.vertical ? L : W
                precondition(b.base.y>=top-1e-7 || b.base.y+h<=y+1e-7)
            }
        }
    }
    static func quantities() {
        var r=Room(w:25,h:24,g:0,center:false)
        let p=Geometry.compute(r)
        precondition(p.slivers==2 && p.whole==4 && p.cuts==2 && p.reuse==1)
        r.x=0.125; precondition(Geometry.compute(r).slivers==4)
        r.x=6; precondition(Geometry.compute(r).slivers==0)
        for i in 0...2 {
            r=Room(w:120,h:120,l:12,b:6,trowel:i)
            let plan=Geometry.compute(r), b=plan.bom(true,false)
            let expected=0.125*0.375*18/(12.125*6.125)*14400
            precondition(abs(b.volume-expected)<1e-9 && abs(b.weight-expected*100/1728)<1e-9)
            precondition(b.boxes==(b.total+7)/8 && b.mortar==[2,2,3][i])
            precondition(b.total==Int(ceil(Double(plan.tiles.count-plan.reuse)*1.1-1e-9)))
        }
        precondition(Measure.show(148.5,0)=="12' 4-1/2\"" && Measure.show(107.5,1)=="107-1/2\"")
        precondition(Measure.show(1.0/16,2)=="1.5875 mm")
        precondition(Measure.show(148.5,2)=="3771.9 mm")
        for v in joints+[148.5,107.5,-0.125,0] {
            for u in 0...2 {
                let shown=Measure.show(v,u)
                precondition(abs(Measure.parse(shown,u)!-v)<0.00003,shown)
            }
        }
        precondition(Measure.parse("1/8\"",0)!+12==12.125)
        precondition(Measure.parse("12' 4-1/2",0)==148.5)
        precondition(Measure.parse("12’ 4-1/2”",0)==148.5)
        precondition(Measure.parse("7-7/8",1)==7.875)
        precondition(Measure.parse("1/0",1)==nil)
        let combined=144.0+72.0
        precondition(Words("en").area(combined,0)=="1.5 ft²")
        precondition(Words("de").area(combined,2)=="0,14 m²")
    }
    static func subscription() {
        let now=Date(timeIntervalSince1970:1_800_000_000)
        let past=now.addingTimeInterval(-1), future=now.addingTimeInterval(1)
        precondition(!SubscriptionTerm.isActive(revocationDate:nil,expirationDate:past,now:now))
        precondition(!SubscriptionTerm.isActive(revocationDate:nil,expirationDate:now,now:now))
        precondition(!SubscriptionTerm.isActive(revocationDate:past,expirationDate:future,now:now))
        precondition(SubscriptionTerm.isActive(revocationDate:nil,expirationDate:future,now:now))
        precondition(SubscriptionTerm.isActive(revocationDate:nil,expirationDate:nil,now:now))
    }
    static func persistence(_ url:URL) throws {
        let storage=Storage(file:url)
        var b=Binder()
        precondition(b.valid && b.allows(false))
        let r=Room(x:0.125,y:5/25.4)
        for pattern in patterns.indices {
            var room=r
            room.pattern=pattern
            b.put(room)
            precondition(b.allows(false)==(pattern<3) && b.allows(true))
        }
        var obstacle=r
        obstacle.holes=[Hole(name:"Tub",x:5,y:5,w:24,h:16)]
        b.put(obstacle)
        precondition(!b.allows(false) && b.allows(true))
        b.put(r); precondition(b.allows(false))
        try storage.write(b)
        precondition(storage.recover()==b)
        var copy=r; copy.id=UUID().uuidString
        b.put(copy); precondition(!b.allows(false) && b.allows(true))
        let restored=try storage.decode(JSONEncoder().encode(b))
        precondition(restored==b && restored.rooms.count==5)
        try storage.write(b)
        b.remove(copy); b.selected=r.id
        try Data("bad".utf8).write(to:url)
        precondition(storage.recover()==b)
        var clock=ReviewClock(first:0,active:299)
        precondition(!clock.due(259200))
        clock.active=300
        precondition(!clock.due(259199) && clock.due(259200))
        clock.last=259200
        precondition(!clock.due(2851199) && clock.due(2851200))
    }
    static func performance() {
        precondition(!Thread.isMainThread)
        let start=DispatchTime.now().uptimeNanoseconds
        let plan=Geometry.compute(Room(pattern:4,w:240,h:240,l:6,b:3))
        let bom=plan.bom(true,false)
        let ms=Double(DispatchTime.now().uptimeNanoseconds-start)/1e6
        print("Herringbone + BOM, \(plan.tiles.count) tiles, \(ms) ms")
        precondition(plan.tiles.count==3189 && bom.boxes==424 && ms<150)
    }
}
