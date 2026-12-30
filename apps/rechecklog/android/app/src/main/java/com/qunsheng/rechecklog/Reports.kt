package com.qunsheng.rechecklog

import android.content.Context
import android.graphics.*
import android.graphics.pdf.PdfDocument
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.text.StaticLayout
import android.text.TextPaint
import java.io.File
import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.min

fun aspectFit(w: Int, h: Int, box: RectF): RectF {
    val scale = min(box.width() / w, box.height() / h)
    val x = (box.width() - w * scale) / 2
    val y = (box.height() - h * scale) / 2
    return RectF(box.left + x, box.top + y, box.right - x, box.bottom - y)
}

fun Canvas.drawMarks(bounds: RectF, marks: List<Mark>) {
    val unit = min(bounds.height(), bounds.width()) / 18
    val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        strokeCap = Paint.Cap.ROUND
        style = Paint.Style.STROKE
    }
    save()
    clipRect(bounds)
    for (mark in marks) {
        val x = bounds.left + mark.x * bounds.width()
        val y = bounds.top + mark.y * bounds.height()
        for (outline in listOf(true, false)) {
            pen.color = if (outline) Color.BLACK else 0xFFFFAF00.toInt()
            pen.strokeWidth = unit * if (outline) .36f else .21f
            when (mark.tool) {
                Tool.CIRCLE -> drawCircle(x, y, unit * 1.65f, pen)
                Tool.PIN -> {
                    drawLine(x, y, x, y - unit, pen)
                    drawCircle(x, y - 1.45f * unit, .45f * unit, pen)
                }
                Tool.ARROW -> {
                    drawLine(x - 2 * unit, y + 2 * unit, x, y, pen)
                    drawLine(x - unit, y, x, y, pen)
                    drawLine(x, y + unit, x, y, pen)
                }
            }
        }
    }
    restore()
}

val Status.label get() = when (this) {
    Status.OPEN -> R.string.open
    Status.REOPENED -> R.string.reopened
    Status.VERIFIED -> R.string.verified
}

private const val NAVY = 0xff14181f.toInt()
private const val STEEL = 0xff244b7a.toInt()
private const val GREEN = 0xff0f8159.toInt()
private const val RED = 0xffd1342f.toInt()
private const val AMBER = 0xffd98a00.toInt()

private fun ink(size: Float, tint: Int = NAVY, bold: Boolean = false) =
    TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        color = tint
        textSize = size
        isFakeBoldText = bold
    }

private fun Canvas.line(text: String, x: Float, y: Float, width: Float, paint: Paint) {
    save()
    translate(x, y)
    val fit = min(1f, width / paint.measureText(text).coerceAtLeast(1f))
    scale(fit, fit)
    drawText(text, 0f, 0f, paint)
    restore()
}

data class Scope(val trade: String, val since: Int)
data class ReportPage(val image: Bitmap, val count: Int)

