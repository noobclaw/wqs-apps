package com.qunsheng.tilegrid

import kotlin.math.*

data class Piece(val parts:List<List<P>>,val w:Double,val h:Double,val area:Double,
                 val whole:Boolean,val sliver:Boolean,val vertical:Boolean,val base:P)
class Plan(val room:Room,val tiles:List<Piece>,val area:Double,val reuse:Int,val whole:Int,val slivers:Int) {
    fun updated(new:Room):Plan? {
        val r=room.copy(waste=new.waste,perBox=new.perBox,coverage=new.coverage,trowel=new.trowel)
        return if(r==new) Plan(r,tiles,area,reuse,whole,slivers) else null
    }
    val cuts get()=tiles.size-whole
    fun bom(pro:Boolean,metric:Boolean)=BOM(this,pro,metric)
}
class BOM(plan:Plan,pro:Boolean,metric:Boolean) {
    private val r=plan.room
    private val factor=if(metric) 0.45359237 else 1.0
    val total=ceil((plan.tiles.size-(if(pro) plan.reuse else 0))*(100+r.waste)/100.0).toInt()
    private val capacity=if(r.coverage>0) r.coverage*144/(r.l*r.b) else r.perBox.toDouble()
    val boxes=ceil(total/capacity).toInt()
    val mortar=ceil(plan.area/144/listOf(85.0,60.0,45.0)[r.trowel]*50*factor/(if(metric) 20 else 50)).toInt()
    val volume=r.g*r.depth*(r.l+r.b)/((r.l+r.g)*(r.b+r.g))*plan.area
    val weight=volume/1728*100*factor
    val bags=ceil(weight/(if(metric) 5 else 10)).toInt()
}

