package com.qunsheng.tilegrid

import java.util.Locale
import java.util.UUID
import kotlinx.serialization.Serializable
import kotlin.math.*

val patterns = listOf("grid","half","third","diagonal","herring")
val shapes = listOf("rectangle","ell","tee","custom")
val units = listOf("feet","inches","metric")
val languages = listOf("en","zh-Hant","zh-Hans","ja","ko","de","fr","es","pt-BR","it")
val languageNames = listOf("English","繁體中文","简体中文","日本語","한국어","Deutsch","Français","Español","Português (Brasil)","Italiano")
val joints = listOf(1,2,3,4,6,8).map { it/16.0 }
const val PRODUCT = "com.qunsheng.tilegrid.pro_unlock"

@Serializable data class P(val x:Double,val y:Double)
@Serializable data class Hole(val name:String,val x:Double,val y:Double,val w:Double,val h:Double)
@Serializable data class Room(
    val id:String=UUID.randomUUID().toString(), val name:String="", val isSample:Boolean=false,
    val shape:Int=0,val pattern:Int=0,val w:Double=120.0,val h:Double=96.0,
    val notchW:Double=48.0,val notchH:Double=40.0,
    val vertices:List<P> = listOf(P(0.0,0.0),P(120.0,0.0),P(120.0,96.0),P(0.0,96.0)),
    val holes:List<Hole> = emptyList(),
    val l:Double=12.0,val b:Double=12.0,val g:Double=0.125,val depth:Double=0.375,
    val center:Boolean=true,val x:Double=0.0,val y:Double=0.0,
    val waste:Int=10,val perBox:Int=8,val coverage:Double=0.0,val trowel:Int=1
) {
    val walls:List<P> get() {
        val right=P(w,h); val top=P(0.0,h); val base=P(0.0,0.0); val d=notchW/2
        return when(shape) {
            1 -> listOf(base,P(w-notchW,0.0),P(w-notchW,notchH),P(w,notchH),right,top)
            2 -> listOf(P(d,0.0),P(w-d,0.0),P(w-d,notchH),P(w,notchH),right,top,P(0.0,notchH),P(d,notchH))
            3 -> vertices
            else -> listOf(base,P(w,0.0),right,top)
        }
    }
    val origin get()=P(x+(if(center) w/2 else 0.0),y+(if(center) h/2 else 0.0))
    val valid:Boolean get() {
        if(shape !in 0..3 || pattern !in 0..4 || trowel !in 0..2 ||
            w !in 1.0..2400.0 || h !in 1.0..2400.0 || l !in 0.25..240.0 || b !in 0.25..240.0 ||
            g !in 0.0..2.0 || depth !in 0.01..5.0 || abs(x)>10000 || abs(y)>10000 ||
            waste !in 0..50 || perBox !in 1..10000 || (coverage!=0.0 && coverage !in 0.01..10000.0) ||
            (w+l+b)*(h+l+b)/((l+g)*(b+g))>50000 || name.length>100 ||
            holes.size>20 || vertices.size !in 3..64 ||
            holes.any { it.name.length>60 || it.x<0 || it.y<0 || it.w<=0 || it.h<=0 || it.x+it.w>w || it.y+it.h>h }) return false
        if(shape==1 || shape==2) return notchW>0 && notchW<w && notchH>0 && notchH<h
        if(shape!=3) return true
        return vertices.minOf{it.x}==0.0 && vertices.minOf{it.y}==0.0 &&
            vertices.maxOf{it.x}==w && vertices.maxOf{it.y}==h && Geometry.simple(vertices)
    }
}
val demos = listOf(
    Room("bath",isSample=true,shape=1,pattern=4,w=148.5,h=120.0,
        holes=listOf(Hole("tub",0.0,90.0,60.0,30.0),Hole("vanity",126.5,72.0,22.0,48.0)),
        l=23.875,b=7.875,x=0.375,y=-0.125),
    Room("kitchen",isSample=true,pattern=1,w=216.0,h=24.0,l=6.0,b=3.0,perBox=80),
    Room("entry",isSample=true,pattern=3,w=96.0,h=72.0)
)
@Serializable data class Binder(
    val rooms:List<Room> = demos,val selected:String="bath",val unit:Int=0,val lang:String="en"
) {
    val room get()=rooms.first { it.id==selected }
    val valid get() = unit in units.indices && lang in languages && rooms.any { it.id==selected } &&
        rooms.distinctBy { it.id }.size==rooms.size && rooms.all { r ->
            r.valid && if(!r.isSample) runCatching { UUID.fromString(r.id) }.isSuccess
            else demos.find { it.id==r.id }?.copy(x=r.x,y=r.y,center=r.center,perBox=r.perBox,
                coverage=r.coverage,waste=r.waste,trowel=r.trowel)==r
        }
    fun allows(pro:Boolean):Boolean {
        val own=rooms.filterNot { it.isSample }
        return pro || (own.size<=1 && own.all { it.pattern<3 && it.holes.isEmpty() })
    }
    fun put(r:Room)=copy(rooms=if(rooms.any { it.id==r.id }) rooms.map { if(it.id==r.id) r else it } else rooms+r,selected=r.id)
    fun remove(r:Room):Binder {
        val left=rooms.filterNot { it.id==r.id }.ifEmpty { listOf(Room()) }
        return copy(rooms=left,selected=if(selected==r.id) left.first().id else selected)
    }
}

