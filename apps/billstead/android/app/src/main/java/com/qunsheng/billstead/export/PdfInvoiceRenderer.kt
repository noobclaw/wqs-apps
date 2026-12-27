package com.qunsheng.billstead.export

import android.content.Context
import android.graphics.*
import android.graphics.pdf.*
import android.os.ParcelFileDescriptor
import android.util.Base64
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.amount
import com.qunsheng.billstead.core.display
import com.qunsheng.billstead.core.decimal
import com.qunsheng.billstead.data.Profile
import com.qunsheng.billstead.model.*
import java.io.File

class PdfInvoiceRenderer(private val context: Context) {
    private val locale = context.resources.configuration.locales[0]
    private val serif = context.resources.getFont(R.font.source_serif_4_semibold)

    fun render(entry: Entry, profile: Profile): File {
        val file = File.createTempFile("bill-", ".pdf", File(context.cacheDir, "out").apply { mkdirs() })
        try {
            val pdf = PdfDocument()
            try {
                var current: PdfDocument.Page? = null
                drawPages(entry, profile, { width, height, index ->
                    pdf.startPage(PdfDocument.PageInfo.Builder(width,height,index).create())
                        .also { current = it }.canvas
                }, { pdf.finishPage(checkNotNull(current)) })
                file.outputStream().use { pdf.writeTo(it) }
                check(file.length() > 2048 && pdf.pages.isNotEmpty())
                file.inputStream().use { stream -> check(ByteArray(5).also { check(stream.read(it) == 5) }.decodeToString() == "%PDF-") }
                open(file).use { reader ->
                    check(reader.pageCount == pdf.pages.size)
                    repeat(reader.pageCount) { index ->
                        reader.openPage(index).use {
                            check(it.width == entry.doc.paper.width && it.height == entry.doc.paper.height)
                        }
                    }
                }
            } finally {
                pdf.close()
            }
            return file
        } catch (ex: Exception) {
            file.delete()
            throw ex
        }
    }

