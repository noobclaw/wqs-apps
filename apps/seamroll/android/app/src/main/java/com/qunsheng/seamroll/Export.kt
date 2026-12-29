package com.qunsheng.seamroll

import android.graphics.*
import android.graphics.pdf.PdfDocument
import java.io.*
import java.util.zip.CRC32
import java.util.zip.Deflater
import kotlin.math.*

private class Png(private val out: DataOutputStream, width: Int, height: Int) {
    private val zip = Deflater(3)
    private val buffer = ByteArray(65536)
    private fun chunk(tag: String, data: ByteArray, size: Int = data.size) {
        val type = tag.toByteArray()
        val crc = CRC32()
        crc.update(type)
        crc.update(data,0,size)
        out.writeInt(size)
        out.write(type)
        out.write(data,0,size)
        out.writeInt(crc.value.toInt())
    }
    init {
        out.write(byteArrayOf(-119,80,78,71,13,10,26,10))
        val header = ByteArrayOutputStream()
        DataOutputStream(header).use {
            it.writeInt(width)
            it.writeInt(height)
            it.write(byteArrayOf(8,6,0,0,0))
        }
        chunk("IHDR",header.toByteArray())
    }
    fun row(data: ByteArray, offset: Int = 0, size: Int = data.size) {
        zip.setInput(data,offset,size)
        while (!zip.needsInput()) flush()
    }
    private fun flush() {
        val n = zip.deflate(buffer)
        if (n>0) chunk("IDAT",buffer,n)
    }
    fun finish() {
        zip.finish()
        while (!zip.finished()) flush()
        chunk("IEND",byteArrayOf())
    }
    fun release() = zip.end()
}

fun Bitmap.mosaic(bars: List<Bar>) {
    val block = max(8,width/20)
    val pixels = IntArray(min(block,width)*min(block,height))
    for (bar in bars) {
        val end = min(height,ceil((bar.start+bar.size)*height).toInt())
        for (y in max(0,(bar.start*height).toInt()) until end step block) {
            for (x in 0 until width step block) {
                val w = min(width-x,block)
                val h = min(end-y,block)
                getPixels(pixels,0,w,x,y,w,h)
                var r = 0L
                var g = 0L
                var b = 0L
                val count = w*h
                for (i in 0 until count) {
                    r += Color.red(pixels[i])
                    g += Color.green(pixels[i])
                    b += Color.blue(pixels[i])
                }
                pixels.fill(Color.rgb((r/count).toInt(),(g/count).toInt(),(b/count).toInt()),0,count)
                setPixels(pixels,0,w,x,y,w,h)
            }
        }
    }
}

fun ghost(a: Bitmap,b: Bitmap,s: Seam,h: Boolean,diff: Boolean): Bitmap {
    val cross = if (h) min(a.height,b.height) else min(a.width,b.width)
    val end = (if (h) a.width else a.height)-s.bottom
    val available = (if (h) b.width else b.height)-s.top
    // With no overlap yet, expose the adjacent edges for visual calibration.
    val compare = if (s.overlap==0) minOf(end,available,96) else s.overlap
    // Center the actual overlap, showing adjacent content where only one frame exists.
    val length = min(96,end+available-compare)
    val start = ((compare-length)/2).coerceIn(compare-end,available-length)
    val span = min(220,cross)
    val out = Bitmap.createBitmap(if (h) length else span,if (h) span else length,Bitmap.Config.ARGB_8888)
    fun Bitmap.axis(i: Int,c: Int) = if (h) getPixel(i,c) else getPixel(c,i)
    fun mix(p: Int,q: Int) = if (diff) abs(p-q) else (p+q)/2
    for (i in 0 until length) {
        val offset = start+i
        for (j in 0 until span) {
            val c = (cross-span)/2+j
            val color = when {
                offset < 0 -> a.axis(end-compare+offset,c)
                offset >= compare -> b.axis(s.top+offset,c)
                else -> {
                    val p = a.axis(end-compare+offset,c)
                    val q = b.axis(s.top+offset,c)
                    Color.rgb(mix(Color.red(p),Color.red(q)),mix(Color.green(p),Color.green(q)),mix(Color.blue(p),Color.blue(q)))
                }
            }
            out.setPixel(if (h) i else j,if (h) j else i,color)
        }
    }
    return out
}

class Exporter(val roll: Roll,private val load: (Frame)->Bitmap) {
    private val wide = roll.horizontal
    private val w = roll.width
    private val h = roll.height
    private val pieces = roll.layout