fun decimal(v:Double)=String.format(Locale.US,"%.4f",v).trimEnd('0').trimEnd('.')
fun show(v:Double,unit:Int):String {
    if(unit==2) return decimal(v*25.4)+" mm"
    val n=(abs(v)*16).roundToInt()
    val feet=if(unit==0) n/192 else 0
    val inch=n/16-feet*12
    val f=n%16
    val d=listOf(16,8,4,2,1).first { f%it==0 }
    val frac=if(f==0) "" else "${f/d}/${16/d}"
    val whole=if(inch==0 && f>0) "" else inch.toString()+(if(f>0) "-" else "")
    return (if(v<0 && n>0) "-" else "")+(if(feet>0) "$feet' " else "")+whole+frac+"\""
}
fun parseMeasure(input:String,unit:Int):Double? {
    var s=input.lowercase().trim().replace(',','.').replace("′","'").replace("″","\"")
        .replace("’","'").replace("”","\"")
    val sign=if(s.startsWith("-")) -1.0 else 1.0
    s=s.removePrefix("-")
    if(s.endsWith("mm") || s.endsWith("cm"))
        return s.dropLast(2).trim().toDoubleOrNull()?.let { sign*it/(if(s.endsWith("cm")) 2.54 else 25.4) }
    if(unit==2 && "'" !in s && "\"" !in s) return s.toDoubleOrNull()?.let { sign*it/25.4 }
    s=s.removeSuffix("\"")
    var total=0.0
    if("'" in s) {
        total=(s.substringBefore("'").toDoubleOrNull() ?: return null)*12
        s=s.substringAfter("'")
        if(s.isEmpty()) return sign*total
    }
    val fields=s.split(' ','-').filter { it.isNotEmpty() }
    if(fields.size !in 1..2) return null
    if(fields.size==2) {
        if("/" !in fields.last()) return null
        total+=fields.first().toDoubleOrNull() ?: return null
    }
    val parts=fields.last().split('/')
    if(parts.size>2) return null
    val a=parts.first().toDoubleOrNull() ?: return null
    val b=if(parts.size==2) parts[1].toDoubleOrNull() ?: return null else 1.0
    return if(b>0) sign*(total+a/b) else null
}
@Serializable data class ReviewClock(val first:Long,val active:Long=0,val last:Long?=null) {
    fun due(now:Long)=now-first>=3*86400 && active>=300 && now-(last ?: first-30*86400)>=30*86400
}
