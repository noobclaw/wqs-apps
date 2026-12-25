package com.qunsheng.billstead.export

import android.content.*
import android.graphics.*
import android.os.Build
import android.provider.MediaStore
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.model.Ledger
import java.io.*

class ShareCardRenderer(private val context: Context) {
    fun render(book: Ledger, code: String, hideDetails: Boolean = true): Bitmap {
        val summary = Receivables(book.entries, code)
        val bmp = Bitmap.createBitmap(1080,1350,Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        val teal = Color.rgb(15,94,112)
        val ink = Color.rgb(18,23,29)
        val serif = context.resources.getFont(R.font.source_serif_4_semibold)
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { fontFeatureSettings = "tnum" }
        val locale = context.resources.configuration.locales[0]
        fun line(s: String, y: Int, size: Int, display: Boolean = false, color: Int = ink) {
            p.color = color
            p.typeface = if (display) serif else Typeface.DEFAULT
            p.textSize = size.toFloat()
            p.textScaleX = 1f
            p.textScaleX = minOf(1f,900f / p.measureText(s).coerceAtLeast(1f))
            c.drawText(s,80f,y.toFloat(),p)
        }
        c.drawColor(Color.rgb(247,246,242))
        line(book.profile.name.ifBlank { context.getString(R.string.app_name) },146,72,true,teal)
        p.color = teal
        c.drawRect(80f,204f,1000f,208f,p)
        line(context.getString(R.string.settled),315,46)
        line(summary.settled.size.toString(),522,198,true)
        line(context.getString(R.string.on_time),640,46)
        line(summary.punctuality,805,152,true,teal)
        p.color = Color.rgb(227,223,215)
        c.drawRoundRect(80f,880f,1000f,914f,8f,8f,p)
        var start = 80f
        val total = summary.outstanding + summary.paid
        if (total.signum() > 0) {
            listOf(summary.paid,summary.pending,summary.overdue).forEachIndexed { i, part ->
                val end = start + part.multiply(java.math.BigDecimal("920"))
                    .divide(total,0,java.math.RoundingMode.HALF_UP).toInt()
                p.color = intArrayOf(0xff157a4b.toInt(),0xffb45309.toInt(),0xffb91c1c.toInt())[i]
                if (end > start + 3) c.drawRect(start,880f,end-3,914f,p)
                start = end
            }
        }
        if (!hideDetails) {
            line(context.getString(R.string.paid) + "   " + summary.paid.display(code,locale),1010,55,true)
            line(summary.invoices.map { it.doc.client }.distinct().take(3).joinToString("  ·  "),1098,40)
        }
        line(context.getString(R.string.made),1260,42,color=teal)
        return bmp
    }

    fun png(bitmap: Bitmap, output: OutputStream) {
        check(bitmap.compress(Bitmap.CompressFormat.PNG,100,output))
    }

    fun file(bitmap: Bitmap): File {
        val f = File.createTempFile("Billstead-", ".png", File(context.cacheDir,"out").apply { mkdirs() })
        f.outputStream().use { png(bitmap,it) }
        return f
    }

    @androidx.annotation.RequiresApi(29)
    fun save(bitmap: Bitmap) {
        check(Build.VERSION.SDK_INT >= 29)
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME,"Billstead-" + System.currentTimeMillis() + ".png")
            put(MediaStore.MediaColumns.MIME_TYPE,"image/png")
            put(MediaStore.MediaColumns.RELATIVE_PATH,"Pictures/Billstead")
            put(MediaStore.MediaColumns.IS_PENDING,1)
        }
        val uri = checkNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
        try {
            checkNotNull(resolver.openOutputStream(uri)).use { png(bitmap,it) }
            values.clear()
            values.put(MediaStore.MediaColumns.IS_PENDING,0)
            check(resolver.update(uri,values,null,null) == 1)
        } catch (ex: Exception) {
            resolver.delete(uri,null,null)
            throw ex
        }
    }
}