    private fun open(file: File) = PdfRenderer(ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY))
    fun preview(file: File, index: Int): Pair<Bitmap,Int> = open(file).use { reader ->
        reader.openPage(index).use { page ->
            val image = Bitmap.createBitmap(page.width * 2, page.height * 2, Bitmap.Config.ARGB_8888)
            image.eraseColor(Color.WHITE)
            page.render(image, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            image to reader.pageCount
        }
    }

    internal fun drawPages(entry: Entry, profile: Profile, start: (Int,Int,Int) -> Canvas, finish: () -> Unit) {
        Layout(entry, profile, start, finish).draw()
    }

    private inner class Layout(val e: Entry, val profile: Profile,
                               val startPage: (Int,Int,Int) -> Canvas, val finish: () -> Unit) {
        val d = e.doc
        val w = d.paper.width
        val h = d.paper.height
        val edge = w - 40f
        val brand = Color.rgb(15,94,112)
        val ink = Color.rgb(18,23,29)
        val hair = Color.rgb(227,223,215)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { textAlign = Paint.Align.LEFT }
        val logo = profile.logo.takeIf { it.isNotBlank() }?.let {
            val bytes = Base64.decode(it, Base64.DEFAULT)
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        }
        var index = 0
        lateinit var canvas: Canvas
        var y = 0f
        fun label(id: Int) = context.getString(id)
        fun text(value: String, x: Float, baseline: Float, size: Float, width: Float,
                 right: Boolean = false, color: Int = ink, face: Typeface = Typeface.DEFAULT) {
            paint.apply {
                style = Paint.Style.FILL
                this.color = color
                typeface = face
                textSize = size
                textScaleX = 1f
                textScaleX = minOf(1f, width / measureText(value).coerceAtLeast(1f))
            }
            val drawX = if (right) x - paint.measureText(value) else x
            canvas.drawText(value, drawX, baseline, paint)
        }
        fun rule() {
            paint.color = hair
            canvas.drawRect(40f,y,edge,y+1,paint)
        }
        fun next(tableHeader: Boolean) {
            if (index > 0) finish()
            canvas = startPage(w,h,++index)
            val offset = if (logo != null) 96f else 40f
            logo?.let {
                val scale = 44f / maxOf(it.width,it.height)
                canvas.drawBitmap(it,null,RectF(40f,32f,40f+it.width*scale,32f+it.height*scale),null)
            }
            text(profile.name.ifBlank { label(R.string.app_name) },offset,52f,19f,265f,face=serif)
            text(profile.address.replace('\n',' '),offset,71f,10f,265f)
            val title = when(d.kind) {
                Kind.ESTIMATE -> R.string.estimate
                Kind.INVOICE -> R.string.invoice
                Kind.RECEIPT -> R.string.receipt
            }
            text(label(title),edge,52f,24f,180f,true,brand,serif)
            text(d.number,edge,72f,12f,180f,true)
            y = 86f
            rule()
            text(label(R.string.client),40f,105f,10f,260f,color=brand)
            text(d.client,40f,122f,13f,260f)
            text(d.address.replace('\n',' '),40f,140f,10f,260f)
            text(label(R.string.issued) + "   " + d.issued,edge,105f,11f,224f,true)
            if (d.kind != Kind.RECEIPT) text(label(R.string.due) + "   " + d.due,edge,122f,11f,224f,true)
            text(d.source,edge,140f,10f,224f,true,brand)
            if (tableHeader) {
                paint.color = brand
                canvas.drawRect(40f,155f,edge,180f,paint)
                text(label(R.string.description),48f,172f,11f,202f,color=Color.WHITE)
                text(label(R.string.qty),325f,172f,11f,65f,true,Color.WHITE)
                text(label(R.string.price),423f,172f,11f,90f,true,Color.WHITE)
                text(label(R.string.amount),edge-8,172f,11f,110f,true,Color.WHITE)
            }
            text(d.number + "   ·   " + d.currency,40f,h-25f,10f,300f)
            text(index.toString(),edge,h-25f,10f,60f,true)
            y = if (tableHeader) 180f else 155f
        }

        fun wrap(value: String, width: Float, emit: (String) -> Unit) {
            for (line in value.lines()) {
                var start = 0
                do {
                    paint.typeface = Typeface.DEFAULT
                    paint.textScaleX = 1f
                    paint.textSize = 11f
                    val count = paint.breakText(line,start,line.length,true,width,null).coerceAtLeast(1)
                    val end = minOf(line.length, start + count)
                    emit(line.substring(start,end))
                    start = end
                } while (start < line.length)
            }
        }

        fun draw() {
            try {
                next(tableHeader = e.lines.isNotEmpty())
                e.lines.forEach { line ->
                    var first = true
                    wrap(line.description,200f) { part ->
                        if (y + 30 > h - 48) next(tableHeader = true)
                        if (first) {
                            text(line.quantity + " " + line.unit,325f,y+19,11f,65f,true)
                            text(line.price.decimal().display(d.currency,locale),423f,y+19,11f,90f,true)
                            text(line.amount().display(d.currency,locale),edge-8,y+19,11f,110f,true)
                            first = false
                        }
                        text(part,48f,y+19,11f,200f)
                        y += 30
                    }
                    rule()
                }
                val t = e.totals
                val rows = mutableListOf(R.string.subtotal to t.subtotal)
                if (t.discount.signum() > 0) rows += R.string.discount to t.discount.negate()
                rows += R.string.tax to t.tax
                rows += R.string.total to t.total
                if (d.kind != Kind.ESTIMATE) {
                    rows += R.string.paid to t.paid
                    rows += R.string.balance to t.balance
                }
                val blockHeight = maxOf(rows.size * 23, if (d.signature.isBlank()) 0 else 100)
                if (y + blockHeight + 18 > h - 48) next(tableHeader = false)
                val top = y
                rows.forEach { (id, value) ->
                    val bold = id == R.string.total || id == R.string.balance
                    val title = label(id) + if (id == R.string.tax) " (" + d.rate.ifEmpty { "0" } + "%)" else ""
                    y += 23
                    text(title,280f,y,12f,125f)
                    text(value.display(d.currency,locale),edge-8,y,if (bold) 16f else 12f,135f,true,
                        if (bold) brand else ink, if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT)
                }
                paint.apply {
                    style = Paint.Style.STROKE
                    strokeCap = Paint.Cap.ROUND
                    strokeWidth = 1.6f
                    color = brand
                }
                signatureStrokes(d.signature).forEach { points ->
                    val path = Path()
                    points.forEachIndexed { i, p ->
                        val x = 45f + p.x * 190f
                        val sy = top + 10f + p.y * 82f
                        if (i == 0) path.moveTo(x,sy) else path.lineTo(x,sy)
                    }
                    canvas.drawPath(path,paint)
                }
                y = top + blockHeight + 18
                if (d.notes.isNotBlank()) wrap(d.notes,edge-40) {
                    if (y + 18 > h - 48) next(tableHeader = false)
                    y += 18
                    text(it,40f,y,11f,edge-40)
                }
            } finally {
                if (index > 0) finish()
            }
        }
    }
}

fun signatureStrokes(data: String): List<List<PointF>> = data.split('|').map { stroke ->
    stroke.split(';').mapNotNull { pair ->
        val x = pair.substringBefore(',').toFloatOrNull()
        val y = pair.substringAfter(',').toFloatOrNull()
        if (x != null && y != null && x in 0f..1f && y in 0f..1f) PointF(x,y) else null
    }
}
