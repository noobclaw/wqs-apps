package com.qunsheng.lotmatte

import android.graphics.*
import androidx.exifinterface.media.ExifInterface
import kotlinx.serialization.Serializable
import java.io.File
import kotlin.math.*

@Serializable data class Dot(val x: Float, val y: Float)
@Serializable data class Stroke(val keep: Boolean, val radius: Float, val points: List<Dot>)
@Serializable data class Recipe(val strokes: List<Stroke> = emptyList(), val halo: Boolean = true, val feather: Int = 1)
@Serializable data class Format(val ratio: Int = 0, val fill: Int = 80, val kind: Int = 0, val prefix: String = "sku") {
    fun size(w: Int, h: Int): Pair<Int,Int> {
        val s = max(w,h)
        return when (ratio) {
            0 -> s to s
            1 -> (s+4)/5*4 to (s+4)/5*5
            else -> w to h
        }
    }
    fun name(i: Int): String {
        val sku = prefix.filter { it.isLetterOrDigit() || it in "-_" }.take(64).ifEmpty { "sku" }
        return sku + "-" + i.toString().padStart(3,'0') + if (kind == 2) ".jpg" else ".png"
    }
}

data class Cut(val bitmap: Bitmap, val coverage: Float)

object Matte {
    fun dimensions(file: File): Pair<Int,Int> {
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path,opts)
        require(opts.outWidth > 0 && opts.outHeight > 0)
        val rotated = ExifInterface(file).rotationDegrees % 180 != 0
        return if (rotated) opts.outHeight to opts.outWidth else opts.outWidth to opts.outHeight
    }

    fun read(file: File, limit: Int = Int.MAX_VALUE): Bitmap {
        val (w,h) = dimensions(file)
        val options = BitmapFactory.Options().apply {
            inSampleSize = 1
            while (max(w,h) / inSampleSize / 2 >= limit) inSampleSize *= 2
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val src = requireNotNull(BitmapFactory.decodeFile(file.path,options))
        val exif = ExifInterface(file)
        val matrix = Matrix().apply {
            val scale = min(1f,limit.toFloat()/max(src.width,src.height))
            setScale(if (exif.isFlipped) -scale else scale,scale)
            postRotate(exif.rotationDegrees.toFloat())
        }
        if (matrix.isIdentity) return src
        return try { requireNotNull(Bitmap.createBitmap(src,0,0,src.width,src.height,matrix,true)) }
        finally { src.recycle() }
    }

    private fun segment(rgb: IntArray, w: Int, h: Int): ByteArray {
        val perimeter = IntArray(2*(w+h))
        for (x in 0 until w) {
            perimeter[2*x] = x
            perimeter[2*x+1] = (h-1)*w+x
        }
        for (y in 0 until h) {
            perimeter[2*(w+y)] = y*w
            perimeter[2*(w+y)+1] = y*w+w-1
        }
        if (perimeter.count { Color.alpha(rgb[it]) == 0 } > perimeter.size/2) {
            return ByteArray(rgb.size) { Color.alpha(rgb[it]).toByte() }
        }
        fun median(shift: Int) = perimeter.map { (rgb[it] ushr shift) and 255 }.sorted()[perimeter.size/2]
        val red = median(16)
        val green = median(8)
        val blue = median(0)
        val distance = ByteArray(rgb.size) {
            val v = rgb[it]
            maxOf(abs(Color.red(v)-red), abs(Color.green(v)-green), abs(Color.blue(v)-blue)).toByte()
        }
        val noise = perimeter.map { distance[it].toInt() and 255 }.sorted()[perimeter.size*9/10]
        val low = (noise+5).coerceIn(8,42)
        val alpha = ByteArray(rgb.size) { -1 }
        // Only the frontier is live. Reuse storage on large flat backdrops.
        var frontier = IntArray(perimeter.size*2)
        var start = 0
        var end = 0
        fun visit(i: Int) {
            val delta = (distance[i].toInt() and 255)-low
            if (alpha[i].toInt() == -1 && delta < 18) {
                alpha[i] = (max(0,delta)*255/18).toByte()
                if (end == frontier.size) {
                    if (start < end/4) frontier = frontier.copyOf(end*2)
                    else {
                        frontier.copyInto(frontier,0,start,end)
                        end -= start
                        start = 0
                    }
                }
                frontier[end++] = i
            }
        }
        for (i in perimeter) visit(i)
        while (start < end) {
            val i = frontier[start++]
            if (i%w > 0) visit(i-1)
            if (i%w < w-1) visit(i+1)
            if (i >= w) visit(i-w)
            if (i+w < rgb.size) visit(i+w)
        }
        for (i in rgb.indices) {
            if ((distance[i].toInt() and 255) <= low || rgb[i] ushr 24 == 0) alpha[i] = 0
        }
        return alpha
    }

    private fun paint(mask: ByteArray, w: Int, h: Int, stroke: Stroke) {
        val r = max(1f,stroke.radius*max(w,h))
        var last = stroke.points.firstOrNull() ?: return
        for (p in stroke.points) {
            val steps = max(1,ceil(hypot((p.x-last.x)*w,(p.y-last.y)*h)*2/r).toInt())
            for (k in 1..steps) {
                val cx = (last.x+(p.x-last.x)*k/steps)*w
                val cy = (last.y+(p.y-last.y)*k/steps)*h
                for (y in max(0,(cy-r).toInt())..min(h-1,(cy+r).toInt())) {
                    val dx = sqrt(max(0f,r*r-(y-cy)*(y-cy)))
                    for (x in max(0,ceil(cx-dx).toInt())..min(w-1,(cx+dx).toInt())) {
                        mask[y*w+x] = if (stroke.keep) -1 else 0
                    }
                }
            }
            last = p
        }
    }

    // Takes ownership of the decoded original.
    fun render(src: Bitmap, recipe: Recipe = Recipe(), format: Format? = Format()): Cut {
        val w = src.width
        val h = src.height
        val rgb = try {
            IntArray(w*h).also { src.getPixels(it,0,w,0,0,w,h) }
        } finally { src.recycle() }
        val a = segment(rgb,w,h)
        for (stroke in recipe.strokes) paint(a,w,h,stroke)
        var left = w
        var right = -1
        var top = h
        var bottom = -1
        var sum = 0L
        val r = max(1,recipe.feather)
        for (i in rgb.indices) {
            val x = i%w
            val y = i/w
            var alpha = a[i].toInt() and 255
            val original = rgb[i]
            if (alpha in 1..254 || (x>0 && a[i-1]!=a[i]) || (x<w-1 && a[i+1]!=a[i]) ||
                (y>0 && a[i-w]!=a[i]) || (y<h-1 && a[i+w]!=a[i])) {
                var total = 0
                var weight = 0
                var best = i
                var score = Int.MIN_VALUE
                for (yy in max(0,y-r)..min(h-1,y+r)) for (xx in max(0,x-r)..min(w-1,x+r)) {
                    val j = yy*w+xx
                    val n = rgb[j]
                    val dist = abs(y-yy)+abs(x-xx)
                    val diff = abs(Color.red(original)-Color.red(n))+abs(Color.green(original)-Color.green(n))+abs(Color.blue(original)-Color.blue(n))
                    val wt = max(1,(2*r+2-dist)*96/(32+diff))
                    val value = a[j].toInt() and 255
                    weight += wt
                    total += wt*value
                    val rank = value*16-dist
                    if (rank > score) { best = j; score = rank }
                }
                if (recipe.feather > 0) alpha = (total+weight/2)/weight
                if (recipe.halo && alpha in 1..254) {
                    if (a[i].toInt() == -1) {
                        if (y>0 && y<h-1) {
                            val j = if (a[i-w].toInt() != -1) i+w else i-w
                            if (a[j].toInt() == -1) best = j
                        }
                        if (x>0 && x<w-1) {
                            if (a[i-1].toInt()!=-1 && a[i+1].toInt()==-1) best = i+1
                            if (a[i+1].toInt()!=-1 && a[i-1].toInt()==-1) best = i-1
                        }
                    }
                    rgb[i] = rgb[best]
                }
            }
            alpha = min(alpha,original ushr 24)
            rgb[i] = (alpha shl 24) or (rgb[i] and 0xffffff)
            if (alpha > 0) {
                sum += alpha
                left = min(left,x); right = max(right,x)
                top = min(top,y); bottom = max(bottom,y)
            }
        }
        if (format == null) return Cut(Bitmap.createBitmap(rgb,w,h,Bitmap.Config.ARGB_8888),sum.toFloat()/w/h/255)
        require(right >= left)
        val (ow,oh) = format.size(w,h)
        val crop = Rect(left,top,right+1,bottom+1)
        val scale = min(ow.toFloat()/crop.width(),oh.toFloat()/crop.height())*format.fill/100
        val dx = (ow-crop.width()*scale)/2
        val dy = (oh-crop.height()*scale)/2
        val coverage = sum.toFloat()*scale*scale/ow/oh/255
        val out = Bitmap.createBitmap(ow,oh,Bitmap.Config.ARGB_8888)
        if (format.kind == 0) {
            // Framed PNGs go straight to the encoder. Never draw this bitmap on a Canvas.
            out.setPremultiplied(false)
            val row = IntArray(ow)
            for (y in 0 until oh) {
                val sy = (y+0.5-dy)/scale-0.5+top
                if (sy <= top-1 || sy >= bottom+1) continue
                val iy = floor(sy).toInt()
                val fy = ((sy-iy)*128).roundToInt()
                for (x in 0 until ow) {
                    val sx = (x+0.5-dx)/scale-0.5+left
                    val ix = floor(sx).toInt()
                    val fx = ((sx-ix)*128).roundToInt()
                    row[x] = sample(rgb,w,h,ix,iy,fx,fy)
                }
                out.setPixels(row,0,ow,0,y,ow,1)
            }
            return Cut(out,coverage)
        }
        val image = Bitmap.createBitmap(rgb,w,h,Bitmap.Config.ARGB_8888)
        try {
            val canvas = Canvas(out)
            canvas.drawColor(Color.WHITE)
            canvas.drawBitmap(image,crop,RectF(dx,dy,ow-dx,oh-dy),Paint(Paint.FILTER_BITMAP_FLAG))
            return Cut(out,coverage)
        } finally { image.recycle() }
    }

    // 7 fractional bits per axis keep even 255*255*128*128 within Int.
    // Divide by the unrounded alpha sum so transparent neighbours add no colour.
    private fun sample(rgb: IntArray, w: Int, h: Int, x: Int, y: Int, fx: Int, fy: Int): Int {
        var alpha = 0
        var red = 0
        var green = 0
        var blue = 0
        for (j in 0..1) for (i in 0..1) {
            if (x+i !in 0 until w || y+j !in 0 until h) continue
            val pixel = rgb[(y+j)*w+x+i]
            val wx = if (i == 0) 128-fx else fx
            val wy = if (j == 0) 128-fy else fy
            val weight = Color.alpha(pixel)*wx*wy
            alpha += weight
            red += Color.red(pixel)*weight
            green += Color.green(pixel)*weight
            blue += Color.blue(pixel)*weight
        }
        val a = (alpha+8192)/16384
        if (a == 0) return 0
        return Color.argb(a,(red+alpha/2)/alpha,(green+alpha/2)/alpha,(blue+alpha/2)/alpha)
    }

    fun save(bitmap: Bitmap, file: File, jpeg: Boolean = false) {
        try {
            file.outputStream().buffered().use {
                check(bitmap.compress(if (jpeg) Bitmap.CompressFormat.JPEG else Bitmap.CompressFormat.PNG,100,it))
            }
        } finally { bitmap.recycle() }
    }
}