fun render(file: File, index: Int): ReportPage {
    val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
    val renderer = try { PdfRenderer(descriptor) } catch (e: Exception) {
        descriptor.close()
        throw e
    }
    return renderer.use { pdf ->
        pdf.openPage(index).use { page ->
            val image = Bitmap.createBitmap(page.width * 2, page.height * 2, Bitmap.Config.ARGB_8888)
            image.eraseColor(Color.WHITE)
            page.render(image, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            ReportPage(image, pdf.pageCount)
        }
    }
}

internal data class Evidence(val visit: Int, val photo: Photo)

// Pair the same photo index across consecutive evidence-bearing visits. Keep any
// remaining photos once, in capture order, even for unequal counts or solo visits.
internal fun photoRows(visits: List<Visit>): List<List<Evidence>> = buildList {
    val rounds = visits.filter { it.photos.isNotEmpty() }.map { visit ->
        visit.photos.map { Evidence(visit.number, it) }
    }
    for (pair in rounds.chunked(2)) {
        val before = pair.first()
        val after = pair.getOrNull(1).orEmpty()
        val matched = min(before.size, after.size)
        repeat(matched) { i -> add(listOf(before[i], after[i])) }
        addAll((before.drop(matched) + after.drop(matched)).chunked(2))
    }
}

class Reports(val context: Context, val store: Store) {
    private val locale = context.resources.configuration.locales[0] ?: Locale.ENGLISH
    private val captionFormat = DateTimeFormatter.ofPattern("MMM d · HH:mm 'UTC'", locale).withZone(ZoneOffset.UTC)
    private val visitFormat = DateTimeFormatter.ofPattern("MMM d, uuuu · HH:mm 'UTC'", locale).withZone(ZoneOffset.UTC)
    internal fun caption(time: String): String = captionFormat.format(Instant.parse(time))

    private fun s(key: Int) = context.getString(key)

    fun pdf(job: Job, paper: Paper, scope: Scope? = null): File {
        val target = File(store.root, "reports/${job.id}-${paper.name}-${if (scope == null) "full" else "delta"}.pdf")
        val document = PdfDocument()
        try {
            var page: PdfDocument.Page? = null
            try {
                draw(job, paper, scope) { number ->
                    page?.let { document.finishPage(it) }
                    page = null
                    val info = PdfDocument.PageInfo.Builder(paper.w, paper.h, number).create()
                    document.startPage(info).also { page = it }.canvas
                }
            } finally {
                page?.let { document.finishPage(it) }
            }
            atomic(target) { document.writeTo(it) }
        } finally {
            document.close()
        }
        return target
    }

    internal fun draw(job: Job, paper: Paper, scope: Scope?, newPage: (Int) -> Canvas) {
        val issues = scope?.let { job.delta(it.trade, it.since) } ?: job.issues
        val width = paper.w - 64
        val bottom = paper.h - 40
        val heading = scope?.let { "${s(R.string.delta)} · ${it.trade} · ${s(R.string.since)} ${it.since}" }
            ?: s(R.string.full)
        var number = 0
        var y = 0
        lateinit var canvas: Canvas
        fun next() {
            canvas = newPage(++number)
            with(canvas) {
                drawRect(32f, 25f, 36f, 55f, ink(1f, AMBER))
                line(job.name, 44f, 39f, width - 112f, ink(18f, bold = true))
                line(heading, 44f, 54f, width - 112f, ink(10f, STEEL))
                line("${issues.count { it.verified }}/${issues.size}", paper.w - 105f, 47f, 70f, ink(17f, GREEN, true))
                drawLine(32f, 64f, paper.w - 32f, 64f, ink(1f))
                line(listOf(job.client, job.address).filter { it.isNotBlank() }.joinToString(" · "),
                    32f, paper.h - 20f, width - 50f, ink(9f, STEEL))
                drawText(number.toString(), paper.w - 50f, paper.h - 20f, ink(10f))
            }
            val totals = listOf(Status.VERIFIED to GREEN, Status.REOPENED to RED, Status.OPEN to AMBER)
            totals.forEachIndexed { i, (status, color) ->
                val count = issues.count { it.latest.status == status }
                canvas.line("$count  ${s(status.label)}", 32f + i * width / 3, 83f, width / 3f - 8f, ink(11f, color, true))
            }
            y = 98
        }
        next()
        for (item in issues.sortedBy { it.verified }) {
            val notes = item.visits.map { visit ->
                val time = visitFormat.format(Instant.parse(visit.time))
                val text = "V${visit.number} · $time · ${s(visit.status.label)}\n${visit.note}".trimEnd()
                StaticLayout.Builder.obtain(text, 0, text.length, ink(11f), width)
                    .setIncludePad(false).build()
            }
            val rows = photoRows(item.visits)
            val textHeight = notes.sumOf { it.height + 12 }
            val fixedHeight = 48 + textHeight
            val rowCount = rows.size.coerceAtLeast(1)
            val preferred = ((bottom - 98 - fixedHeight) / rowCount).coerceIn(85, 252)
            val remaining = (bottom - y - fixedHeight) / rowCount
            // Fit another complete issue if the photos can keep at least 75% of their height.
            val rowH = if (rows.isEmpty() || remaining < maxOf(85, preferred * 3 / 4)) {
                if (y > 98 && y + fixedHeight + preferred * rows.size > bottom) next()
                preferred
            } else min(preferred, remaining)
            fun title() {
                with(canvas) {
                    line("${item.tag}   ${item.title}", 32f, y + 14f, width - 100f, ink(14f, bold = true))
                    val statusColor = when (item.latest.status) {
                        Status.VERIFIED -> GREEN
                        Status.REOPENED -> RED
                        Status.OPEN -> AMBER
                    }
                    line(s(item.latest.status.label), paper.w - 125f, y + 14f, 93f, ink(11f, statusColor, true))
                    line("${item.room}  /  ${item.trade}", 32f, y + 29f, width.toFloat(), ink(11f, STEEL))
                }
                y += 36
            }
            title()
            for (row in rows) {
                if (y + rowH > bottom) { next(); title() }
                val columnWidth = if (row.size == 1) width.toFloat() else (width - 8f) / 2
                row.forEachIndexed { index, (number, photo) ->
                    val x = 32f + index * (columnWidth + 8f)
                    val bitmap = decode(store.file(job, photo), 512)
                    val box = aspectFit(bitmap.width, bitmap.height,
                        RectF(x, y.toFloat(), x + columnWidth, y + rowH - 18f))
                    with(canvas) {
                        drawBitmap(bitmap, null, box, Paint(Paint.FILTER_BITMAP_FLAG))
                        drawMarks(box, photo.marks)
                        val label = "V$number   ${caption(photo.time)}"
                        val paint = ink(9f, STEEL, true)
                        val inset = ((columnWidth - paint.measureText(label)) / 2f).coerceAtLeast(0f)
                        line(label, x + inset, y + rowH - 6f, columnWidth, paint)
                    }
                }
                y += rowH
            }
            for (layout in notes) {
                // Oversize histories break only at measured lines or complete image rows.
                var start = 0
                while (start < layout.lineCount) {
                    if (y + 24 > bottom) { next(); title() }
                    val top = layout.getLineTop(start)
                    var end = start + 1
                    while (end < layout.lineCount && y + layout.getLineBottom(end) - top <= bottom) end++
                    val height = layout.getLineBottom(end - 1) - top
                    with(canvas) {
                        save()
                        clipRect(32, y, 32 + width, y + height)
                        translate(32f, (y - top).toFloat())
                        layout.draw(this)
                        restore()
                    }
                    y += height + 6
                    start = end
                }
                y += 6
            }
            canvas.drawLine(32f, y.toFloat(), paper.w - 32f, y.toFloat(), ink(1f, Color.LTGRAY))
            y += 12
        }
    }

    fun card(job: Job, hideClient: Boolean = true): Bitmap {
        val image = Bitmap.createBitmap(1080, 1350, Bitmap.Config.ARGB_8888)
        with(Canvas(image)) {
            drawColor(0xff121c2a.toInt())
            val white = ink(56f, Color.WHITE, true)
            val light = ink(33f, 0xffdde4ec.toInt())
            drawRect(72f, 80f, 80f, 160f, ink(1f, AMBER))
            line(job.name, 108f, 137f, 890f, white)
            if (!hideClient) line("${job.client}  ${job.address}", 72f, 220f, 930f, light)
            val items = job.issues
            val count = items.count { it.verified }
            line("$count/${items.size}", 68f, 430f, 900f, ink(150f, Color.WHITE, true))
            line("${s(R.string.verified)}   ·   ${s(R.string.visit)} ${job.round}", 72f, 505f, 920f, ink(44f, 0xff46d59f.toInt()))
            fun bar(list: List<Issue>, y: Float, h: Float, x: Float = 72f) {
                var left = x
                for ((state, tint) in listOf(Status.VERIFIED to GREEN, Status.REOPENED to RED, Status.OPEN to AMBER)) {
                    val right = left + list.count { it.latest.status == state } * (1008f - x) / list.size.coerceAtLeast(1)
                    if (right > left) drawRoundRect(left, y, maxOf(left, right - 2f), y + h, 6f, 6f, ink(1f, tint))
                    left = right
                }
            }
            bar(items, 575f, 66f)
            val groups = items.groupBy { it.trade }.entries.take(7)
            groups.forEachIndexed { i, (trade, list) ->
                val y = 740f + i * 70
                line(trade, 72f, y, 320f, light)
                line("${list.count { it.verified }}/${list.size}", 415f, y, 138f, light)
                bar(list, y - 25, 23f, 575f)
            }
            line("RecheckLog    /    ${s(R.string.closure)}", 72f, 1270f, 920f, light)
        }
        return image
    }
}
