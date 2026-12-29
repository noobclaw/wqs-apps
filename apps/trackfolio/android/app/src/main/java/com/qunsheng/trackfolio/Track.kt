package com.qunsheng.trackfolio

import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.OffsetDateTime
import java.util.Locale
import java.util.UUID
import kotlin.math.*

val samples = listOf("Dolomites_Seceda_Loop.gpx","Kyoto_Fushimi_Ridge.kml","Alpine_Pass_Garmin_Route.gpx")

@Serializable
data class Point(val lat: Double, val lon: Double, val ele: Double? = null,
                 val time: String? = null, val start: Boolean = false) {
    fun valid() = abs(lat)<=90 && abs(lon)<=180 && abs(ele ?: 0.0)<100000
    fun distance(q: Point): Double {
        val k = PI/180
        val a = sin((q.lat-lat)*k/2)
        val b = sin((q.lon-lon)*k/2)
        val h = a*a + cos(lat*k)*cos(q.lat*k)*b*b
        return 12742000 * asin(sqrt(min(1.0,h)))
    }
    fun seconds() = time?.let { stamp ->
        runCatching { OffsetDateTime.parse(stamp).toInstant().toEpochMilli() / 1000.0 }
            .recoverCatching { Instant.parse(stamp).toEpochMilli() / 1000.0 }
            .getOrNull()
    }
}
@Serializable
data class Mark(val point: Point, val name: String, val note: String = "")

