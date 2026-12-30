package com.qunsheng.rechecklog

import android.graphics.*
import org.apache.pdfbox.pdmodel.*
import org.apache.pdfbox.pdmodel.common.PDRectangle
import org.apache.pdfbox.pdmodel.font.PDType1Font
import org.apache.pdfbox.pdmodel.graphics.image.PDImageXObject
import org.apache.pdfbox.pdmodel.graphics.state.RenderingMode
import org.apache.pdfbox.text.PDFTextStripper
import org.junit.*
import org.junit.Assert.*
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.*
import java.security.MessageDigest
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.math.abs

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class MediaTest {
    @get:Rule val folder = TemporaryFolder()
    private val store by lazy { Store(folder.newFolder()) }
    private val context get() = RuntimeEnvironment.getApplication()
    private val reports get() = Reports(context, store)
    private val base = Job("Unit 4B", "Sensitive Client", "Secret Street")

    @Test fun localizedSampleUsesCanonicalFieldsWhenEditingAndRechecking() {
        val item = Issue(7, "Misaligned outlet", "Kitchen", "Electrical", listOf(Visit(1)))
        val state = Ledger(listOf(base.copy(sample = true, issues = listOf(item))))
        val config = android.content.res.Configuration(context.resources.configuration)
        config.setLocale(java.util.Locale.GERMAN)
        val displayed = state.forDisplay(context.createConfigurationContext(config)).job.issues.single()
        assertEquals("Küche", displayed.room)
        val edited = state.begin(displayed.number).save(false)
        assertEquals(item, edited.job.issues.single())
        val checked = edited.verify(displayed.number, false)
        store.persist(checked)
        assertEquals(item.room, store.read().job.issues.single().room)
        assertEquals(item.title, store.read().job.issues.single().title)
    }

    @Test fun futureJournalAndArchiveFieldsAreIgnored() {
        val journal = File(store.root, "journal.json")
        val state = Ledger(listOf(base))
        store.persist(state)
        journal.writeText(journal.readText().replaceFirst("{", """{"future":true,"""))
        assertEquals(state, store.read())
        val bytes = ByteArrayOutputStream()
        ZipOutputStream(bytes).use {
            it.putNextEntry(ZipEntry("job.json"))
            it.write("""{"name":"Site","future":{"version":2}}""".toByteArray())
        }
        assertEquals("Site", store.restore(bytes.toByteArray().inputStream()).name)
    }

    private fun hash(file: File) = MessageDigest.getInstance("SHA-256").digest(file.readBytes()).toList()
    private fun jpeg(w: Int, h: Int, color: Int = Color.MAGENTA): ByteArray {
        val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(color)
        val out = ByteArrayOutputStream()
        check(bitmap.compress(Bitmap.CompressFormat.JPEG, 92, out))
        bitmap.recycle()
        return out.toByteArray()
    }

    private fun fixture(): Job {
        val items = listOf("Electrical", "Plumbing", "Drywall", "Paint").mapIndexed { i, trade ->
            val photos = listOf(960 to 540, 540 to 960).map { (w, h) ->
                Photo().also { store.importPhoto(base, it, jpeg(w, h).inputStream()) }
            }
            val visit = Visit(1, note = "检査 Küche 日本語 · baño ".repeat(24), photos = photos)
            Issue(i + 1, "Fixture $i", "Bath", trade, listOf(visit))
        }
        return base.copy(issues = items)
    }

    @Test fun tcCap01DraftSurvivesRecreation() {
        val photo = Photo()
        val draft = Draft(1, "Kitchen", "Electrical", "Faceplate", pending = photo)
        store.persist(Ledger(listOf(base), draft = draft))
        store.capture(photo).writeBytes(jpeg(900, 500))
        val stray = store.file(base, Photo()).apply { parentFile!!.mkdirs(); writeText("incomplete") }
        val restarted = Store(store.root)
        assertEquals(draft, restarted.open(context).draft)
        assertFalse(stray.exists())
        assertTrue(restarted.capture(photo).exists())
    }

    @Test fun tcCap03And04FiveDistinctPhotosVectorOnly() {
        val photos = List(5) { i ->
            val p = Photo()
            val bytes = if (i % 2 == 0) jpeg(720, 360, Color.rgb(i * 40, 20, 20))
                else jpeg(360, 720, Color.rgb(i * 40, 40, 20))
            store.importPhoto(base, p, bytes.inputStream())
            p
        }
        val before = photos.map { hash(store.file(base, it)) }
        assertEquals(5, before.distinct().size)
        val marks = Tool.entries.map { Mark(it, .4f, .6f) }
        val draft = Draft(1, "Bath", "Paint", "Wall", photos = photos.map { it.copy(marks = marks) })
        store.persist(Ledger(listOf(base), draft = draft).save(false))
        val restored = Store(store.root).open(context).job
        assertEquals(5, restored.photos.map { it.id }.distinct().size)
        assertEquals(marks, restored.photos.first().marks)
        reports.draw(restored, Paper.A4, null) { Canvas(Bitmap.createBitmap(595, 842, Bitmap.Config.ARGB_8888)) }
        assertEquals(before, restored.photos.map { hash(store.file(base, it)) })
        assertThrows(IllegalArgumentException::class.java) { draft.copy(photos = List(8) { Photo() }).attach(Photo()) }
    }

    @Test fun tcMem01Stress200Issues600Photos() {
        val bytes = jpeg(1600, 900)
        val items = List(200) { i ->
            val photos = List(3) { Photo().also { p -> atomic(store.file(base, p)) { it.write(bytes) } } }
            Issue(i + 1, "Outlet", "Kitchen", "Electrical", listOf(Visit(1, photos = photos)))
        }
        store.persist(Ledger(listOf(base.copy(issues = items))))
        val fresh = Store(store.root)
        val job = fresh.open(context).job
        assertEquals(200, job.issues.size)
        assertEquals(600, job.photos.size)
        job.photos.forEach { photo ->
            val bitmap = fresh.thumb(job, photo)
            assertTrue(maxOf(bitmap.width, bitmap.height) in 1..400)
            assertTrue(fresh.cacheBytes <= 12 * 1024 * 1024)
        }
    }

    // Robolectric lacks the framework PDF JNI. Preserve the native raster and
    // index the labels actually drawn by Reports, independently of the expected job.
    private data class Label(val text: String, val x: Float, val y: Float, val size: Float)

    private class PageCanvas(val image: Bitmap) : Canvas(image) {
        val labels = mutableListOf<Label>()

        @Suppress("DEPRECATION") // This test owns the software canvas and its transform.
        override fun drawText(text: String, x: Float, y: Float, paint: Paint) {
            super.drawText(text, x, y, paint)
            // The fixture's headings are ASCII. Multilingual notes stay in the raster.
            if (text.isBlank() || text.any { it !in ' '..'~' }) return
            val transform = android.graphics.Matrix()
            getMatrix(transform)
            val point = floatArrayOf(x, y)
            transform.mapPoints(point)
            labels += Label(text, point[0], image.height - point[1], transform.mapRadius(paint.textSize))
        }
    }

    private fun export(job: Job, paper: Paper, target: File, scope: Scope? = null) {
        val pages = mutableListOf<PageCanvas>()
        reports.draw(job, paper, scope) {
            val image = Bitmap.createBitmap(paper.w, paper.h, Bitmap.Config.ARGB_8888)
            image.eraseColor(Color.WHITE)
            PageCanvas(image).also { pages.add(it) }
        }
        PDDocument().use { pdf ->
            pages.forEach { canvas ->
                val page = PDPage(PDRectangle(paper.w.toFloat(), paper.h.toFloat()))
                pdf.addPage(page)
                assertNotEquals(Color.WHITE, canvas.image.getPixel(34, 32))
                val bytes = ByteArrayOutputStream()
                check(canvas.image.compress(Bitmap.CompressFormat.PNG, 100, bytes))
                val x = PDImageXObject.createFromByteArray(pdf, bytes.toByteArray(), "page")
                PDPageContentStream(pdf, page).use { stream ->
                    stream.drawImage(x, 0f, 0f)
                    // The labels are already visible in the raster. Avoid painting twice.
                    for (label in canvas.labels) {
                        stream.beginText()
                        stream.setRenderingMode(RenderingMode.NEITHER)
                        stream.setFont(PDType1Font.HELVETICA, label.size)
                        stream.newLineAtOffset(label.x, label.y)
                        stream.showText(label.text)
                        stream.endText()
                    }
                }
            }
            val serialized = ByteArrayOutputStream()
            pdf.save(serialized)
            atomic(target) { it.write(serialized.toByteArray()) }
        }
    }

    @Test fun tcMem02InterruptedPdfAndRetry() {
        val file = File(store.root, "last.pdf")
        export(base, Paper.A4, file)
        val original = hash(file)
        assertThrows(IOException::class.java) {
            atomic(file) { it.write(byteArrayOf(1, 2)); throw IOException("full") }
        }
        assertEquals(original, hash(file))
        PDDocument.load(file).use { assertEquals(1, it.numberOfPages) }
        export(base, Paper.LETTER, file)
        assertNotEquals(original, hash(file))
        assertTrue(store.root.listFiles()!!.none { it.extension == "tmp" })
    }

    @Test fun tcRec03AndPdf01AspectFit() {
        for ((w, h) in listOf(1600 to 900, 900 to 1600, 100 to 100)) {
            val box = aspectFit(w, h, RectF(12f, 10f, 315f, 233f))
            assertTrue(abs(box.width() / box.height() / (w.toFloat() / h) - 1) <= .02f)
            assertTrue(box.width() <= 303.01f && box.height() <= 223.01f)
        }
    }

    @Test fun tcPdf01PairVisitPhotosByIndexAndRetainEveryImage() {
        val first = List(3) { Photo() }
        val second = List(2) { Photo() }
        val last = List(2) { Photo() }
        val rows = photoRows(listOf(Visit(1, photos = first), Visit(2, status = Status.REOPENED),
            Visit(3, photos = second), Visit(4, photos = last)))
        assertEquals(listOf(
            listOf(first[0], second[0]), listOf(first[1], second[1]),
            listOf(first[2]), last
        ), rows.map { row -> row.map { it.photo } })
        assertEquals(listOf(1, 3, 1, 3, 1, 4, 4), rows.flatten().map { it.visit })
        val config = android.content.res.Configuration(context.resources.configuration)
        config.setLocale(java.util.Locale.US)
        val english = Reports(context.createConfigurationContext(config), store)
        assertEquals("Dec 18 · 14:08 UTC", english.caption("2026-12-18T14:08:23Z"))
    }

    @Test fun tcPdf01And03BothPapersFreeFullReport() {
        val job = fixture().copy(archived = true)
        for ((paper, w, h) in listOf(Triple(Paper.LETTER, 612, 792), Triple(Paper.A4, 595, 842))) {
            val file = File(store.root, "closeout.pdf")
            export(job, paper, file)
            PDDocument.load(file).use { pdf ->
                assertTrue(pdf.numberOfPages >= 2)
                for (page in pdf.pages) {
                    assertEquals(w.toFloat(), page.mediaBox.width, 0f)
                    assertEquals(h.toFloat(), page.mediaBox.height, 0f)
                    assertTrue(page.contents.use { it.read() != -1 })
                    val resources = requireNotNull(page.resources)
                    assertTrue(resources.getXObjectNames().any { resources.getXObject(it) is PDImageXObject })
                }
                val text = PDFTextStripper().getText(pdf).replace(Regex("\\s+"), " ")
                assertTrue(text.contains(job.name))
                for (issue in job.issues) {
                    assertTrue("Missing ${issue.tag}", text.contains(issue.tag))
                    assertTrue("Missing ${issue.title}", text.contains(issue.title))
                }
                assertFalse(text.contains("WATERMARK", ignoreCase = true))
                assertFalse(text.contains("SAMPLE", ignoreCase = true))
            }
        }
    }

    @Test fun tcShr01DefaultMask() {
        val hidden = reports.card(base)
        assertEquals(1080, hidden.width)
        assertEquals(1350, hidden.height)
        assertTrue(hidden.sameAs(reports.card(base.copy(client = "Other", address = "Another"))))
        assertFalse(hidden.sameAs(reports.card(base, false)))
    }

    @Test fun tcBak01ZipRoundTripAndTraversal() {
        val job = fixture().basic(1, Status.VERIFIED)
        val archive = ByteArrayOutputStream()
        store.backup(job, archive)
        val other = Store(folder.newFolder())
        val restored = other.restore(archive.toByteArray().inputStream())
        other.persist(Ledger(listOf(restored)))
        assertEquals(job.issues, other.open(context).job.issues)
        for (p in job.photos) assertEquals(hash(store.file(job, p)), hash(other.file(restored, p)))
        val bad = ByteArrayOutputStream()
        ZipOutputStream(bad).use { it.putNextEntry(ZipEntry("../escape")) }
        assertThrows(IllegalArgumentException::class.java) { other.restore(bad.toByteArray().inputStream()) }
        assertFalse(File(other.root, "escape").exists())
    }
}
