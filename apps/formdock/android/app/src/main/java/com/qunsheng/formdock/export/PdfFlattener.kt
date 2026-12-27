package com.qunsheng.formdock.export

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.graphics.pdf.PdfRenderer
import android.os.Build
import android.os.ParcelFileDescriptor
import com.qunsheng.formdock.Draft
import com.qunsheng.formdock.Field
import com.qunsheng.formdock.Signature
import java.io.File
import java.io.InputStream
import java.io.IOException
import java.security.MessageDigest
import java.text.Normalizer
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

private fun MessageDigest.hex() = digest().joinToString("") { "%02x".format(it) }

fun InputStream.sha256(): String {
    val digest = MessageDigest.getInstance("SHA-256")
    val buffer = ByteArray(65536)
    while (true) {
        val n = read(buffer)
        if (n < 0) break
        digest.update(buffer, 0, n)
    }
    return digest.hex()
}

fun File.sha256() = inputStream().use { it.sha256() }
class LockedPdf(cause: SecurityException) : IOException(cause)

fun File.readerPdf(): PdfRenderer {
    val descriptor = ParcelFileDescriptor.open(this, ParcelFileDescriptor.MODE_READ_ONLY)
    try {
        return PdfRenderer(descriptor) // Takes ownership only after successful construction.
    } catch (error: Throwable) {
        runCatching { descriptor.close() }
        if (error is SecurityException) throw LockedPdf(error)
        throw error
    }
}

class CertificateScan {
    private var tail = ""
    private var sig = false
    private var range = false
    val hasDigitalSignature get() = sig && range
    fun accept(bytes: ByteArray, size: Int = bytes.size) {
        if (hasDigitalSignature) return
        val data = tail + String(bytes, 0, size, Charsets.ISO_8859_1)
        sig = sig || "/Sig" in data
        range = range || "/ByteRange" in data
        tail = data.takeLast(10)
    }
}

class Sources(private val dir: File) {
    init { dir.mkdirs() }
    fun original(hash: String) = File(dir, "$hash.pdf")

    fun importPdf(stream: InputStream, name: String): Draft {
        val temp = File.createTempFile("import", ".tmp", dir)
        try {
            val scan = CertificateScan()
            val digest = MessageDigest.getInstance("SHA-256")
            temp.outputStream().use { out ->
                val bytes = ByteArray(65536)
                while (true) {
                    val n = stream.read(bytes)
                    if (n < 0) break
                    digest.update(bytes, 0, n)
                    scan.accept(bytes, n)
                    out.write(bytes, 0, n)
                }
                out.fd.sync()
            }
            val hash = digest.hex()
            check(hash == temp.sha256())
            val count = temp.readerPdf().use { pdf ->
                require(pdf.pageCount > 0)
                repeat(pdf.pageCount) { index ->
                    pdf.openPage(index).use { require(it.width > 0 && it.height > 0) }
                }
                pdf.pageCount
            }
            val to = original(hash)
            if (to.exists()) check(to.sha256() == hash)
            else check(temp.setReadOnly() && temp.renameTo(to))
            return Draft(hash, name, count, scan.hasDigitalSignature)
        } finally { temp.delete() }
    }
}