@Serializable
data class Track(val name: String, val points: List<Point>, val marks: List<Mark> = emptyList(),
                 val isSample: Boolean = false, val id: String = UUID.randomUUID().toString()) {
    fun validate(): Track {
        require(UUID.fromString(id).toString().equals(id,true) && name.isNotBlank() &&
            points.size>=2 && points.all { it.valid() } && marks.all { it.point.valid() })
        return this
    }
    fun nearest(p: Point) = points.indices.minBy { points[it].distance(p) }
    fun trim(range: IntRange, keep: Boolean): Track {
        val selected = if (keep) marks.filter { nearest(it.point) in range } else emptyList()
        val part = points.slice(range).toMutableList()
        part[0] = part.first().copy(start=true)
        return Track("$name · ✂",part,selected,isSample)
    }
    fun split(i: Int): List<Track> {
        if (i<=0 || i>=points.lastIndex) return emptyList()
        return listOf(trim(0..i,true).copy(name="$name · A"),trim(i..points.lastIndex,true).copy(name="$name · B"))
    }
    fun reverse() = Track("$name ↶",points.reversed().mapIndexed { i,p ->
        p.copy(time=points[i].time,start=i==0 || points[points.size-i].start)
    },marks.reversed(),isSample)
    fun merge(t: Track): Track {
        val q = t.points.first().copy(start=false)
        val tail = if (points.last().copy(start=false)==q) t.points.drop(1) else listOf(q)+t.points.drop(1)
        return Track("$name + ${t.name}",points+tail,(marks+t.marks).distinct(),isSample && t.isSample)
    }
}
private class TimeReader {
    private var day=""
    private var midnight=0.0
    private fun pair(t: String,i: Int): Int {
        val a=t[i]-'0'
        val b=t[i+1]-'0'
        return if (a in 0..9 && b in 0..9) 10*a+b else 100
    }
    fun read(p: Point): Double? {
        val t=p.time ?: return null
        if (t.length!=20 || t[19]!='Z' || t[10]!='T' || t[13]!=':' || t[16]!=':') return p.seconds()
        val h=pair(t,11)
        val m=pair(t,14)
        val s=pair(t,17)
        if (h>23 || m>59 || s>59) return p.seconds()
        val seconds=h*3600+m*60+s
        if (!t.regionMatches(0,day,0,10)) {
            midnight=(p.seconds() ?: return null)-seconds
            day=t.substring(0,10)
        }
        return midnight+seconds
    }
}
class Analysis(val track: Track) {
    val points = track.points
    val distance = DoubleArray(points.size)
    val grade = DoubleArray(points.size)
    val speed = DoubleArray(points.size)
    val x = DoubleArray(points.size)
    val y = DoubleArray(points.size)
    var minX = 0.0
    var minY = 0.0
    val width: Double
    val height: Double
    var gain = 0.0
    var loss = 0.0
    var low = Double.POSITIVE_INFINITY
    var high = Double.NEGATIVE_INFINITY
    var steep = 0.0
    var fastest = 0.0
    var duration = 0.0
    val visible = mutableListOf<Int>()
    val total get() = distance.last()
    val clock get() = if (duration==0.0) "—" else duration.toLong().let {
        "%02d:%02d:%02d".format(Locale.ROOT,it/3600,it/60%60,it%60)
    }
    init {
        val first = points.first()
        val k = cos(first.lat*PI/180)*111195
        var prev = first
        var lastTime: Double? = null
        var peak: Double? = null
        var direction = 0
        var sum = 0.0
        var east = 0.0
        val timeReader=TimeReader()
        points.forEachIndexed { i,p ->
            val d = if (p.start) 0.0 else prev.distance(p)
            sum += d
            distance[i] = sum
            var delta = p.lon-prev.lon
            if (abs(delta)>180) delta += if (delta>0) -360 else 360
            east += k*delta
            x[i] = east
            y[i] = (first.lat-p.lat)*111195
            if (p.start) { peak=null; direction=0; lastTime=null }
            val time = timeReader.read(p)
            if (time!=null) {
                val elapsed = max(0.0,time-(lastTime ?: time))
                duration += elapsed
                if (elapsed>0) speed[i] = d*3.6/elapsed
                fastest = max(fastest,speed[i])
            }
            lastTime = time
            p.ele?.let { h ->
                low = min(low,h)
                high = max(high,h)
                if (d>0.01) grade[i] = 100*(h-(prev.ele ?: h))/d
                steep = max(steep,abs(grade[i]))
                val change = h-(peak ?: h)
                if (peak==null || abs(change)>=3 || change*direction>0) {
                    if (change!=0.0) direction = if (change>0) 1 else -1
                    gain += max(0.0,change)
                    loss += max(0.0,-change)
                    peak = h
                }
            }
            prev = p
        }
        if (!low.isFinite()) { low=0.0; high=0.0 }
        minX = x.min()
        minY = y.min()
        width = max(1.0,x.max()-minX)
        height = max(1.0,y.max()-minY)
        val radius = max(width,height)/1800
        var anchor = 0
        for (i in points.indices) {
            val dx=x[i]-x[anchor]
            val dy=y[i]-y[anchor]
            if (i==0 || i==points.lastIndex || points[i].start || points[i+1].start || dx*dx+dy*dy>=radius*radius) {
                visible.add(i)
                anchor=i
            }
        }
    }
    fun fraction(i: Int) = if (total>0) distance[i]/total else i.toDouble()/points.lastIndex
    fun index(f: Double): Int {
        var l=0
        var r=points.lastIndex
        while (l<r) {
            val mid=(l+r)/2
            if (fraction(mid)<f) l=mid+1 else r=mid
        }
        return l
    }
    fun value(i: Int, mode: Int) = when(mode) {
        1 -> 0.5+grade[i]/max(1.0,2*steep)
        2 -> speed[i]/max(1.0,fastest)
        else -> ((points[i].ele ?: low)-low)/max(1.0,high-low)
    }
}
fun Double.fmt(n: Int=1) = "%.${n}f".format(Locale.ROOT,this)
class Units(val imperial: Boolean) {
    fun length(m: Double,n: Int=1) = if (imperial) (m/1609.344).fmt(n)+" mi" else (m/1000).fmt(n)+" km"
    fun altitude(m: Double) = if (imperial) (m*3.28084).fmt(0)+" ft" else m.fmt(0)+" m"
    fun velocity(k: Double) = if (imperial) (k*0.621371).fmt()+" mph" else k.fmt()+" km/h"
}
data class Limits(var used: Int,val installed: Long,var active: Long,var reviewed: Long) {
    fun allowed(sample: Boolean,pro: Boolean) = sample || pro || used<2
    fun complete(success: Boolean,sample: Boolean,pro: Boolean,now: Long): Boolean {
        if (!success || sample || !allowed(sample,pro)) return false
        if (!pro) used++
        if (now-installed<259200 || active<300 || (reviewed!=0L && now-reviewed<2592000)) return false
        reviewed=now
        return true
    }
}
