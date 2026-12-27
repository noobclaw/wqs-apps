package com.qunsheng.billstead

import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.*
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.util.Base64
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.export.*
import com.qunsheng.billstead.model.*
import java.io.ByteArrayOutputStream
import java.util.Locale
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion=35)
class NativePdfTest {
    @Test fun documentSpecificDatesTotalsAndCurrency() {
        val ctx = ApplicationProvider.getApplicationContext<Context>()
        val config = Configuration(ctx.resources.configuration).apply { setLocale(Locale.US) }
        val renderer = PdfInvoiceRenderer(ctx.createConfigurationContext(config))
        fun read(kind: Kind, discount: String): String {
            val doc = Document(number="TEST-01",kind=kind,client="Studio",currency="USD",
                issued="2026-01-01",due="2026-01-15",discount=discount)
            val file = renderer.render(Entry(doc,listOf(Line(doc.id,0,"Oak","2","1200"))),Profile())
            try {
                return PdfRenderer(ParcelFileDescriptor.open(file,ParcelFileDescriptor.MODE_READ_ONLY)).use { pdf ->
                    pdf.openPage(0).use { page ->
                        page.textContents.joinToString("") { it.text }.filterNot { it.isWhitespace() }
                    }
                }
            } finally { file.delete() }
        }
        val receipt = read(Kind.RECEIPT,"")
        assertTrue(receipt.contains("$1,200.00"))
        assertFalse(receipt.contains("2026-01-15"))
        assertFalse(receipt.contains("Discount"))
        val estimate = read(Kind.ESTIMATE,"10")
        assertTrue(estimate.contains("2026-01-15"))
        assertFalse(estimate.contains("Paid"))
        assertFalse(estimate.contains("Balancedue"))
        assertTrue(estimate.contains("-$240.00"))
    }

    @Test fun TC_PDF_01_02_nativeReadbackAndShare() {
        val ctx = ApplicationProvider.getApplicationContext<Context>()
        val config = Configuration(ctx.resources.configuration).apply { setLocale(Locale.US) }
        val renderer = PdfInvoiceRenderer(ctx.createConfigurationContext(config))
        val logo = ByteArrayOutputStream()
        Bitmap.createBitmap(60,60,Bitmap.Config.ARGB_8888).apply {
            eraseColor(Color.BLUE)
            compress(Bitmap.CompressFormat.PNG,100,logo)
        }
        val profile = Profile(name="Studio",logo=Base64.encodeToString(logo.toByteArray(),Base64.NO_WRAP))
        for (paper in PaperSize.entries) {
            val d = Document(number="INV-001",client="東京 Studio",paper=paper,
                signature="0.1,0.1;0.5,0.95;0.9,0.1")
            val entry = Entry(d,List(25) { Line(d.id,it,"安裝 Gebäudereinigungsdienstleistung","1","33.33") })
            val file = renderer.render(entry,profile)
            assertTrue(file.length()>2048)
            val text = StringBuilder()
            PdfRenderer(ParcelFileDescriptor.open(file,ParcelFileDescriptor.MODE_READ_ONLY)).use { pdf ->
                assertTrue(pdf.pageCount>=2)
                repeat(pdf.pageCount) { i ->
                    pdf.openPage(i).use { page ->
                        assertEquals(paper.width,page.width)
                        assertEquals(paper.height,page.height)
                        val content = page.textContents.joinToString("") { it.text }.filterNot { it.isWhitespace() }
                        assertTrue(content.contains(d.number))
                        text.append(content)
                    }
                }
            }
            assertTrue("Expected 833.25 in PDF text: $text", text.contains("833.25"))
            assertFalse(text.contains("watermark",true))
            assertEquals(Intent.ACTION_CHOOSER,shareIntent(ctx,file,"application/pdf",d.id).action)
            assertEquals(paper.width*2,renderer.preview(file,0).first.width)
            file.delete()
        }
    }
}