fun PdfRenderer.Page.raster(scale: Float, print: Boolean): Bitmap {
    // PdfRenderer reports the visible page in its displayed orientation, in points.
    require(width > 0 && height > 0)
    val cap = sqrt(10_000_000.0 / width / height).toFloat()
    val factor = min(scale, min(cap, 8192f / maxOf(width, height)))
    val w = maxOf(1, (width * factor).roundToInt())
    val h = maxOf(1, (height * factor).roundToInt())
    val image = Bitmap.createBitmap(w, h, if (print) Bitmap.Config.RGB_565 else Bitmap.Config.ARGB_8888)
    try {
        image.eraseColor(Color.WHITE)
        if (!print) {
            render(image, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            return image
        }
        // PdfRenderer requires ARGB_8888. Reuse a small strip instead of allocating
        // a second full page, then retain only opaque RGB_565 for PdfDocument.
        val canvas = Canvas(image)
        val strip = Bitmap.createBitmap(w, minOf(h, 256), Bitmap.Config.ARGB_8888)
        try {
            val transform = Matrix()
            for (top in 0 until h step strip.height) {
                strip.eraseColor(Color.WHITE)
                transform.setScale(w.toFloat() / width, h.toFloat() / height)
                transform.postTranslate(0f, -top.toFloat())
                render(strip, null, transform, PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
                canvas.drawBitmap(strip, 0f, top.toFloat(), null)
            }
        } finally { strip.recycle() }
        return image
    } catch (error: Throwable) {
        image.recycle()
        throw error
    }
}

fun drawInk(canvas: Canvas, pen: Signature, area: RectF) {
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = pen.ink.argb
        style = Paint.Style.STROKE
        strokeWidth = area.height() * .022f
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    fun x(v: Float) = area.left + v * area.width()
    fun y(v: Float) = area.top + v * area.height()
    pen.strokes.filter { it.isNotEmpty() }.forEach { line ->
        val path = Path()
        path.moveTo(x(line.first().x), y(line.first().y))
        for (i in 1..line.lastIndex) {
            val a = line[i - 1]
            val b = line[i]
            path.quadTo(x(a.x), y(a.y), x((a.x + b.x) / 2), y((a.y + b.y) / 2))
        }
        path.lineTo(x(line.last().x), y(line.last().y))
        canvas.drawPath(path, paint)
    }
}

// Preview and output share the same layout in the displayed page coordinate system.
fun drawField(canvas: Canvas, field: Field, area: RectF) {
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = 0xff171a1f.toInt()
        typeface = Typeface.DEFAULT
        textAlign = Paint.Align.LEFT
    }
    when {
        field.signature != null -> drawInk(canvas, field.signature, area)
        field.check -> {
            val side = min(area.width(), area.height())
            val l = area.centerX() - side / 2
            val t = area.centerY() - side / 2
            paint.color = 0xff9a6b10.toInt()
            canvas.drawRect(l, t, l + side, t + side, paint)
            paint.color = Color.WHITE
            paint.strokeWidth = side * .1f
            paint.style = Paint.Style.STROKE
            canvas.drawPath(Path().apply {
                moveTo(l + side * .18f, t + side * .52f)
                lineTo(l + side * .43f, t + side * .78f)
                lineTo(l + side * .83f, t + side * .19f)
            }, paint)
        }
        else -> {
            paint.textSize = area.height() * .66f
            val margin = min(area.height() * .15f, area.width() * .08f)
            val room = area.width() - margin * 2
            val length = paint.measureText(field.text)
            if (length > room) paint.textSize *= room / length
            canvas.drawText(field.text, area.left + margin,
                area.centerY() - (paint.ascent() + paint.descent()) / 2, paint)
        }
    }
}

private fun compact(text: String) = Normalizer.normalize(text, Normalizer.Form.NFKC)
    .filterNot { it.isWhitespace() || it == '\u200b' }

object PdfFlattener {
    fun exportScale(pages: Int): Float = when {
        pages <= 10 -> 2.5f
        pages <= 25 -> 2f
        else -> 1.5f
    }

    fun export(source: File, draft: Draft, target: File) {
        require(!target.exists() && source.sha256() == draft.hash)
        val pdf = PdfDocument()
        try {
            source.readerPdf().use { renderer ->
                check(renderer.pageCount == draft.pages)
                val scale = exportScale(draft.pages)
                for (p in 1..draft.pages) {
                    renderer.openPage(p - 1).use { src ->
                        require(src.width > 0 && src.height > 0)
                        val info = PdfDocument.PageInfo.Builder(src.width, src.height, p).create()
                        val page = pdf.startPage(info)
                        try {
                            val w = src.width.toFloat()
                            val h = src.height.toFloat()
                            val bitmap = src.raster(scale, true)
                            try {
                                page.canvas.drawBitmap(bitmap, null, RectF(0f, 0f, w, h), Paint(Paint.FILTER_BITMAP_FLAG))
                            } finally { bitmap.recycle() }
                            draft.fields.filter { it.page == p }.forEach { f ->
                                drawField(page.canvas, f, RectF(f.x*w, f.y*h, (f.x+f.w)*w, (f.y+f.h)*h))
                            }
                        } finally {
                            pdf.finishPage(page)
                        }
                    }
                }
            }
            target.outputStream().use { pdf.writeTo(it) }
        } finally { pdf.close() }
        check(source.sha256() == draft.hash)
        verify(target, draft)
    }

    fun verify(file: File, draft: Draft) {
        check(file.length() > 2048)
        file.readerPdf().use { doc ->
            check(doc.pageCount == draft.pages)
            for (p in 1..doc.pageCount) {
                doc.openPage(p - 1).use { page ->
                    check(page.width > 0 && page.height > 0)
                    if (Build.VERSION.SDK_INT >= 35) {
                        val text = compact(page.textContents.joinToString("") { it.text })
                        draft.fields.filter { it.page == p && it.text.isNotBlank() }.forEach {
                            check(compact(it.text) in text)
                        }
                    }
                }
            }
        }
    }
}
