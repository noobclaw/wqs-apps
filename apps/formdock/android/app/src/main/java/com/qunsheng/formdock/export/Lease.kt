package com.qunsheng.formdock.export

import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import com.qunsheng.formdock.Draft
import com.qunsheng.formdock.Field
import com.qunsheng.formdock.Ink
import com.qunsheng.formdock.Point
import com.qunsheng.formdock.Signature
import java.io.ByteArrayOutputStream

// The example document is an English-language source, independent of app language.
fun Sources.lease(): Draft {
    val sections = listOf(
        "Residential lease" to listOf("Cedar Street Properties agrees to lease the dwelling below to",
            "the tenant for twelve months starting on the date shown.", "Rent is due on the first day of each calendar month."),
        "Rent and deposit" to listOf("The deposit is held against unpaid rent and damage beyond",
            "ordinary wear. The landlord will provide a written statement", "of deductions within thirty days after possession ends."),
        "Care of the premises" to listOf("The tenant will keep the property clean and promptly report",
            "leaks or unsafe conditions. Except in an emergency, entry", "requires at least twenty-four hours of prior notice."),
        "Tenant acknowledgment" to listOf("By signing below, the tenant accepts the terms of this lease",
            "and confirms receipt of a copy of the agreement, including", "all disclosures and attachments.")
    )
    val pdf = PdfDocument()
    val bytes = ByteArrayOutputStream()
    try {
        sections.forEachIndexed { index, (title, lines) ->
            val page = pdf.startPage(PdfDocument.PageInfo.Builder(612, 816, index + 1).create())
            try {
                val c = page.canvas
                val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xff272e39.toInt() }
                fun text(s: String, x: Int, y: Int, size: Int, face: Typeface = Typeface.SERIF) {
                    paint.textSize = size.toFloat()
                    paint.typeface = face
                    c.drawText(s, x.toFloat(), y.toFloat(), paint)
                }
                text("R E S I D E N T I A L   L E A S E", 40, 54, 14, Typeface.MONOSPACE)
                text("LA–2026–048", 462, 54, 15, Typeface.MONOSPACE)
                c.drawLine(40f, 74f, 572f, 74f, paint)
                val bold = Typeface.create(Typeface.SERIF, Typeface.BOLD)
                text(title, 40, 134, 36, bold)
                lines.forEachIndexed { n, s -> text(s, 40, 180 + 28*n, 19) }
                text("Full legal name", 40, 290, 19, bold)
                text("Date signed", 386, 290, 19, bold)
                text("Property address", 40, 392, 19, bold)
                text("I have reviewed the terms on this page.", 80, 510, 19)
                text("Tenant signature", 40, 575, 19, bold)
                paint.style = Paint.Style.STROKE
                paint.color = 0xffa78a54.toInt()
                c.drawRect(40f, 302f, 364f, 354f, paint)
                c.drawRect(386f, 302f, 572f, 354f, paint)
                c.drawRect(40f, 405f, 572f, 457f, paint)
                c.drawRect(40f, 487f, 68f, 515f, paint)
                c.drawRect(40f, 588f, 572f, 710f, paint)
                c.drawLine(40f, 744f, 572f, 744f, paint)
                paint.style = Paint.Style.FILL
                text("Cedar Street Properties    /    Sample", 40, 782, 16)
                text("Page ${index+1} of 4", 480, 782, 16)
            } finally { pdf.finishPage(page) }
        }
        pdf.writeTo(bytes)
    } finally { pdf.close() }
    val sample = Signature("MP", Ink.BLUE, listOf(listOf(Point(.05f,.8f), Point(.2f,.03f),
        Point(.19f,.9f),Point(.4f,.1f),Point(.29f,.8f),Point(.52f,.39f),Point(.43f,.97f),
        Point(.62f,.01f),Point(.94f,.24f),Point(.42f,.62f),Point(.95f,.65f))), true)
    val fields = (1..3).flatMap { p -> listOf(
        Field(p, "Maya Park", x=.066f, y=.371f, w=.52f, h=.062f),
        Field(p, "12/26/2026", x=.631f, y=.371f, w=.30f, h=.062f),
        Field(p, "48 Cedar St, Apt 4B, Portland, OR", x=.066f, y=.497f, w=.865f, h=.062f),
        Field(p, check=true, x=.066f, y=.597f, w=.045f, h=.034f)
    ) } + Field(1, signature=sample, x=.07f, y=.73f, w=.54f, h=.12f)
    return importPdf(bytes.toByteArray().inputStream(), "Lease_Agreement_2026.pdf").copy(fields=fields)
}
