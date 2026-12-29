package com.qunsheng.seamroll

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class DeviceTests {
    @get:Rule val rule = createAndroidComposeRule<MainActivity>()
    private val studio get() = rule.activity.studio
    private fun node(tag: String) = rule.onNodeWithTag(tag)
    private fun tap(tag: String) { node(tag).performClick(); rule.waitForIdle() }
    private fun ready(tag: String) {
        rule.waitUntil(30000) { rule.onAllNodesWithTag(tag).fetchSemanticsNodes().isNotEmpty() }
    }
    @Before fun reset() {
        rule.waitUntil(30000) { !studio.busy }
        rule.runOnIdle { studio.language("en"); studio.demo("chat"); rule.activity.night=false }
        rule.waitUntil(30000) { !studio.busy }
        ready("frame0")
    }
    private fun shot(name: String) {
        rule.waitForIdle()
        Thread.sleep(600)
        val bitmap = InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot()
        val resolver = rule.activity.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME,"$name.png")
            put(MediaStore.Images.Media.MIME_TYPE,"image/png")
            put(MediaStore.Images.Media.RELATIVE_PATH,"Pictures/SeamRoll")
        }
        val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values)!!
        resolver.openOutputStream(uri)!!.use { assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG,100,it)) }
    }
    @Test fun stageAndLoupe() {
        shot("stage-light")
        rule.runOnIdle { rule.activity.night=true }
        shot("stage-dark")
        node("stage").performScrollToIndex(1)
        tap("seam0")
        node("overlap").assertTextEquals("180 px")
        tap("nudge1")
        node("overlap").assertTextEquals("181 px")
        tap("nudge-1")
        tap("nudge10")
        node("overlap").assertTextEquals("190 px")
        tap("nudge-10")
        shot("loupe")
        tap("done")
        tap("right")
        rule.waitUntil(30000) { !studio.busy }
        assertEquals("chat0",studio.roll.frames[1].id)
    }
    @Test fun settingsAndPaywall() {
        tap("settings")
        ready("language")
        node("manage").assertHasClickAction()
        node("terms").assertHasClickAction()
        node("privacy").assertHasClickAction()
        shot("settings")
        tap("unlock")
        ready("retry")
        rule.onNodeWithText("SeamRoll Pro Annual").assertExists()
        rule.onNodeWithText("24 hours",substring=true).assertExists()
        rule.onNodeWithText("Privacy Policy").assertHasClickAction()
        rule.onNodeWithText("Terms of Use").assertHasClickAction()
        rule.onNodeWithText("Subscribe").assertDoesNotExist()
        shot("paywall")
        tap("retry")
        ready("retry")
    }
    @Test fun languagesAndLargeText() {
        for (tag in listOf("zh-Hant","ja","de")) {
            tap("settings")
            ready("language")
            tap("language")
            node(tag).performScrollTo().performClick()
            ready("language")
            assertEquals(tag,studio.lang)
            tap("done")
            shot("stage-$tag")
        }
        rule.runOnIdle { rule.activity.scaleOverride=2f }
        shot("stage-de-2.0x-large")
        tap("settings")
        ready("language")
        shot("settings-de-2.0x-large")
    }
    @Test fun fourthExportRequiresSubscription() {
        rule.runOnIdle {
            val original = studio.roll
            val usage = studio.usage
            try {
                studio.usage = Usage(exports=3)
                studio.roll = Roll(listOf(Frame("user",720,1230)))
                studio.export(rule.activity,"png",false)
                assertEquals("paywall",studio.panel)
                assertFalse(studio.busy)
            } finally {
                studio.roll=original
                studio.usage=usage
            }
        }
        ready("retry")
    }
    @Test fun freeCard() {
        tap("card")
        ready("preview")
        node("obscure").assertIsOn()
        shot("share")
        tap("obscure")
        ready("preview")
        node("obscure").assertIsOff()
    }
}

@RunWith(AndroidJUnit4::class)
class DocumentTests {
    @Test fun thirtyFramePdf() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val file = Disk(context).output("pdf")
        val r = Roll((1..30).map { Frame(it.toString(),1080,2400) })
        val e = Exporter(r) { f ->
            Bitmap.createBitmap(f.width,f.height,Bitmap.Config.ARGB_8888).apply { eraseColor(Color.rgb(f.id.toInt(),135,64)) }
        }
        e.pdf(file)
        PdfRenderer(ParcelFileDescriptor.open(file,ParcelFileDescriptor.MODE_READ_ONLY)).use { pdf ->
            assertEquals(e.pageCount,pdf.pageCount)
            assertTrue(pdf.pageCount>30)
            for (i in listOf(0,pdf.pageCount/2,pdf.pageCount-1)) {
                pdf.openPage(i).use { page ->
                    val bitmap = Bitmap.createBitmap(page.width,page.height,Bitmap.Config.ARGB_8888)
                    page.render(bitmap,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    assertTrue(kotlin.math.abs(135-Color.green(bitmap.getPixel(50,1)))<=3)
                    bitmap.recycle()
                }
            }
        }
    }
}