    private inline fun tile(part: Piece, obscure: Boolean = false, draw: (Bitmap,Rect)->Unit) {
        val image = load(part.frame)
        try {
            image.mosaic(if (obscure) listOf(Bar(0f,1f)) else part.frame.bars)
            val src = if (wide) Rect(part.start,0,part.end,image.height) else Rect(0,part.start,image.width,part.end)
            draw(image,src)
        } finally { image.recycle() }
    }
    private inline fun rows(part: Piece, consume: (ByteArray)->Unit) {
        tile(part) { image,src ->
            val width = if (wide) part.length else w
            val pixels = IntArray(width) { Color.WHITE }
            val row = ByteArray(width*4+if (wide) 0 else 1)
            for (y in 0 until if (wide) h else part.length) {
                if (y < src.height()) image.getPixels(pixels,0,width,src.left,src.top+y,src.width(),1)
                else pixels.fill(Color.WHITE)
                var j = if (wide) 0 else 1
                for (p in pixels) {
                    row[j++] = (p shr 16).toByte()
                    row[j++] = (p shr 8).toByte()
                    row[j++] = p.toByte()
                    row[j++] = (p ushr 24).toByte()
                }
                consume(row)
            }
        }
    }
    fun png(file: File) {
        DataOutputStream(file.outputStream().buffered()).use { out ->
            val png = Png(out,w,h)
            try {
                if (!wide) for (part in pieces) rows(part) { png.row(it) }
                else horizontal(file,png)
                png.finish()
            } finally { png.release() }
        }
    }
    private fun horizontal(file: File,png: Png) {
        val temp = File.createTempFile("tiles",".raw",file.parentFile)
        try {
            RandomAccessFile(temp,"rw").use { io ->
                for (part in pieces) rows(part) { io.write(it) }
                val stride = w*4+1
                val count = (4000000/stride).coerceIn(1,128)
                val bytes = ByteArray(stride*count)
                for (y in 0 until h step count) {
                    val n = min(h-y,count)
                    for (part in pieces) {
                        io.seek((part.position.toLong()*h+y.toLong()*part.length)*4)
                        for (j in 0 until n) io.readFully(bytes,j*stride+1+part.position*4,part.length*4)
                    }
                    png.row(bytes,0,n*stride)
                }
            }
        } finally { temp.delete() }
    }
    fun render(width: Int,height: Int,scale: Double,offset: Int = 0,obscure: Boolean = false): Bitmap {
        val result = Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888)
        val canvas = Canvas(result)
        canvas.drawColor(Color.WHITE)
        val paint = Paint(Paint.FILTER_BITMAP_FLAG)
        for (part in pieces) {
            val start = (part.position*scale).roundToInt()-offset
            val end = ((part.position+part.length)*scale).roundToInt()-offset
            if (end<=0 || start >= (if (wide) width else height)) continue
            tile(part,obscure) { image,src ->
                val dest = if (wide) Rect(start,0,end,(src.height()*scale).roundToInt())
                    else Rect(0,start,(src.width()*scale).roundToInt(),end)
                canvas.drawBitmap(image,src,dest,paint)
            }
        }
        return result
    }
    fun jpeg(file: File) {
        val scale = minOf(1.0,65500.0/max(w,h),sqrt(8000000.0/w/h))
        val image = render(max(1,(w*scale).toInt()),max(1,(h*scale).toInt()),scale)
        try { file.outputStream().use { check(image.compress(Bitmap.CompressFormat.JPEG,94,it)) } }
        finally { image.recycle() }
    }
    val pageCount get() = ceil(roll.length*595.0/roll.cross/842).toInt()
    fun pdf(file: File) {
        val doc = PdfDocument()
        try {
            val pw = if (wide) 842 else 595
            val ph = if (wide) 595 else 842
            for (i in 0 until pageCount) {
                // The platform may retain recorded page images until writeTo.
                val image = render(pw,ph,595.0/roll.cross,i*842)
                val page = doc.startPage(PdfDocument.PageInfo.Builder(pw,ph,i+1).create())
                try { page.canvas.drawBitmap(image,null,Rect(0,0,pw,ph),null) }
                finally { doc.finishPage(page); image.recycle() }
            }
            file.outputStream().use { doc.writeTo(it) }
        } finally { doc.close() }
    }
    fun card(obscure: Boolean,count: String,made: String): Bitmap {
        val scale = min(940.0/w,1050.0/h)
        val image = render(max(1,(w*scale).toInt()),max(1,(h*scale).toInt()),scale,obscure=obscure)
        val out = Bitmap.createBitmap(1080,1350,Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        canvas.drawColor(0xff111317.toInt())
        canvas.drawBitmap(image,(1080-image.width)/2f,140+(1050-image.height)/2f,null)
        image.recycle()
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xffe25525.toInt()
            textSize = 37f
            typeface = Typeface.MONOSPACE
        }
        canvas.drawRect(48f,119f,1032f,124f,paint)
        paint.color = Color.WHITE
        canvas.drawText("$count   /   $w × $h px",48f,86f,paint)
        canvas.drawText(made,48f,1280f,paint)
        return out
    }
}
