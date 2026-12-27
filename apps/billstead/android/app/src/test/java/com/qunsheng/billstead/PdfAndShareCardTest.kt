package com.qunsheng.billstead

import android.content.Context
import android.graphics.*
import android.util.Base64
import androidx.test.core.app.ApplicationProvider
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.export.*
import com.qunsheng.billstead.model.*
import java.io.ByteArrayOutputStream
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk=[34])
class PdfAndShareCardTest {
    private val context get() = ApplicationProvider.getApplicationContext<Context>()

    @Test fun TC_PDF_01_and_TC_PDF_02_drawRealPagesForEachPaper() {
        val logo = Bitmap.createBitmap(40,40,Bitmap.Config.ARGB_8888).apply { eraseColor(Color.BLUE) }
        val stream = ByteArrayOutputStream()
        logo.compress(Bitmap.CompressFormat.PNG,100,stream)
        val profile = Profile(logo=Base64.encodeToString(stream.toByteArray(),Base64.NO_WRAP))
        for (paper in PaperSize.entries) {
            val bill = invoice()
            val entry = bill.copy(doc=bill.doc.copy(paper=paper,signature="0.1,0.1;0.5,0.9;0.95,0.2"),
                lines=List(25) { Line(bill.doc.id,it,"安裝 Gebäudereinigungsdienstleistung","1","33.33") })
            val pages = mutableListOf<Bitmap>()
            var finished = 0
            PdfInvoiceRenderer(context).drawPages(entry,profile,{ w,h,index ->
                assertEquals(if (paper==PaperSize.A4) 595 else 612,w)
                assertEquals(if (paper==PaperSize.A4) 842 else 792,h)
                assertEquals(pages.size+1,index)
                val image = Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)
                pages += image
                Canvas(image)
            },{ finished++ })
            assertTrue(finished>=2)
            assertEquals(pages.size,finished)
            pages.forEach {
                assertEquals(Color.BLUE,it.getPixel(48,43))
                assertEquals(Color.rgb(15,94,112),it.getPixel(46,157))
            }
        }
    }

    @Test fun notesContinuationPagesHaveNoItemHeader() {
        val bill = invoice()
        val pages = mutableListOf<Bitmap>()
        val entry = bill.copy(doc=bill.doc.copy(notes="Notes and terms\n".repeat(120)))
        PdfInvoiceRenderer(context).drawPages(entry,Profile(),{ w,h,_ ->
            val image = Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)
            pages += image
            Canvas(image)
        },{})
        assertTrue(pages.size > 1)
        val brand = Color.rgb(15,94,112)
        assertEquals(brand,pages.first().getPixel(46,157))
        pages.drop(1).forEach { assertNotEquals(brand,it.getPixel(46,157)) }
    }

    @Test fun TC_SHR_01_pngMaskedByDefaultAndUnmaskedUsesRealData() {
        val renderer = ShareCardRenderer(context)
        val e = invoice()
        val ledger = Ledger(entries=listOf(e))
        val other = Ledger(entries=listOf(e.copy(doc=e.doc.copy(client="Other"))))
        val hidden = renderer.render(ledger,"USD")
        assertTrue(hidden.sameAs(renderer.render(other,"USD",true)))
        val shown = renderer.render(ledger,"USD",false)
        assertFalse(shown.sameAs(hidden))
        assertFalse(shown.sameAs(renderer.render(other,"USD",false)))
        val out = ByteArrayOutputStream()
        renderer.png(hidden,out)
        val decoded = BitmapFactory.decodeStream(out.toByteArray().inputStream())!!
        assertEquals(1080,decoded.width)
        assertEquals(1350,decoded.height)
    }
}
