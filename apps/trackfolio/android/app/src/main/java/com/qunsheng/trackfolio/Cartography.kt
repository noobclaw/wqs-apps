package com.qunsheng.trackfolio

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PointF
import android.graphics.Rect
import android.graphics.Typeface
import java.io.File
import kotlin.math.*

private val mint=Color.rgb(90,222,177)
private val ink=Color.rgb(7,44,37)
private val ember=Color.rgb(238,91,32)
private const val white=Color.WHITE

class Projection(val a: Analysis,val cx: Float,val cy: Float,val scale: Double) {
    fun x(i: Int)=cx+((a.x[i]-a.minX-a.width/2)*scale).toFloat()
    fun y(i: Int)=cy+((a.y[i]-a.minY-a.height/2)*scale).toFloat()
    fun mark(p: Point): PointF {
        val first=a.points[0]
        var delta=p.lon-first.lon
        if (abs(delta)>180) delta+=if (delta>0) -360 else 360
        val dx=delta*cos(first.lat*PI/180)*111195
        return PointF(x(0)+(dx*scale).toFloat(),y(0)+((first.lat-p.lat)*111195*scale).toFloat())
    }
}

class Painter(val c: Canvas,val map: Projection) {
    private val a=map.a
    private val pen=Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeCap=Paint.Cap.ROUND }
    private fun disk(x: Float,y: Float,r: Float,tint: Int) {
        pen.color=tint
        pen.style=Paint.Style.FILL
        c.drawCircle(x,y,r,pen)
    }
    private fun label(text: String,x: Float,y: Float,size: Float,tint: Int,limit: Float=400f,mono: Boolean=true,halo: Int?=null) {
        pen.typeface=if (mono) Typeface.MONOSPACE else Typeface.DEFAULT_BOLD
        pen.textSize=size
        val n=pen.breakText(text,true,limit,null)
        val value=if (n<text.length) text.take(max(0,n-1))+"…" else text
        if (halo!=null) {
            pen.color=halo
            pen.style=Paint.Style.STROKE
            pen.strokeWidth=3f
            c.drawText(value,x,y,pen)
        }
        pen.style=Paint.Style.FILL
        pen.color=tint
        c.drawText(value,x,y,pen)
    }
    private fun terrain() {
        val radius=(map.scale*max(a.width,a.height)*0.48).coerceIn(52.0,720.0)
        val path=Path()
        for (part in doubleArrayOf(.16,.57,.84)) {
            val i=a.index(part)
            c.save()
            c.translate(map.x(i),map.y(i))
            c.rotate((part*220).toFloat())
            c.scale(1f,.65f)
            for (ring in 1..14) {
                val r=radius*ring/14
                path.rewind()
                for (j in 0..96) {
                    val angle=j*PI/48
                    val d=r*(1+.09*sin(4*angle+part)+.05*cos(7*angle+r/60))
                    val x=(d*cos(angle)).toFloat()
                    val y=(d*sin(angle)).toFloat()
                    if (j==0) path.moveTo(x,y) else path.lineTo(x,y)
                }
                pen.color=if (a.value(i,0)>.5) 0x04ffffff else 0x045adeb1
                pen.style=Paint.Style.FILL
                c.drawPath(path,pen)
                pen.style=Paint.Style.STROKE
                pen.strokeWidth=.6f
                pen.color=0x29072c25
                c.drawPath(path,pen)
            }
            c.restore()
        }
    }
    private fun route(mode: Int=0,trim: IntRange?=null,card: Boolean=false) {
        val hsv=floatArrayOf(0f,.84f,.9f)
        for (pass in 0..1) {
            var prev=0
            pen.strokeWidth=if (card) (if (pass==0) 23f else 13f) else (if (pass==0) 8f else 5f)
            for (i in a.visible) {
                if (i!=0 && !a.points[i].start) {
                    hsv[0]=(1f-a.value(i,mode).toFloat().coerceIn(0f,1f))*170
                    pen.color=when {
                        pass==0 -> if (card) ink else white
                        card -> Color.rgb(255,174,66)
                        trim!=null && i !in trim -> Color.LTGRAY
                        else -> Color.HSVToColor(hsv)
                    }
                    c.drawLine(map.x(prev),map.y(prev),map.x(i),map.y(i),pen)
                }
                prev=i
            }
        }
        for (i in listOf(0,a.points.lastIndex)) {
            val x=map.x(i)
            val y=map.y(i)
            disk(x,y,if (card) 21f else 10f,white)
            disk(x,y,if (card) 13f else 8f,if (i==0) ink else ember)
            if (!card) label(if (i==0) "▶" else "■",x-4,y+3,10f,white)
        }
    }
    fun stage(w: Float,h: Float,u: Units,mode: Int,index: Int,trim: IntRange?,focus: Int,dark: Boolean) {
        val fg=if (dark) white else ink
        val bg=if (dark) ink else white
        terrain()
        route(mode,trim)
        for (m in a.track.marks) {
            val p=map.mark(m.point)
            disk(p.x,p.y,6f,white)
            disk(p.x,p.y,4f,ink)
            label(m.name,(p.x-24).coerceIn(6f,max(6f,w-157)),p.y-10,11f,fg,145f,false,bg)
        }
        if (trim!=null) {
            for (i in listOf(trim.first,trim.last)) {
                val x=map.x(i)
                val y=map.y(i)
                disk(x,y,13f,white)
                disk(x,y,11f,ember)
                label(if (i==trim.first) "A" else "B",x-4,y+5,13f,white)
            }
        } else {
            val p=a.track.marks.getOrNull(focus)?.let { map.mark(it.point) } ?: PointF(map.x(index),map.y(index))
            disk(p.x,p.y,10f,white)
            disk(p.x,p.y,7f,ember)
            val left=(p.x-94).coerceIn(4f,max(4f,w-92))
            pen.color=ink
            c.drawRoundRect(left,p.y-14,left+81,p.y+13,14f,14f,pen)
            label(u.altitude(a.points[index].ele ?: 0.0),left+9,p.y+4,12f,white)
        }
        val metres=54/map.scale
        val digits=(ceil(log10(1609/metres)).toInt()+1).coerceIn(1,6)
        label(u.length(metres,digits),13f,h-37,10f,fg,halo=bg)
        pen.strokeWidth=1.6f
        c.drawLine(14f,h-29,68f,h-29,pen)
        disk(w-34,h-37,21f,bg)
        label("N",w-37,h-45,9f,fg)
        label("▲",w-40,h-33,12f,ember)
        label("▼",w-40,h-23,12f,fg)
    }
    fun printCard(context: Context,u: Units,hide: Boolean) {
        label(a.track.name,52f,98f,54f,white,980f,false)
        route(card=true)
        if (!hide) {
            val first=a.points.first()
            label(first.lat.fmt(6)+"   "+first.lon.fmt(6),55f,153f,29f,mint,960f)
            for (m in a.track.marks) {
                val p=map.mark(m.point)
                disk(p.x,p.y,12f,mint)
                label(m.name,p.x-30,p.y-19,25f,white,300f,false,ink)
            }
        }
        pen.color=ink
        c.drawRoundRect(32f,912f,1048f,1322f,44f,44f,pen)
        val path=Path()
        path.moveTo(80f,1060f)
        for (i in a.visible) path.lineTo(80+920*a.fraction(i).toFloat(),1060-110*a.value(i,0).toFloat())
        pen.color=mint
        pen.style=Paint.Style.STROKE
        pen.strokeWidth=6f
        c.drawPath(path,pen)
        val values=listOf(u.length(a.total),"+"+u.altitude(a.gain),a.steep.fmt()+"%")
        val keys=listOf(R.string.distance,R.string.ascent,R.string.steep)
        for (i in 0..2) {
            val x=79f+322*i
            label(context.getString(keys[i]),x,1133f,27f,mint,305f,false)
            label(values[i],x,1196f,42f,white,315f)
        }
        label(context.getString(R.string.made),80f,1270f,26f,white,940f,false)
    }
}

fun renderCard(context: Context,a: Analysis,u: Units,hide: Boolean=true): File {
    val bitmap=Bitmap.createBitmap(1080,1350,Bitmap.Config.ARGB_8888)
    val canvas=Canvas(bitmap)
    val relief=BitmapFactory.decodeResource(context.resources,R.drawable.printmap)
    canvas.drawBitmap(relief,null,Rect(0,0,1080,1350),null)
    relief.recycle()
    val map=Projection(a,540f,525f,min(890/a.width,640/a.height))
    Painter(canvas,map).printCard(context,u,hide)
    val directory=File(context.cacheDir,"cards").apply { mkdirs() }
    val file=File.createTempFile("TrackFolio-",".png",directory)
    file.outputStream().use { check(bitmap.compress(Bitmap.CompressFormat.PNG,100,it)) }
    bitmap.recycle()
    return file
}
