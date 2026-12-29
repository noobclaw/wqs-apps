package com.qunsheng.tilegrid

import android.graphics.*
import android.graphics.pdf.PdfDocument
import java.io.OutputStream
import kotlin.math.*

object Drawing {
    private val blue=Color.rgb(31,78,158)
    private val amber=Color.rgb(224,138,30)
    private val ink=Color.rgb(23,46,74)
    private fun label(c:Canvas,text:String,x:Float,y:Float,width:Float,size:Float,color:Int,center:Boolean=false) {
        val paint=Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface=Typeface.create(Typeface.MONOSPACE,Typeface.BOLD)
            this.color=color
            textSize=size
            textSize*=min(1f,max(1f,width)/max(1f,measureText(text)))
            if(center) textAlign=Paint.Align.CENTER
        }
        c.drawText(text,x,y-paint.ascent(),paint)
    }
    fun scale(r:Room,w:Float,h:Float,m:Float)=max(0.001,min((w-2*m)/r.w,(h-2*m)/r.h))
    fun map(c:Canvas,p:Plan,t:Words,u:Int,w:Float,h:Float,m:Float,dark:Boolean=false,
            hero:Boolean=false,hide:Boolean=false,fixed:Double?=null,origin:Boolean=false) {
        val r=p.room; val s=fixed ?: scale(r,w,h,m)
        val left=((w-r.w*s)/2).toFloat(); val bottom=((h+r.h*s)/2).toFloat()
        fun x(v:Double)=left+(v*s).toFloat()
        fun y(v:Double)=bottom-(v*s).toFloat()
        val pen=if(dark || hero) Color.WHITE else ink
        val paper=when { hero -> blue; dark -> Color.rgb(22,24,28); else -> Color.rgb(246,243,236) }
        val paint=Paint(Paint.ANTI_ALIAS_FLAG)
        val path=Path()
        fun polygon(points:List<P>) {
            points.forEachIndexed { i,v -> if(i==0) path.moveTo(x(v.x),y(v.y)) else path.lineTo(x(v.x),y(v.y)) }
            path.close()
        }
        c.save(); c.clipRect(0f,0f,w,h)
        paint.color=paper; c.drawRect(0f,0f,w,h,paint)
        paint.color=pen; paint.alpha=23; paint.strokeWidth=max(0.5f,m/64)
        var d=0f
        while(d<max(w,h)) {
            c.drawLine(d,0f,d,h,paint); c.drawLine(0f,d,w,d,paint); d+=max(10f,m/3)
        }
        polygon(r.walls); paint.color=if(dark) ink else Color.WHITE; c.drawPath(path,paint)
        for(tile in p.tiles) {
            path.rewind()
            tile.parts.forEach { polygon(it) }
            paint.color=when { tile.sliver -> amber; r.pattern==1 && !hero -> Color.rgb(196,87,59); else -> blue }
            paint.alpha=when { tile.sliver -> 255; hero -> 220; tile.vertical -> 143; else -> 82 }
            c.drawPath(path,paint)
        }
        path.rewind(); polygon(r.walls)
        paint.style=Paint.Style.STROKE; paint.color=pen; paint.strokeWidth=max(1.5f,m/24)
        c.drawPath(path,paint)
        c.save(); c.clipPath(path)
        for(a in r.holes) {
            val rect=RectF(x(a.x),y(a.y+a.h),x(a.x+a.w),y(a.y))
            paint.style=Paint.Style.FILL; paint.color=paper; c.drawRect(rect,paint)
            paint.style=Paint.Style.STROKE; paint.color=pen; c.drawRect(rect,paint)
            c.save(); c.clipRect(rect); paint.alpha=35
            var start=rect.left-rect.height()
            while(start<rect.right) {
                c.drawLine(start,rect.top,start+rect.height(),rect.bottom,paint)
                start+=max(8f,m/4)
            }
            c.restore()
            if(!hide && m>0) label(c,t(a.name),rect.centerX(),rect.centerY()-m/7,rect.width()-4,m*0.29f,pen,true)
        }
        c.restore()
        paint.style=Paint.Style.FILL
        if(m>0) {
            paint.color=amber
            for(a in p.tiles) if(a.sliver) {
                val v=a.parts.first().first()
                c.drawCircle(x(v.x),y(v.y),m/10,paint)
            }
            fun rule(text:String,length:Float) {
                paint.color=pen; paint.strokeWidth=max(0.7f,m/48)
                for(j in listOf(0f,length)) {
                    c.drawLine(j-m/12,m/12,j+m/12,-m/12,paint)
                    c.drawLine(j,0f,if(j==0f) length*0.22f else length*0.78f,0f,paint)
                }
                label(c,text,length/2,-m/5,length*0.54f,m*0.32f,pen,true)
            }
            c.save(); c.translate(left,y(r.h)-m/2); rule(show(r.w,u),(r.w*s).toFloat()); c.restore()
            c.save(); c.translate(left-m/2,bottom); c.rotate(-90f); rule(show(r.h,u),(r.h*s).toFloat()); c.restore()
            if(r.shape==1 || r.shape==2) {
                val cut=r.notchW/(if(r.shape==2) 2 else 1)
                c.save(); c.translate(x(r.w-cut),y(r.notchH)+m/2); rule(show(cut,u),(cut*s).toFloat()); c.restore()
                val foot=r.w-r.notchW
                c.save(); c.translate(if(r.shape==2) x(cut) else left,bottom+m/2)
                rule(show(foot,u),(foot*s).toFloat()); c.restore()
                val side=r.h-r.notchH
                c.save(); c.translate(x(r.w)+m/2,y(r.notchH)); c.rotate(-90f)
                rule(show(side,u),(side*s).toFloat()); c.restore()
            }
        }
        if(origin) {
            paint.color=blue
            c.drawCircle(x(r.origin.x),y(r.origin.y),m/3,paint)
            val cx=x(r.origin.x); val cy=y(r.origin.y); val d=m/9
            paint.style=Paint.Style.STROKE; paint.color=Color.WHITE; paint.strokeWidth=m/22
            c.drawCircle(cx,cy,m/3,paint)
            c.drawRect(cx-d,cy-d/4,cx+d,cy+1.5f*d,paint)
            c.drawArc(cx-d*0.7f,cy-d,cx+d*0.7f,cy+d/2,180f,180f,false,paint)
        }
        c.restore()
    }
    fun card(p:Plan,t:Words,u:Int,hide:Boolean=true,pro:Boolean=false):Bitmap {
        val bitmap=Bitmap.createBitmap(1080,1350,Bitmap.Config.ARGB_8888)
        val c=Canvas(bitmap)
        c.drawColor(blue)
        label(c,if(hide) "TileGrid" else t.title(p.room),60f,55f,960f,64f,Color.WHITE)
        c.save(); c.translate(0f,180f)
        map(c,p,t,u,1080f,900f,104f,hero=true,hide=hide); c.restore()
        val b=p.bom(pro,u==2)
        label(c,"${t.area(p,u)}  /  ${t("boxes")}  ${b.boxes}",60f,1130f,960f,46f,Color.WHITE)
        label(c,"TileGrid   ·   ${t("total")}  ${b.total}",60f,1230f,960f,38f,Color.WHITE)
        return bitmap
    }
    fun pdf(p:Plan,t:Words,u:Int,out:OutputStream) {
        val r=p.room; val b=p.bom(true,u==2)
        fun dim(value:Double)=show(value,u)
        val required=ceil(max(72*r.w/500,72*r.h/510))
        val scales=if(u==2) listOf(5,10,20,25,50,100,200,500) else listOf(4,8,12,16,24,32,48,64,96,128,192,384)
        val ratio=scales.firstOrNull { it>=required }?.toDouble() ?: required
        val cuts=p.tiles.filterNot { it.whole }
        val pdf=PdfDocument()
        try {
            fun page(n:Int)=pdf.startPage(PdfDocument.PageInfo.Builder(612,792,n).create())
            val first=page(1)
            val c=first.canvas
            label(c,"TileGrid   /   ${t.title(r)}",32f,25f,545f,20f,blue)
            label(c,"${t(patterns[r.pattern])}    1 : ${ratio.toInt()}    ${t.area(p,u)}",32f,57f,545f,13f,ink)
            c.save(); c.translate(0f,90f)
            map(c,p,t,u,612f,610f,44f,fixed=72/ratio); c.restore()
            label(c,"${dim(r.l)} × ${dim(r.b)} × ${dim(r.depth)} / ${t("joint")} ${dim(r.g)}",32f,715f,545f,13f,ink)
            label(c,"${t("slivers")} <25%   ${p.slivers}    X ${dim(r.x)}   Y ${dim(r.y)}",32f,744f,545f,13f,amber)
            pdf.finishPage(first)
            val capacity=if(r.coverage>0) t("coverage")+" "+decimal(r.coverage*(if(u==2) 0.09290304 else 1.0))+(if(u==2) " m²" else " ft²")
                else t("perbox")+" "+r.perBox
            val lines=listOf(
                "${t("whole")} ${p.whole}    ${t("cuts")} ${p.cuts}    ${t("reuse")} ${p.reuse}",
                "${t("total")} ${b.total}    ${t("waste")} ${r.waste}%    ${t("boxes")} ${b.boxes}    $capacity",
                "${t("mortar")} ${b.mortar} × ${if(u==2) "20 kg" else "50 lb"}    ${t("trowel")} ${dim(joints[r.trowel+3])}",
                "${t("grout")} ${decimal(b.weight)} ${if(u==2) "kg" else "lb"}    ${b.bags} × ${if(u==2) "5 kg" else "10 lb"}"
            )
            for(start in 0 until max(1,cuts.size) step 30) {
                val next=page(2+start/30)
                val canvas=next.canvas
                label(canvas,"${t("materials")}   /   ${t.title(r)}",32f,25f,545f,18f,blue)
                lines.forEachIndexed { n,line -> label(canvas,line,32f,60f+n*20,545f,12f,ink) }
                label(canvas,"${t("cutlist")}   L × W   /   X, Y   /   °",32f,155f,545f,15f,blue)
                for(i in start until min(start+30,cuts.size)) {
                    val a=cuts[i]; val point=a.parts[0][0]
                    val angle=(if(r.pattern>=3) 45 else 0)+(if(a.vertical) 90 else 0)
                    val line="C-${i+1}   ${dim(a.w)} × ${dim(a.h)}   /   ${dim(point.x)}, ${dim(point.y)}   /   $angle°"
                    label(canvas,line,32f,186f+(i-start)*19,545f,11f,if(a.sliver) amber else ink)
                }
                pdf.finishPage(next)
            }
            pdf.writeTo(out)
        } finally {
            pdf.close()
        }
    }
}
