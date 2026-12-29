package com.qunsheng.tilegrid

import android.content.ContentValues
import android.graphics.Bitmap
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import org.junit.Assert.*
import org.junit.Before
import org.junit.Rule
import org.junit.Test

class PlannerTest {
    @get:Rule val ui=createAndroidComposeRule<MainActivity>()
    private val s get()=ui.activity.studio
    @Before fun reset() {
        ui.runOnIdle {
            s.save(Binder()); s.tab=0; s.panel=""
            ui.activity.testDark=false
            ui.activity.testScale=null
        }
        ready()
    }
    private fun ready() { ui.waitUntil(10000) { s.plan?.room==s.r } }
    private fun tap(tag:String) { ui.onNodeWithTag(tag).performScrollTo().performClick() }
    private fun shot(name:String) {
        ready(); ui.waitForIdle(); Thread.sleep(400)
        val bitmap=InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot()
        val resolver=ui.activity.contentResolver
        val table=MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val uri=resolver.insert(table,ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME,"$name.png")
            put(MediaStore.Images.Media.RELATIVE_PATH,"Pictures/TileGrid")
            put(MediaStore.Images.Media.MIME_TYPE,"image/png")
        })!!
        resolver.openOutputStream(uri)!!.use { assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG,100,it)) }
        bitmap.recycle()
    }
    @Test fun screens() {
        shot("layout-light")
        ui.runOnIdle { ui.activity.testDark=true }; shot("layout-dark")
        ui.runOnIdle { ui.activity.testDark=false }
        ui.onNodeWithTag("materials").performClick(); shot("materials")
        tap("pdf")
        ui.waitUntil(15000) { !s.store.loading }
        ui.onNodeWithTag("retry").assertExists()
        ui.onNodeWithText("TileGrid Pro Annual").assertExists()
        ui.onNodeWithText(s.words("renewal")).assertExists()
        for(key in listOf("privacy","terms")) ui.onNodeWithTag(key).assertHasClickAction()
        shot("paywall")
        ui.onNodeWithTag("close").performClick()
        ui.onNodeWithTag("projects").performClick(); shot("projects")
        ui.onNodeWithTag("layout").performClick()
        tap("share"); shot("share")
        ui.onNodeWithTag("hide").assertIsOn().performClick().assertIsOff()
        ui.runOnIdle { s.panel="" }
        tap("settings"); shot("settings")
        for(key in listOf("privacy","terms","manage")) ui.onNodeWithTag(key).assertHasClickAction()
        for(lang in listOf("zh-Hant","ja","de")) {
            tap("language"); tap(lang)
            ui.runOnIdle { assertEquals(lang,s.book.lang); s.panel="" }
            shot("layout-$lang")
            tap("settings")
        }
        ui.runOnIdle { ui.activity.testScale=2f }
        shot("settings-de-2.0x-large")
        ui.runOnIdle { s.panel="" }
        shot("layout-de-2.0x-large")
    }
    @Test fun fastOriginSwipe() {
        // The sample lock is within a few pixels of center. Each move exceeds the hit radius.
        ui.onNodeWithTag("board").performTouchInput {
            down(center)
            moveBy(Offset(width*0.15f,0f))
            moveBy(Offset(width*0.15f,0f))
            up()
        }
        ui.runOnIdle { assertTrue(s.r.x>demos.first().x+s.r.w*0.25) }
        ready()
    }
    @Test fun lockedNudge() {
        tap("right")
        ui.runOnIdle { assertEquals(0.5,s.r.x,0.000001) }
        ready()
        tap("dimensions")
        ui.onNodeWithText("Dimensions").assertExists()
    }
    @Test fun quota() {
        ui.onNodeWithTag("projects").performClick(); tap("add")
        ui.onNodeWithTag("projects").performClick(); tap("add")
        ui.onNodeWithTag("close").assertExists()
    }
    @Test fun vectorAndPrivacy() {
        val p=Geometry.compute(demos.first())
        val t=Words(ui.activity,"en")
        val file=File(ui.activity.cacheDir,"test.pdf")
        file.outputStream().use { Drawing.pdf(p,t,0,it) }
        assertEquals("%PDF",file.readBytes().take(4).toByteArray().decodeToString())
        PdfRenderer(ParcelFileDescriptor.open(file,ParcelFileDescriptor.MODE_READ_ONLY)).use { pdf ->
            assertEquals(3,pdf.pageCount)
            if(android.os.Build.VERSION.SDK_INT>=35) {
                pdf.openPage(2).use { page -> assertTrue(page.textContents.any { it.text.contains("C-52") }) }
            }
        }
        val hidden=Drawing.card(p,t,0)
        assertEquals(1080,hidden.width); assertEquals(1350,hidden.height)
        assertFalse(hidden.sameAs(Drawing.card(p,t,0,false)))
        assertTrue(hidden.sameAs(Drawing.card(Geometry.compute(p.room.copy(name="Private",isSample=false)),t,0)))
    }
}
