package com.qunsheng.lotmatte

import android.graphics.*
import android.os.Build
import androidx.exifinterface.media.ExifInterface
import kotlinx.serialization.Serializable
import java.io.File
import kotlin.math.*

@Serializable data class Dot(val x: Float, val y: Float)
@Serializable data class Stroke(val keep: Boolean, val radius: Float, val points: List<Dot>)
@Serializable data class Recipe(val strokes: List<Stroke> = emptyList(), val halo: Boolean = true, val feather: Int = 1)
@Serializable data class Format(val ratio: Int = 0, val fill: Int = 80, val kind: Int = 0, val prefix: String = "sku") {
    companion object {
        const val EXPORT_LIMIT = 4096
        fun fit(w: Int, h: Int, limit: Int = EXPORT_LIMIT): Pair<Int,Int> {
            val edge = max(w,h)
            if (edge <= limit) return w to h
            fun scaled(n: Int) = max(1,((n.toLong()*limit+edge/2)/edge).toInt())
            return scaled(w) to scaled(h)
        }
    }
    fun size(width: Int, height: Int): Pair<Int,Int> {
        val (w,h) = fit(width,height)
        val s = max(w,h)
        return when (ratio) {
            0 -> s to s
            1 -> min((s+4)/5,EXPORT_LIMIT/5).let { it*4 to it*5 }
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

    fun read(file: File, limit: Int = Format.EXPORT_LIMIT): Bitmap {
        val edge = limit.coerceIn(1,Format.EXPORT_LIMIT)
        if (Build.VERSION.SDK_INT >= 28) {
            // ImageDecoder applies EXIF rotation and samples before allocating.
            return ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { decoder, info, _ ->
                val (width,height) = Format.fit(info.size.width,info.size.height,edge)
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
                decoder.setTargetSize(width,height)
            }
        }
        val (w,h) = dimensions(file)
        val options = BitmapFactory.Options().apply {
            inSampleSize = 1
            while (max(w,h) > edge.toLong()*inSampleSize) inSampleSize *= 2
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val src = requireNotNull(BitmapFactory.decodeFile(file.path,options))
        val exif = ExifInterface(file)
        val matrix = Matrix().apply {
            val scale = min(1f,edge.toFloat()/max(src.width,src.height))
            setScale(if (exif.isFlipped) -scale else scale,scale)
            postRotate(exif.rotationDegrees.toFloat())
        }
        if (matrix.isIdentity) return src
        return try { requireNotNull(Bitmap.createBitmap(src,0,0,src.width,src.height,matrix,true)) }
        finally { src.recycle() }
    }

    private fun distance(a: Int, b: Int) = maxOf(
        abs((a shr 16 and 255)-(b shr 16 and 255)),
        abs((a shr 8 and 255)-(b shr 8 and 255)), abs((a and 255)-(b and 255)))

    private fun cost(color: Int, centers: IntArray): Int {
        var best = 255
        for (c in centers) best = min(best,distance(color,c))
        return best
    }

    // Farthest-first initialization followed by two Lloyd updates.
    private fun clusters(samples: List<Int>): IntArray {
        if (samples.isEmpty()) return intArrayOf()
        var centers = intArrayOf(samples.first())
        while (centers.size < 6) {
            var gap = 5
            var far = 0
            for (c in samples) {
                val d = cost(c,centers)
                if (d > gap) { far = c; gap = d }
            }
            if (gap == 5) break
            centers += far
        }
        repeat(2) {
            val sums = Array(centers.size) { IntArray(4) }
            for (c in samples) {
                var best = 0
                var gap = 256
                for (k in centers.indices) {
                    val d = distance(c,centers[k])
                    if (d < gap) { best = k; gap = d }
                }
                val s = sums[best]
                s[0] += c shr 16 and 255
                s[1] += c shr 8 and 255
                s[2] += c and 255
                s[3]++
            }
            for (k in centers.indices) {
                val (r,g,b,n) = sums[k]
                if (n > 0) centers[k] = (r/n shl 16) or (g/n shl 8) or (b/n)
            }
        }
        return centers
    }

    internal fun segment(rgb: IntArray, w: Int, h: Int): ByteArray {
        // Bound model fitting and graph storage independently of export resolution.
        val (cols,rows) = Format.fit(w,h,512)
        val count = cols*rows
        val grid = IntArray(count)
        val backdrop = ArrayList<Int>()
        val border = ArrayList<Int>()
        val differences = IntArray(256)
        var pairs = 0
        var clear = 0
        val band = max(1,min(cols,rows)/32)
        val ringSize = count - max(0,cols-2*band)*max(0,rows-2*band)
        val ringStride = (ringSize+2047)/2048
        var ringIndex = 0
        for (y in 0 until rows) for (x in 0 until cols) {
            val i = y*cols+x
            val p = (2*y+1)*h/(2*rows)*w + (2*x+1)*w/(2*cols)
            grid[i] = rgb[p]
            val edge = min(min(x,y),min(cols-1-x,rows-1-y))
            if (edge < band) {
                if (ringIndex++ % ringStride == 0) backdrop.add(grid[i])
                if (x > 0) { differences[distance(grid[i],grid[i-1])]++; pairs++ }
                if (y > 0) { differences[distance(grid[i],grid[i-cols])]++; pairs++ }
            }
            if (edge == 0) {
                border.add(i)
                if (grid[i] ushr 24 == 0) clear++
            }
        }
        if (clear > border.size/2) return ByteArray(rgb.size) { (rgb[it] ushr 24).toByte() }

        // Adjacent differences estimate noise independently of lighting gradients.
        var remaining = pairs*9/10
        var noise = 0
        while (noise < 255 && remaining >= differences[noise]) {
            remaining -= differences[noise++]
        }
        val tolerance = (noise+2).coerceIn(4,20)

        val borderModel = clusters(backdrop)
        // Cover long lighting gradients with extra border colours. Never add
        // flood pixels to these anchors, so small steps cannot accumulate drift.
        val drift = min(10,tolerance+2)
        var anchors = borderModel
        for (c in backdrop) {
            if (anchors.size >= 32) break
            if (cost(c,anchors) > drift) anchors += c
        }

        // The initial flood seeds the models. The final flood fills enclosed holes.
        fun exterior(labels: BooleanArray?): BooleanArray {
            val queue = IntArray(count)
            val seen = BooleanArray(count)
            var end = 0
            for (i in border) { seen[i] = true; queue[end++] = i }
            var cursor = 0
            while (cursor < end) {
                val i = queue[cursor++]
                fun visit(j: Int) {
                    if (seen[j]) return
                    if (labels != null) {
                        if (labels[j]) return
                    } else if (distance(grid[i],grid[j]) > tolerance || cost(grid[j],anchors) > drift) return
                    seen[j] = true
                    queue[end++] = j
                }
                if (i%cols > 0) visit(i-1)
                if (i%cols+1 < cols) visit(i+1)
                if (i >= cols) visit(i-cols)
                if (i+cols < count) visit(i+cols)
            }
            return seen
        }
        val smooth = exterior(null)
        val labels = BooleanArray(count)
        val central = ArrayList<Int>()
        val centerStride = (count+8191)/8192
        for (i in grid.indices) {
            if (smooth[i]) continue
            val x = i%cols
            val y = i/cols
            val center = abs(2*x-cols) <= cols/2 && abs(2*y-rows) <= rows/2
            labels[i] = center || cost(grid[i],borderModel) > tolerance
            if (center && i%centerStride == 0) central.add(grid[i])
        }
        // Alternate model fitting with local label energy minimization.
        repeat(3) { pass ->
            val inside = ArrayList(central)
            val outside = ArrayList(backdrop)
            for (i in grid.indices step max(1,count/4093)) {
                if (labels[i]) inside.add(grid[i]) else outside.add(grid[i])
            }
            val fg = clusters(inside)
            val bg = clusters(outside)
            for (step in grid.indices) {
                val i = if (pass == 1) count-1-step else step
                val x = i%cols
                val y = i/cols
                if (x == 0 || x == cols-1 || y == 0 || y == rows-1) continue
                val seedPenalty = if (smooth[i]) tolerance else 0
                val prior = 4 - 9*max(abs(2*x-cols)*100/cols,abs(2*y-rows)*100/rows)/100 - seedPenalty
                val c = grid[i]
                fun vote(j: Int): Int {
                    val weight = 48/(6+distance(c,grid[j]))
                    return if (labels[j]) weight else -weight
                }
                val support = vote(i-1)+vote(i+1)+vote(i-cols)+vote(i+cols)
                labels[i] = cost(c,bg) - min(24,cost(c,fg)) + prior + support > 0
            }
        }
        val outside = exterior(labels)
        // Snap coarse boundaries back to source RGB edges.
        val mask = ByteArray(w*h)
        for (y in 0 until h) {
            val gy = y*rows/h
            val ny = (gy + if (2*(y*rows%h) < h) -1 else 1).coerceIn(0,rows-1)
            for (x in 0 until w) {
                val i = y*w+x
                if (rgb[i] ushr 24 == 0) continue
                val gx = x*cols/w
                var best = gy*cols+gx
                if (cols != w || rows != h) {
                    val nx = (gx + if (2*(x*cols%w) < w) -1 else 1).coerceIn(0,cols-1)
                    if (outside[best] != outside[gy*cols+nx] || outside[best] != outside[ny*cols+gx] ||
                        outside[best] != outside[ny*cols+nx]) {
                        val c = rgb[i]
                        for (j in intArrayOf(gy*cols+nx,ny*cols+gx,ny*cols+nx)) {
                            if (distance(c,grid[j]) < distance(c,grid[best])) best = j
                        }
                    }
                }
                if (!outside[best]) mask[i] = -1
            }
        }
        return mask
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
    fun render(src: Bitmap, recipe: Recipe = Recipe(), format: Format? = Format(),
               canvasSize: Pair<Int,Int>? = null): Cut {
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
        val (ow,oh) = canvasSize ?: format.size(w,h)
        require(max(ow,oh) <= Format.EXPORT_LIMIT)
        val crop = Rect(left,top,right+1,bottom+1)
        val scale = min(ow.toFloat()/crop.width(),oh.toFloat()/crop.height())*format.fill/100
        val dx = (ow-crop.width()*scale)/2
        val dy = (oh-crop.height()*scale)/2
        val coverage = sum.toFloat()*scale*scale/ow/oh/255
        val out = Bitmap.createBitmap(ow,oh,Bitmap.Config.ARGB_8888)
        // Composite opaque formats in the same row buffer. No second source bitmap.
        val white = format.kind != 0
        if (white) out.eraseColor(Color.WHITE) else out.setPremultiplied(false)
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
                row[x] = sample(rgb,w,h,ix,iy,fx,fy,white)
            }
            out.setPixels(row,0,ow,0,y,ow,1)
        }
        return Cut(out,coverage)
    }

    // 7 fractional bits per axis keep even 255*255*128*128 within Int.
    // Divide by the unrounded alpha sum so transparent neighbours add no colour.
    private fun sample(rgb: IntArray, w: Int, h: Int, x: Int, y: Int, fx: Int, fy: Int, white: Boolean): Int {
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
        if (white) {
            val divisor = 255*16384
            val matte = 255*(divisor-alpha)+divisor/2
            return Color.rgb((red+matte)/divisor,(green+matte)/divisor,(blue+matte)/divisor)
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
