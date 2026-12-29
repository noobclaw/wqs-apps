import Foundation

struct Piece {
    let parts: [[P]]
    let w,h,area: Double
    let whole,sliver,vertical: Bool
    let base: P
}
struct Plan {
    let room: Room
    let tiles: [Piece]
    let area: Double
    let reuse: Int
    let whole: Int
    let slivers: Int
    func updated(_ new:Room) -> Plan? {
        var r=room
        r.waste=new.waste; r.perBox=new.perBox; r.coverage=new.coverage; r.trowel=new.trowel
        guard r==new else { return nil }
        return Plan(room:r,tiles:tiles,area:area,reuse:reuse,whole:whole,slivers:slivers)
    }
    var cuts: Int { tiles.count-whole }
    func bom(_ pro: Bool,_ metric: Bool) -> BOM { BOM(self,pro,metric) }
}
struct BOM {
    let total,boxes,mortar,bags: Int
    let weight,volume: Double
    init(_ plan: Plan,_ pro: Bool,_ metric: Bool) {
        let r=plan.room, ft=plan.area/144
        total=Int(ceil(Double(plan.tiles.count-(pro ? plan.reuse : 0))*Double(100+r.waste)/100))
        let capacity=r.coverage>0 ? r.coverage*144/(r.l*r.b) : Double(r.perBox)
        boxes=Int(ceil(Double(total)/capacity))
        let factor=metric ? 0.45359237 : 1
        mortar=Int(ceil(ft/[85.0,60,45][r.trowel]*50*factor/(metric ? 20 : 50)))
        volume=r.g*r.depth*(r.l+r.b)/((r.l+r.g)*(r.b+r.g))*plan.area
        weight=volume/1728*100*factor
        bags=Int(ceil(weight/(metric ? 5 : 10)))
    }
}

