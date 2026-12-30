package com.qunsheng.rechecklog

import android.graphics.Color
import android.graphics.Bitmap
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.abs
import android.os.ParcelFileDescriptor
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class DeviceTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()
    private val device get() = InstrumentationRegistry.getInstrumentation().uiAutomation
    private val vm get() = compose.activity.vm

    private fun ready() {
        shell("settings put global hide_error_dialogs 1")
        shell("am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS")
        val model = compose.activity.vm
        compose.waitUntil(30000) { model.ledger != null }
        compose.runOnIdle { model.home(); model.tab = 0; model.forceDark = false }
        language("en")
    }
    private fun language(tag: String) {
        val model = vm
        compose.runOnIdle { model.change { it.copy(language = tag) } }
        compose.waitUntil(10000) { model.ledger?.language == tag }
        compose.waitForIdle()
    }
    private fun shell(command: String) {
        ParcelFileDescriptor.AutoCloseInputStream(device.executeShellCommand(command)).use { it.readBytes() }
    }
    private fun capture(name: String) {
        compose.waitForIdle()
        Thread.sleep(650)
        val bmp = device.takeScreenshot() ?: compose.onRoot().captureToImage().asAndroidBitmap()
        assertTrue("$name: ${bmp.width}×${bmp.height}", bmp.width >= 300 && bmp.height >= 500)
        val bytes = ByteArrayOutputStream().use { out ->
            assertTrue("$name: PNG compression failed", bmp.compress(Bitmap.CompressFormat.PNG, 100, out))
            out.toByteArray()
        }
        assertTrue("$name: invalid PNG (${bytes.size} bytes)", bytes.size > 10000 && bytes[1].toInt() == 80)

        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val directory = requireNotNull(context.getExternalFilesDir("screenshots"))
        val file = File(directory, "$name.png")
        file.writeBytes(bytes)
        assertEquals(bytes.size.toLong(), file.length())
        // Preserve a public copy even if the test runner uninstalls the app before adb pull.
        val folder = "/sdcard/Pictures/RecheckLog"
        // UiAutomation executes an argument list, so run mkdir and cp separately.
        shell("mkdir -p $folder")
        shell("cp ${file.absolutePath} $folder/$name.png")
    }

    private fun assertAboveFold(viewport: String, vararg tags: String) {
        val frame = compose.onNodeWithTag(viewport, useUnmergedTree = true).fetchSemanticsNode().boundsInRoot
        for (tag in tags) {
            val node = compose.onNodeWithTag(tag, useUnmergedTree = true).assertIsDisplayed().fetchSemanticsNode()
            val top = node.positionInRoot.y
            val bottom = top + node.size.height
            assertTrue("$tag at $top..$bottom exceeds $frame", top >= frame.top - 1f && bottom <= frame.bottom + 1f)
        }
    }

    private fun assertSingleLine(tag: String) {
        val layouts = mutableListOf<TextLayoutResult>()
        compose.onNodeWithTag(tag, useUnmergedTree = true).assertIsDisplayed()
            .performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
        val layout = layouts.single()
        val ellipsized = layout.isLineEllipsized(0)
        val details = "$tag: widthOverflow=${layout.didOverflowWidth} heightOverflow=${layout.didOverflowHeight} " +
            "ellipsized=$ellipsized size=${layout.size} constraints=${layout.layoutInput.constraints} " +
            "text='${layout.layoutInput.text}'"
        assertEquals(details, 1, layout.lineCount)
        assertFalse(details, layout.hasVisualOverflow || ellipsized)
    }

    @Test fun blueprintScreensAndLanguages() {
        ready()
        val model = vm
        compose.onNodeWithText("Oakridge Unit 4B").assertIsDisplayed()
        capture("walk-light")
        compose.runOnIdle { model.forceDark = true }
        capture("walk-dark")
        compose.runOnIdle { model.forceDark = false }
        compose.onNodeWithTag("tab1").performClick()
        compose.onNodeWithTag("curtain").assertIsDisplayed()
        capture("recheck")
        compose.onNodeWithTag("curtain").performTouchInput { swipeLeft() }
        compose.onNodeWithTag("compare1").performClick()
        compose.onNodeWithTag("curtain").assertDoesNotExist()
        compose.onNodeWithTag("compare0").performClick()
        compose.onNodeWithTag("tab2").performClick()
        compose.waitUntil(45000) { compose.onAllNodesWithTag("pdf").fetchSemanticsNodes().isNotEmpty() }
        assertAboveFold("handover-viewport", "share-pdf", "progress-card")
        capture("handover")
        compose.onNodeWithTag("tab0").performClick()
        compose.onNodeWithContentDescription("Settings").performClick()
        compose.onNodeWithText("Language").assertIsDisplayed()
        assertSingleLine("plan-subtitle")
        capture("settings")
        compose.onNodeWithText("RecheckLog Pro").performClick()
        compose.onNodeWithText("Compare plans").assertIsDisplayed()
        assertAboveFold("paywall-viewport", "renewal", "restore", "manage", "privacy", "terms")
        capture("paywall")
        compose.onNodeWithContentDescription("Close").performClick()
        compose.onNodeWithContentDescription("Back").performClick()
        compose.onNodeWithContentDescription("Progress Share Card").performClick()
        compose.onNodeWithText("Hide client & address").assertExists()
        compose.waitUntil(10000) { compose.onAllNodesWithTag("share-preview").fetchSemanticsNodes().isNotEmpty() }
        capture("sharecard")
        compose.onNodeWithContentDescription("Back").performClick()
        for (code in listOf("zh-Hant", "ja", "de")) {
            compose.onNodeWithContentDescription("Settings").performClick()
            compose.onNodeWithText("Language").performClick()
            compose.onNodeWithTag(code).performScrollTo().performClick()
            compose.waitUntil(10000) { model.ledger?.language == code }
            compose.runOnIdle { model.pop() }
            compose.onNodeWithText(when (code) { "ja" -> "巡回"; "de" -> "Rundgang"; else -> "巡檢" }).assertIsDisplayed()
            assertSingleLine("log-label")
            capture("walk-$code")
            language("en")
        }
    }

    @Test fun editorFlushesLatestTextAndAcceptsOnlyOneVerification() {
        ready()
        val model = vm
        val initial = requireNotNull(model.ledger)
        val job = Job("Test", rooms = listOf("Room"), trades = listOf("Trade"))
        try {
            compose.runOnIdle {
                model.change({ model.go(Screen.EDIT) }) { it.add(job, true).begin() }
            }
            compose.waitUntil(10000) { model.screen == Screen.EDIT }
            compose.onNodeWithText("Save").assertIsNotEnabled()
            compose.onNodeWithText("Defect title").performTextInput("Outlet")
            compose.onNodeWithText("Save").assertIsEnabled()
            compose.runOnIdle {
                repeat(20) { n -> model.draftText { it.copy(note = "Visit $n") } }
                model.flush()
            }
            compose.waitUntil(10000) { model.store.read().draft?.note == "Visit 19" }
            compose.runOnIdle {
                model.draftText { it.copy(note = "Before save") }
                model.save(Status.OPEN)
                model.save(Status.OPEN)
            }
            compose.waitUntil(10000) { !model.saving && model.screen == Screen.HOME }
            compose.runOnIdle {
                model.verify(1)
                model.verify(1)
            }
            compose.waitUntil(10000) { !model.saving }
            val visits = model.store.read().job.issues.single().visits
            assertEquals("Before save", visits.first().note)
            assertEquals(listOf(Status.OPEN, Status.VERIFIED), visits.map { it.status })
            assertEquals(0, model.error)
        } finally {
            compose.waitUntil(10000) { !model.saving }
            compose.runOnIdle { model.change({ model.home() }) { initial } }
            compose.waitUntil(10000) { model.ledger == initial }
        }
    }

    @Test fun nativePdfAndFileProvider() {
        ready()
        val host = compose.activity
        val store = host.vm.store
        val job = host.vm.ledger!!.job
        val reports = Reports(host, store)
        for (paper in Paper.entries) {
            val file = reports.pdf(job.copy(archived = true), paper)
            val page = render(file, 0)
            assertTrue(page.count > 1)
            assertEquals(paper.w * 2, page.image.width)
            assertEquals(paper.h * 2, page.image.height)
            assertNotEquals(Color.WHITE, page.image.getPixel(68, 64))
            val uri = host.uriFor(file)
            assertEquals("content", uri.scheme)
            requireNotNull(host.contentResolver.openInputStream(uri)).use {
                val header = ByteArray(4)
                assertEquals(4, it.read(header))
                assertEquals("%PDF", String(header))
            }
            val delta = reports.pdf(job, paper, Scope("Electrical", 1))
            assertTrue(render(delta, 0).count < page.count)
            assertTrue(file.exists())
        }
    }

    @Test fun tcPdf01NativeMixedEvidenceKeepsRatiosAndOriginals() {
        ready()
        val host = compose.activity
        val store = Store(File(host.cacheDir, uid()))
        try {
            val base = Job("Inspection")
            val photos = listOf(960 to 540, 540 to 960).map { (w, h) ->
                val image = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                image.eraseColor(Color.MAGENTA)
                Photo().also { photo ->
                    atomic(store.file(base, photo)) { check(image.compress(Bitmap.CompressFormat.JPEG, 100, it)) }
                    image.recycle()
                }
            }
            val items = listOf("Electrical", "Paint", "Drywall", "Plumbing").mapIndexed { i, trade ->
                val visit = Visit(1, note = "Kitchen 浴室 Küche ".repeat(25),
                    photos = if (i == 0) listOf(photos.first()) else emptyList())
                val visits = if (i == 0) listOf(visit, Visit(2, photos = listOf(photos.last()))) else listOf(visit)
                Issue(i + 1, "Fixture", "Room", trade, visits)
            }
            val job = base.copy(round = 2, issues = items)
            val hashes = photos.map { store.file(job, it).readBytes().contentHashCode() }
            for (paper in Paper.entries) {
                val file = Reports(host, store).pdf(job, paper)
                val image = render(file, 0).image
                val pixels = IntArray(image.width * image.height)
                image.getPixels(pixels, 0, image.width, 0, 0, image.width, image.height)
                val centers = mutableListOf<Float>()
                for ((i, expected) in listOf(16.0 / 9, 9.0 / 16).withIndex()) {
                    var left = image.width
                    var top = image.height
                    var right = -1
                    var bottom = -1
                    for (y in 0 until image.height) {
                        for (x in i * image.width / 2 until (i + 1) * image.width / 2) {
                            val pixel = pixels[y * image.width + x]
                            if (Color.red(pixel) > 200 && Color.green(pixel) < 60 && Color.blue(pixel) > 200) {
                                left = minOf(left, x)
                                top = minOf(top, y)
                                right = maxOf(right, x)
                                bottom = maxOf(bottom, y)
                            }
                        }
                    }
                    assertTrue(right > left && bottom > top)
                    centers.add((top + bottom) / 2f)
                    val actual = (right - left + 1).toDouble() / (bottom - top + 1)
                    assertTrue("Rendered aspect ratio $actual, expected $expected", abs(actual / expected - 1) <= .02)
                }
                assertEquals("Visit photos must share a row", centers[0], centers[1], 2f)
                image.recycle()
            }
            assertEquals(hashes, photos.map { store.file(job, it).readBytes().contentHashCode() })
        } finally {
            store.root.deleteRecursively()
        }
    }
}