object Geometry {
    fun simple(p:List<P>):Boolean {
        fun cross(a:P,b:P,c:P)=(b.x-a.x)*(c.y-a.y)-(c.x-a.x)*(b.y-a.y)
        for(i in p.indices) {
            val a=p[i]; val b=p[(i+1)%p.size]
            if(a==b) return false
            for(j in i+2 until p.size) {
                if(i==0 && j==p.lastIndex) continue
                val c=p[j]; val d=p[(j+1)%p.size]
                if(max(a.x,b.x)<min(c.x,d.x) || max(c.x,d.x)<min(a.x,b.x) ||
                    max(a.y,b.y)<min(c.y,d.y) || max(c.y,d.y)<min(a.y,b.y)) continue
                if(cross(a,b,c)*cross(a,b,d)<=0 && cross(c,d,a)*cross(c,d,b)<=0) return false
            }
        }
        return area(p)>1e-8
    }
    fun area(p:List<P>):Double {
        var a=p.lastOrNull() ?: return 0.0
        var sum=0.0
        for(b in p) { sum+=a.x*b.y-b.x*a.y; a=b }
        return abs(sum)*0.5
    }
    // Sutherland–Hodgman against a tile edge or obstacle boundary.
    private fun clip(p:List<P>,x:Boolean,edge:Double,lower:Boolean):List<P> {
        var a=p.lastOrNull() ?: return emptyList()
        var u=(if(x) a.x else a.y)-edge
        val result=ArrayList<P>(8)
        for(b in p) {
            val v=(if(x) b.x else b.y)-edge
            if(u*v<0) {
                val t=u/(u-v)
                result.add(P(a.x+t*(b.x-a.x),a.y+t*(b.y-a.y)))
            }
            if(if(lower) v>=0 else v<=0) result.add(b)
            a=b; u=v
        }
        return result
    }
    private fun slabs(r:Room):List<List<P>> {
        val walls=r.walls
        val xs=(walls.map { it.x }+r.holes.flatMap { listOf(it.x,it.x+it.w) }).distinct().sorted()
        val output=mutableListOf<List<P>>()
        for((a,b) in xs.zipWithNext()) {
            val m=(a+b)/2
            val ends=mutableListOf<P>()
            var p=walls.last()
            for(q in walls) {
                if((p.x<m)!=(q.x<m)) {
                    val slope=(q.y-p.y)/(q.x-p.x)
                    ends.add(P(p.y+(a-p.x)*slope,p.y+(b-p.x)*slope))
                }
                p=q
            }
            ends.sortBy { it.x+it.y }
            for(j in 1 until ends.size step 2) {
                val lo=ends[j-1]; val hi=ends[j]
                var chunks=listOf(listOf(P(a,lo.x),P(b,lo.y),P(b,hi.y),P(a,hi.x)))
                for(h in r.holes) if(h.x<m && m<h.x+h.w) {
                    chunks=chunks.flatMap { listOf(clip(it,false,h.y,false),clip(it,false,h.y+h.h,true)) }
                        .filter { area(it)>1e-9 }
                }
                output.addAll(chunks)
            }
        }
        return output
    }
    private class Region(val p:List<P>) {
        val left=p.minOf { it.x }; val right=p.maxOf { it.x }
        val bottom=p.minOf { it.y }; val top=p.maxOf { it.y }
    }
    fun compute(r:Room):Plan {
        val origin=r.origin; val rotated=r.pattern>=3; val c=sqrt(0.5)
        fun local(p:P):P {
            val x=p.x-origin.x; val y=p.y-origin.y
            return if(rotated) P((x+y)*c,(y-x)*c) else P(x,y)
        }
        fun world(p:P):P {
            val x=if(rotated) (p.x-p.y)*c else p.x
            val y=if(rotated) (p.x+p.y)*c else p.y
            return P(origin.x+x,origin.y+y)
        }
        val cells=slabs(r)
        val regions=cells.map { Region(it.map(::local)) }
        val net=cells.sumOf(::area)
        val L=r.l+r.g; val W=r.b+r.g; val full=r.l*r.b
        val tiles=mutableListOf<Piece>(); val widths=mutableListOf<Double>()
        var whole=0; var slivers=0
        fun place(x:Double,y:Double,vertical:Boolean=false) {
            val right=x+(if(vertical) r.b else r.l); val top=y+(if(vertical) r.l else r.b)
            val parts=mutableListOf<List<P>>()
            var sum=0.0
            var x0=right; var x1=x; var y0=top; var y1=y
            for(cell in regions) {
                if(cell.left>=right || cell.right<=x || cell.bottom>=top || cell.top<=y) continue
                var p=cell.p
                if(cell.left<x) p=clip(p,true,x,true)
                if(cell.right>right) p=clip(p,true,right,false)
                if(cell.bottom<y) p=clip(p,false,y,true)
                if(cell.top>top) p=clip(p,false,top,false)
                val size=area(p)
                if(size<=1e-8) continue
                sum+=size
                for(v in p) {
                    x0=min(x0,v.x); x1=max(x1,v.x); y0=min(y0,v.y); y1=max(y1,v.y)
                }
                parts.add(p.map(::world))
            }
            if(parts.isEmpty()) return
            val w=if(vertical) y1-y0 else x1-x0
            val h=if(vertical) x1-x0 else y1-y0
            val intact=sum+1e-8>=full*0.995
            val thin=min(w,h)+1e-8<min(r.l,r.b)*0.25
            if(intact) whole++ else widths.add(w)
            if(thin) slivers++
            tiles.add(Piece(parts,w,h,sum,intact,thin,vertical,P(x,y)))
        }
        val bounds=r.walls.map(::local)
        fun range(values:List<Double>,step:Double)=floor(values.min()/step).toInt()-2..ceil(values.max()/step).toInt()+2
        if(r.pattern==4) {
            // Two perpendicular tiles translated by i(L,L) + j(-W,W).
            val rows=range(bounds.map { it.x+it.y },2*L)
            val cols=range(bounds.map { it.y-it.x },2*W)
            val pad=ceil(L/(2*W)).toInt()
            for(i in rows.first-ceil(W/(2*L)).toInt()..rows.last) {
                val a=i*L
                for(j in cols.first-pad..cols.last+pad) {
                    val b=j*W
                    place(a-b,a+b)
                    place(a-b+L,a+b,true)
                }
            }
        } else {
            val rows=range(bounds.map { it.y },W); val cols=range(bounds.map { it.x },L)
            val period=listOf(1,2,3,1)[r.pattern]
            for(j in rows) {
                val shift=((j%period+period)%period).toDouble()/period
                for(i in cols) place((i+shift)*L,j*W)
            }
        }
        widths.sort()
        var left=0; var right=widths.lastIndex; var reuse=0
        while(left<right) {
            if(widths[left]+widths[right]+0.125<=r.l+1e-8) { left++; reuse++ }
            right--
        }
        return Plan(r,tiles,net,reuse,whole,slivers)
    }
}