enum Geometry {
    static func simple(_ p: [P]) -> Bool {
        func cross(_ a:P,_ b:P,_ c:P) -> Double { (b.x-a.x)*(c.y-a.y)-(c.x-a.x)*(b.y-a.y) }
        for i in p.indices {
            let a=p[i], b=p[(i+1)%p.count]
            if a==b { return false }
            for j in p.indices where j>i+1 && !(i==0 && j==p.count-1) {
                let c=p[j], d=p[(j+1)%p.count]
                if max(a.x,b.x)<min(c.x,d.x) || max(c.x,d.x)<min(a.x,b.x) ||
                    max(a.y,b.y)<min(c.y,d.y) || max(c.y,d.y)<min(a.y,b.y) { continue }
                if cross(a,b,c)*cross(a,b,d)<=0 && cross(c,d,a)*cross(c,d,b)<=0 { return false }
            }
        }
        return area(p)>1e-8
    }
    static func area(_ p: [P]) -> Double {
        guard var a=p.last else { return 0 }
        var sum=0.0
        for b in p { sum+=a.x*b.y-b.x*a.y; a=b }
        return abs(sum)*0.5
    }
    // One Sutherland–Hodgman half-plane pass. Boundaries are inclusive.
    static func clip(_ p:[P],_ x:Bool,_ edge:Double,_ lower:Bool) -> [P] {
        guard var a=p.last else { return [] }
        var u=(x ? a.x : a.y)-edge
        var result=[P]()
        for b in p {
            let v=(x ? b.x : b.y)-edge
            if u*v<0 {
                let t=u/(u-v)
                result.append(P(a.x+t*(b.x-a.x),a.y+t*(b.y-a.y)))
            }
            if lower ? v>=0 : v<=0 { result.append(b) }
            a=b; u=v
        }
        return result
    }
    // Between consecutive x events the order of wall crossings cannot change.
    // Each obstacle spans the entire slab or none of it. Split on its y limits.
    static func slabs(_ r:Room) -> [[P]] {
        let walls=r.walls
        let xs=Set(walls.map(\.x)+r.holes.flatMap { [$0.x,$0.x+$0.w] }).sorted()
        var output=[[P]]()
        for (a,b) in zip(xs,xs.dropFirst()) {
            let m=(a+b)/2
            var ends=[P]()
            var p=walls.last!
            for q in walls {
                if (p.x<m) != (q.x<m) {
                    let slope=(q.y-p.y)/(q.x-p.x)
                    ends.append(P(p.y+(a-p.x)*slope,p.y+(b-p.x)*slope))
                }
                p=q
            }
            ends.sort { $0.x+$0.y < $1.x+$1.y }
            for j in stride(from:1,to:ends.count,by:2) {
                let lo=ends[j-1], hi=ends[j]
                var chunks=[[P(a,lo.x),P(b,lo.y),P(b,hi.y),P(a,hi.x)]]
                for h in r.holes where h.x<m && m<h.x+h.w {
                    chunks=chunks.flatMap { [clip($0,false,h.y,false),clip($0,false,h.y+h.h,true)] }.filter { area($0)>1e-9 }
                }
                output+=chunks
            }
        }
        return output
    }
    struct Region {
        let p: [P]
        let left,right,bottom,top: Double
        init(_ points:[P]) {
            p=points
            let xs=p.map(\.x), ys=p.map(\.y)
            left=xs.min()!; right=xs.max()!; bottom=ys.min()!; top=ys.max()!
        }
    }
    static func compute(_ r:Room) -> Plan {
        let origin=r.origin, rotated=r.pattern>=3
        let c=sqrt(0.5)
        func local(_ p:P) -> P {
            let x=p.x-origin.x, y=p.y-origin.y
            return rotated ? P((x+y)*c,(y-x)*c) : P(x,y)
        }
        func world(_ p:P) -> P {
            let x=rotated ? (p.x-p.y)*c : p.x
            let y=rotated ? (p.x+p.y)*c : p.y
            return P(origin.x+x,origin.y+y)
        }
        let cells=slabs(r)
        let regions=cells.map { Region($0.map(local)) }
        let net=cells.reduce(0) { $0+area($1) }
        let L=r.l+r.g, W=r.b+r.g, full=r.l*r.b
        var tiles=[Piece](), widths=[Double]()
        var whole=0, slivers=0
        func place(_ x:Double,_ y:Double,_ vertical:Bool=false) {
            let right=x+(vertical ? r.b : r.l), top=y+(vertical ? r.l : r.b)
            var parts=[[P]](), sum=0.0
            var x0=right,x1=x,y0=top,y1=y
            for cell in regions {
                if cell.left>=right || cell.right<=x || cell.bottom>=top || cell.top<=y { continue }
                var p=cell.p
                if cell.left<x { p=clip(p,true,x,true) }
                if cell.right>right { p=clip(p,true,right,false) }
                if cell.bottom<y { p=clip(p,false,y,true) }
                if cell.top>top { p=clip(p,false,top,false) }
                let size=area(p)
                if size<=1e-8 { continue }
                sum+=size
                for v in p {
                    x0=min(x0,v.x); x1=max(x1,v.x); y0=min(y0,v.y); y1=max(y1,v.y)
                }
                parts.append(p.map(world))
            }
            if parts.isEmpty { return }
            let w=vertical ? y1-y0 : x1-x0, h=vertical ? x1-x0 : y1-y0
            let intact=sum+1e-8>=full*0.995
            let thin=min(w,h)+1e-8<min(r.l,r.b)*0.25
            if intact { whole+=1 } else { widths.append(w) }
            if thin { slivers+=1 }
            tiles.append(Piece(parts:parts,w:w,h:h,area:sum,whole:intact,sliver:thin,vertical:vertical,base:P(x,y)))
        }
        let bounds=r.walls.map(local)
        func range(_ values:[Double],_ step:Double) -> ClosedRange<Int> {
            (Int(floor(values.min()!/step))-2)...(Int(ceil(values.max()!/step))+2)
        }
        if r.pattern==4 {
            // Motif H(0,0), V(L,0). Basis (L,L), (-W,W), determinant 2LW.
            // Inverse basis gives finite bounds independent of locked offsets.
            let rows=range(bounds.map { $0.x+$0.y },2*L)
            let cols=range(bounds.map { $0.y-$0.x },2*W)
            for i in (rows.lowerBound-Int(ceil(W/(2*L))))...rows.upperBound {
                let a=Double(i)*L
                // Extend for long, narrow tiles at the outer edges.
                let pad=Int(ceil(L/(2*W)))
                for j in (cols.lowerBound-pad)...(cols.upperBound+pad) {
                    let b=Double(j)*W
                    place(a-b,a+b)
                    place(a-b+L,a+b,true)
                }
            }
        } else {
            let rows=range(bounds.map(\.y),W), cols=range(bounds.map(\.x),L)
            let period=[1,2,3,1][r.pattern]
            for j in rows {
                let shift=Double((j%period+period)%period)/Double(period)
                for i in cols { place((Double(i)+shift)*L,Double(j)*W) }
            }
        }
        widths.sort()
        var left=0,right=widths.count-1,reuse=0
        while left<right {
            if widths[left]+widths[right]+0.125<=r.l+1e-8 { left+=1; reuse+=1 }
            right-=1
        }
        return Plan(room:r,tiles:tiles,area:net,reuse:reuse,whole:whole,slivers:slivers)
    }
}
