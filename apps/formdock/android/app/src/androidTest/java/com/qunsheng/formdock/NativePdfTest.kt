package com.qunsheng.formdock

import android.content.Context
import android.graphics.Color
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import com.qunsheng.formdock.export.*
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion=35)
class NativePdfTest {
    private val app get()=ApplicationProvider.getApplicationContext<Context>()

    @Test fun TC_PDF_01_immutableRotatedMixedScriptNativeReadback() {
        val folder=File(app.cacheDir,uid())
        val sources=Sources(folder)
        val original=rotatedFixture()
        val draft=sources.importPdf(original.inputStream(),"rotated.pdf")
        val file=sources.original(draft.hash)
        val pen=Signature("J",Ink.BLUE,listOf(listOf(Point(.1f,.1f),Point(.9f,.9f))),false)
        val texts=listOf("東京 契約書","Gebäudereinigungsdienstleistung","Zoë Kaiser","2026-12-26")
        val fields=texts.mapIndexed { n,s -> Field(n+1,s,w=.78f,y=.23f) } +
            Field(2,check=true,x=.2f,y=.5f,w=.10f,h=.10f) + Field(4,signature=pen,x=.2f,y=.6f,w=.6f,h=.2f)
        val target=File(folder,"signed.pdf")
        PdfFlattener.export(file,draft.copy(fields=fields),target)
        assertEquals(draft.hash,file.sha256())
        assertArrayEquals(original,file.readBytes())
        assertTrue(target.length()>2048)
        target.readerPdf().use { output ->
            assertEquals(4,output.pageCount)
            file.readerPdf().use { input ->
                repeat(4) { n ->
                    output.openPage(n).use { page ->
                        input.openPage(n).use { src ->
                            assertEquals(src.width,page.width)
                            assertEquals(src.height,page.height)
                        }
                        val text=page.textContents.joinToString("") { it.text }.filterNot { it.isWhitespace() }
                        assertTrue(text,text.contains(texts[n].filterNot { it.isWhitespace() }))
                        assertFalse(text.contains("watermark",true))
                        if(n==1 || n==3) {
                            val bitmap=page.raster(1f,false)
                            val px=if(n==1) .25f else .5f
                            val py=if(n==1) .55f else .7f
                            val x=(px*bitmap.width).toInt()
                            val y=(py*bitmap.height).toInt()
                            assertTrue((x-9..x+9).any { col -> Color.red(bitmap.getPixel(col,y))<200 })
                            bitmap.recycle()
                        }
                    }
                }
            }
        }
        assertTrue(runCatching { PdfFlattener.export(file,draft,file) }.isFailure)
        assertArrayEquals(original,file.readBytes())
        folder.deleteRecursively()
    }

    @Test fun TC_PDF_02_demoInspectionAndCertificate() {
        val folder=File(app.cacheDir,uid())
        val sources=Sources(folder)
        val demo=sources.lease()
        assertEquals(4,demo.pages)
        assertEquals(listOf(4),demo.inspection.blankPages)
        assertFalse(demo.hasDigitalSignature)
        val signed=rotatedFixture()+"\n% /Sig /ByteRange [0 3 7 9]".encodeToByteArray()
        assertTrue(sources.importPdf(signed.inputStream(),"a.pdf").hasDigitalSignature)
        folder.deleteRecursively()
    }

    @Test fun TC_SHR_01_cardHidesNamesAndFieldsByDefault() {
        val doc=Draft("1","private.pdf",1,false,listOf(Field(1,"Jane")))
        val other=doc.copy(name="other.pdf",fields=listOf(Field(1,"Bruno")))
        val hidden=shareCard(app,listOf(doc))
        assertEquals(1080,hidden.width)
        assertEquals(1350,hidden.height)
        assertTrue(hidden.sameAs(shareCard(app,listOf(other))))
        assertFalse(hidden.sameAs(shareCard(app,listOf(doc),false)))
    }
}

// Explicit xref and /Rotate exercise real PDF rotation, not just landscape paper.
internal fun rotatedFixture(): ByteArray {
    val pdf=StringBuilder("%PDF-1.4\n")
    val objects=mutableListOf("<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R 4 0 R 5 0 R 6 0 R] /Count 4 >>")
    for (angle in listOf(0,90,180,270)) {
        val box=if(angle==0) "595 842" else "612 792"
        objects+="<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $box] /Rotate $angle /Resources << >> /Contents 7 0 R >>"
    }
    val stream="0.3 g 24 24 50 50 re f\n"
    objects+="<< /Length ${stream.length} >>\nstream\n${stream}endstream"
    val offsets=objects.mapIndexed { i,obj ->
        val at=pdf.length
        pdf.append("${i+1} 0 obj\n$obj\nendobj\n")
        at
    }
    val xref=pdf.length
    pdf.append("xref\n0 8\n0000000000 65535 f \n")
    offsets.forEach { pdf.append(it.toString().padStart(10,'0')+" 00000 n \n") }
    pdf.append("trailer\n<< /Size 8 /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n")
    return pdf.toString().encodeToByteArray()
}
