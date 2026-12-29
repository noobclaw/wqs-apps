package com.qunsheng.trackfolio

import android.content.ContentValues
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.provider.MediaStore
import androidx.activity.compose.setContent
import androidx.compose.runtime.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.Density
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion=35)
class DeviceTests {
    @get:Rule val compose=createAndroidComposeRule<MainActivity>()
    private val s get()=compose.activity.studio
    private fun tag(name: String)=compose.onNodeWithTag(name)
    private fun capture(name: String) {
        compose.waitForIdle()
        Thread.sleep(450)
        val bitmap=requireNotNull(InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot())
        val values=ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME,"$name.png")
            put(MediaStore.MediaColumns.MIME_TYPE,"image/png")
            put(MediaStore.MediaColumns.RELATIVE_PATH,"Pictures/TrackFolio")
        }
        val resolver=compose.activity.contentResolver
        val uri=requireNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
        requireNotNull(resolver.openOutputStream(uri)).use { check(bitmap.compress(Bitmap.CompressFormat.PNG,100,it)) }
    }
    @Before fun waitForTracks() {
        compose.waitUntil(30000) { !s.busy && s.stats!=null }
        compose.runOnIdle { s.configure("en",false); s.tab=0; s.detent=1; s.page=null }
    }
    @Test fun TC_L10N_01() {
        val activity=compose.activity
        val model=s
        var dark by mutableStateOf(false)
        var scale by mutableFloatStateOf(1f)
        compose.runOnUiThread {
            activity.setContent {
                val density=LocalDensity.current
                val config=Configuration(LocalConfiguration.current).apply { fontScale=scale }
                CompositionLocalProvider(LocalConfiguration provides config,LocalDensity provides Density(density.density,scale)) {
                    Root(model,activity,dark)
                }
            }
        }
        capture("en-light")
        compose.runOnIdle { dark=true }
        capture("en-dark")
        compose.runOnIdle { dark=false }
        tag("tab2").performClick()
        capture("editor")
        compose.runOnIdle { model.detent=1; model.tab=0 }
        tag("card").performClick()
        compose.waitUntil(20000) { compose.onAllNodesWithTag("preview").fetchSemanticsNodes().isNotEmpty() }
        tag("hide").assertIsOn()
        capture("share")
        tag("hide").performClick().assertIsOff()
        tag("done").performClick()
        tag("settings").performClick()
        capture("settings")
        listOf("privacy","terms","manageSubscription").forEach { tag(it).assertHasClickAction() }
        tag("unlock").performScrollTo().performClick()
        compose.waitUntil(30000) { !model.store.loading }
        tag("annualTitle").assertExists()
        tag("renewal").assertExists()
        listOf("privacy","terms").forEach { tag(it).assertHasClickAction() }
        capture("paywall")
        compose.waitUntil(30000) { !model.store.loading }
        if (model.store.displayPrice==null) tag("retry").assertExists().performClick()
        compose.runOnIdle { model.page=null }
        for (lang in listOf("zh-Hant","ja","de")) {
            tag("settings").performClick()
            tag("language").performClick()
            compose.onNodeWithText(languageNames[languages.indexOf(lang)]).performClick()
            compose.runOnIdle { assertEquals(lang,model.language) }
            tag("done").performClick()
            capture(lang)
        }
        compose.runOnIdle { scale=2f }
        capture("de-2.0x-large")
        tag("settings").performClick()
        capture("settings-de-2.0x-large")
    }
    @Test fun TC_UNT_01() {
        tag("settings").performClick()
        tag("units").performClick()
        tag("done").performClick()
        compose.onAllNodesWithText("9.1 mi",substring=true).onFirst().assertExists()
        tag("chart").performTouchInput { swipeLeft() }
        compose.runOnIdle { assertTrue(s.index<150) }
    }
    @Test fun TC_SHR_01() {
        val a=requireNotNull(s.stats)
        val context=compose.activity
        val hidden=BitmapFactory.decodeFile(renderCard(context,a,Units(false)).path)
        val shown=BitmapFactory.decodeFile(renderCard(context,a,Units(false),false).path)
        assertEquals(1080,hidden.width)
        assertEquals(1350,hidden.height)
        assertFalse(hidden.sameAs(shown))
        val imperial=BitmapFactory.decodeFile(renderCard(context,a,Units(true)).path)
        assertFalse(hidden.sameAs(imperial))
    }
    @Test fun restoreFromEmptyLibrary() {
        val model=s
        compose.runOnIdle { model.items=emptyList(); model.stats=null }
        tag("restoreZip").assertIsDisplayed()
    }
    @Test fun TC_IAP_01() {
        val model=s
        compose.runOnIdle {
            assertTrue(model.items.all { it.isSample })
            model.limits=model.limits.copy(used=2)
            val t=model.items.first().copy(isSample=false)
            model.items=listOf(t)
            model.export("gpx")
            assertEquals(Page.Pro,model.page)
        }
    }
}
