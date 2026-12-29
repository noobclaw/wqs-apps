package com.qunsheng.seamroll

import android.graphics.Bitmap
import kotlinx.serialization.Serializable
import kotlin.math.*

@Serializable
data class Bar(val start: Float = .25f, val size: Float = .08f)

@Serializable
data class Frame(val id: String, val width: Int, val height: Int,
                 val isSample: Boolean = false, val bars: List<Bar> = emptyList()) {
    fun length(horizontal: Boolean) = if (horizontal) width else height
}

@Serializable
data class Seam(val top: Int = 0, val bottom: Int = 0, val overlap: Int = 0, val auto: Boolean = false)

data class Piece(val frame: Frame, val start: Int, val end: Int, val position: Int) {
    val length get() = end - start
}

@Serializable
data class Roll(val frames: List<Frame> = emptyList(), val horizontal: Boolean = false,
                val strip: Boolean = true, val seams: Map<String,Seam> = emptyMap()) {
    val isSample get() = frames.isNotEmpty() && frames.all { it.isSample }
    val indices get() = 0 until frames.lastIndex
    fun key(i: Int) = "$horizontal-$strip-${frames[i].id}-${frames[i+1].id}"
    operator fun get(i: Int) = seams[key(i)] ?: Seam()
    fun edit(i: Int, s: Seam): Roll {
        val before = if (i > 0) get(i-1).top + get(i-1).overlap else 0
        val after = if (i+1 in indices) get(i+1).bottom else 0
        val a = frames[i].length(horizontal)
        val b = frames[i+1].length(horizontal)
        val top = s.top.coerceIn(0,max(0,b-after-1))
        val bottom = s.bottom.coerceIn(0,max(0,a-before-1))
        val n = s.overlap.coerceIn(0,min(a-bottom,b-after-top-1).coerceAtLeast(0))
        val result = Seam(top,bottom,n,s.auto && n==s.overlap && top==s.top && bottom==s.bottom)
        return copy(seams=seams+(key(i) to result))
    }
    fun match(load: (Frame) -> Bitmap): Roll {
        val found = seams.toMutableMap()
        for (i in indices) if (key(i) !in found) {
            val a = load(frames[i])
            val b = load(frames[i+1])
            try { found[key(i)] = Matcher.find(a,b,horizontal,strip) }
            finally { a.recycle(); b.recycle() }
        }
        return indices.fold(copy(seams=found)) { r,i -> r.edit(i,r[i]) }
    }
    val layout: List<Piece> get() {
        var offset = 0
        return frames.mapIndexed { i,f ->
            val start = if (i==0) 0 else get(i-1).top + get(i-1).overlap
            val end = f.length(horizontal) - if (i in indices) get(i).bottom else 0
            Piece(f,start,end,offset).also { offset += it.length }
        }
    }
    val cross get() = frames.maxOfOrNull { it.length(!horizontal) } ?: 0
    val length get() = layout.sumOf { it.length }
    val width get() = if (horizontal) length else cross
    val height get() = if (horizontal) cross else length
}

@Serializable
data class Usage(val exports: Int = 0, val first: Long = System.currentTimeMillis(),
                 val active: Long = 0, val lastReview: Long? = null) {
    fun allowed(sample: Boolean, pro: Boolean) = sample || pro || exports < 3
    fun completed(sample: Boolean, now: Long, count: Int = 1): Usage {
        if (sample || count<=0) return this
        val review = now-first >= 259200000L && active >= 300000L &&
            (lastReview == null || now-lastReview >= 2592000000L)
        return copy(exports=exports+count,lastReview=if (review) now else lastReview)
    }
}

private class NCC {
    var n = 0.0
    var x = 0.0
    var y = 0.0
    var xx = 0.0
    var yy = 0.0
    var xy = 0.0
    fun add(a: Double,b: Double) {
        n++
        x += a
        y += b
        xx += a*a
        yy += b*b
        xy += a*b
    }
    fun score(): Double {
        val u = n*xx-x*x
        val v = n*yy-y*y
        return if (u <= n*n || v <= n*n) 0.0 else (n*xy-x*y)/sqrt(u*v)
    }
}

object Matcher {
    private fun profile(image: Bitmap,h: Boolean,cross: Int,k: Int): DoubleArray {
        val count = if (h) image.width else image.height
        val out = DoubleArray(count*k)
        val row = IntArray(cross)
        for (i in 0 until count) {
            if (h) image.getPixels(row,0,1,i,0,1,cross)
            else image.getPixels(row,0,cross,0,i,cross,1)
            for (j in 0 until k) {
                val p = row[(2*j+1)*cross/(2*k)]
                out[i*k+j] = ((p shr 16 and 255)*77+(p shr 8 and 255)*150+(p and 255)*29)/256.0
            }
        }
        return out
    }
    fun find(first: Bitmap,second: Bitmap,h: Boolean,strip: Boolean): Seam {
        val m = if (h) first.width else first.height
        val n = if (h) second.width else second.height
        val cross = if (h) min(first.height,second.height) else min(first.width,second.width)
        val k = min(80,cross)
        if (min(m,n)<32 || k<4) return Seam()
        val a = profile(first,h,cross,k)
        val b = profile(second,h,cross,k)
        fun fixed(tail: Boolean): Int {
            if (!strip) return 0
            val cap = min(m,n)*(if (tail) 22 else 28)/100
            // Track a run of differences across short gaps in text. Report its first
            // row only when the 75th percentile of column peak differences reaches 1.2.
            val columns = mutableSetOf<Int>()
            var start = 0
            var lastChange = 0
            for (i in 0 until cap) {
                val u = (if (tail) m-i-1 else i)*k
                val v = (if (tail) n-i-1 else i)*k
                for (j in 0 until k) {
                    if (abs(a[u+j]-b[v+j]) < 1.2) continue
                    if (columns.isEmpty() || i-lastChange > 4) {
                        columns.clear()
                        start = i
                    }
                    lastChange = i
                    columns.add(j)
                    if (columns.size > k/4) return start
                }
            }
            return 0
        }
        val seam = Seam(fixed(false),fixed(true))
        val last = m-seam.bottom
        val head = seam.top
        val limit = min(m,n)-head-seam.bottom-1
        fun score(count: Int, scale: Int): Double {
            val lum = NCC()
            val gradient = NCC()
            val stepSize = max(scale,count/(if (scale==4) 80 else 300))
            for (i in 0 until count-scale step stepSize) {
                val u = (last-count+i)*k
                val v = (head+i)*k
                for (j in 0 until k step scale) {
                    val x = a[u+j]
                    val y = b[v+j]
                    lum.add(x,y)
                    gradient.add(a[u+j+scale*k]-x,b[v+j+scale*k]-y)
                }
            }
            return lum.score()*.60 + gradient.score()*.40
        }
        val coarse = (24..limit step 4).map { it to score(it,4) }.sortedByDescending { it.second }
        val peaks = mutableListOf<Int>()
        for ((i,_) in coarse) {
            if (peaks.none { abs(i-it)<=8 }) peaks.add(i)
            if (peaks.size==6) break
        }
        val fine = mutableMapOf<Int,Double>()
        for (p in peaks) for (i in max(24,p-8)..min(limit,p+8)) fine[i] = score(i,1)
        val best = fine.maxByOrNull { it.value } ?: return seam
        val next = fine.filterKeys { abs(it-best.key)>2 }.values.maxOrNull() ?: 0.0
        return if (best.value>=.72 && best.value-next>.055) seam.copy(overlap=best.key,auto=true) else seam
    }
}
