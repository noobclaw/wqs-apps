package com.qunsheng.formdock

import android.content.ContentValues
import android.content.res.Configuration
import android.graphics.Bitmap
import android.provider.MediaStore
import androidx.activity.compose.setContent
import androidx.compose.runtime.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.Density
import androidx.core.content.FileProvider
import androidx.room.Room
import com.qunsheng.formdock.export.PdfFlattener
import com.qunsheng.formdock.export.Sources
import java.io.File
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion=35)
class EditorialScreensTest {
    @get:Rule val compose=createAndroidComposeRule<MainActivity>()

    private fun capture(name:String) {
        compose.waitForIdle()
        val bitmap=compose.onRoot().captureToImage().asAndroidBitmap()
        val values=ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME,"$name.png")
            put(MediaStore.MediaColumns.MIME_TYPE,"image/png")
            put(MediaStore.MediaColumns.RELATIVE_PATH,"Pictures/FormDock")
        }
        val resolver=compose.activity.contentResolver
        val uri=checkNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
        checkNotNull(resolver.openOutputStream(uri)).use { check(bitmap.compress(Bitmap.CompressFormat.PNG,100,it)) }
    }

    @Test fun TC_IAP_01_failedExportDoesNotSpendAndThirdOpensPaywallBeforeCheckout() {
        val activity=compose.activity
        val app=activity.application
        val db=Room.inMemoryDatabaseBuilder(app,FormDatabase::class.java).build()
        val scratch=File(app.cacheDir,uid())
        val owner=ViewModelStore()
        val factory=object : ViewModelProvider.Factory {
            @Suppress("UNCHECKED_CAST")
            override fun <T: ViewModel> create(modelClass:Class<T>):T=Workspace(app,db,Sources(scratch)) as T
        }
        val workspace=compose.runOnUiThread {
            ViewModelProvider(owner,factory)[Workspace::class.java]
        }
        try {
            compose.waitUntil(30000) { !workspace.busy && workspace.docs.isNotEmpty() }
            val demo=workspace.draft
            compose.runOnUiThread {
                activity.tag="en"
                activity.setContent { activity.FormDockRoot(false,workspace) }
                workspace.export(demo.copy(hash="missing")) { fail("Delivered a missing source") }
            }
            compose.waitUntil(10000) { !workspace.busy }
            assertTrue(db.store().receipts().isEmpty())
            // Use a self-granted content URI to exercise the same streams as CreateDocument.
            for (number in listOf(1,1,2)) {
                val bytes=rotatedFixture()+"% contract $number\n".encodeToByteArray()
                val doc=workspace.sources.importPdf(bytes.inputStream(),"Contract $number.pdf")
                    .copy(fields=listOf(Field(1,"Contract $number")))
                val out=File(app.cacheDir,"share/${uid()}.pdf")
                out.parentFile?.mkdirs()
                val uri=FileProvider.getUriForFile(app,"${app.packageName}.files",out)
                compose.runOnIdle { workspace.export(doc,uri) { fail("Unexpected external delivery") } }
                compose.waitUntil(60000) { !workspace.busy && doc.hash in workspace.receipts }
                assertEquals(number,workspace.receipts.size)
                PdfFlattener.verify(out,doc)
                assertArrayEquals(bytes,workspace.sources.original(doc.hash).readBytes())
                out.delete()
            }
            compose.runOnIdle {
                assertEquals(2,workspace.receipts.size)
                workspace.open(demo)
            }
            compose.onNodeWithText("Check & Export").performClick()
            compose.onNodeWithText("2/2 free watermark-free PDFs used").assertIsDisplayed()
            capture("paywall")
            compose.onNodeWithText("Unlock FormDock forever").performScrollTo().assertIsDisplayed()
            compose.onNodeWithText("Restore purchases").performScrollTo().assertIsDisplayed()
            compose.onNodeWithText("Privacy Policy").performScrollTo().assertIsDisplayed()
            assertEquals(2,db.store().receipts().size)
        } finally {
            compose.runOnUiThread { owner.clear() }
            scratch.deleteRecursively()
        }
    }

    @Test fun TC_UI_01_TC_L10N_02_TC_SET_01_actualSettingsAndInspection() {
        val activity=compose.activity
        val vm=activity.vm
        var dark by mutableStateOf(false)
        var scale by mutableFloatStateOf(1f)
        compose.runOnUiThread {
            activity.tag="en"
            activity.setContent {
                val density=LocalDensity.current
                val config=Configuration(LocalConfiguration.current).apply { fontScale=scale }
                CompositionLocalProvider(LocalConfiguration provides config,
                    LocalDensity provides Density(density.density,scale)) { activity.FormDockRoot(dark) }
            }
        }
        compose.waitUntil(30000) { vm.docs.isNotEmpty() && !vm.busy }
        compose.onNodeWithContentDescription("Share").assertIsDisplayed()
        capture("dock-light")
        compose.runOnIdle { dark=true }
        capture("dock-dark")
        compose.runOnIdle { dark=false }
        compose.onNodeWithTag("page-4").performScrollTo().performClick()
        compose.onNodeWithTag("page-count").assertTextEquals("4/4")
        compose.waitUntil(20000) { compose.onAllNodesWithTag("canvas").fetchSemanticsNodes().isNotEmpty() }
        capture("canvas")
        compose.onNodeWithText("Check").performClick()
        compose.waitUntil(15000) { vm.draft.fields.any { it.page==4 && it.check } }
        val before = vm.draft.fields
        val mark = before.single { it.page == 4 && it.check }
        compose.runOnIdle { vm.selection = null }
        compose.onNodeWithTag("canvas").performTouchInput {
            val fit = minOf(center.x * 2 / 612f, center.y * 2 / 816f)
            val start = center + Offset((mark.x + mark.w/2 - .5f)*612*fit, (mark.y + mark.h/2 - .5f)*816*fit)
            swipe(start, start + Offset(120*fit, 80*fit), durationMillis = 600)
        }
        compose.waitUntil(15000) { vm.pendingEdits == 0 && vm.draft.fields != before }
        compose.runOnIdle { vm.undo() }
        compose.waitUntil(15000) { vm.pendingEdits == 0 && vm.draft.fields == before }
        compose.runOnIdle { assertTrue(vm.draft.inspection.ready); vm.undo() }
        compose.waitUntil(15000) { vm.draft.inspection.blankPages.contains(4) }
        compose.runOnIdle { vm.back() }
        compose.onNodeWithContentDescription("Settings").performClick()
        compose.onNodeWithText("Privacy Policy").assertIsDisplayed()
        capture("settings")
        var language="Language"
        for ((tag,label,privacy) in listOf(Triple("zh-Hant","語言","隱私權政策"),
            Triple("ja","言語","プライバシーポリシー"),Triple("de","Sprache","Datenschutz"))) {
            compose.onNodeWithText(language).performClick()
            compose.onNodeWithTag("locale-$tag").performScrollTo().performClick()
            compose.onNodeWithText(label).assertIsDisplayed()
            compose.onNodeWithText(privacy).assertIsDisplayed()
            capture("settings-$tag")
            compose.runOnIdle { vm.back() }
            capture("dock-$tag")
            if (tag!="de") compose.runOnIdle { vm.push(Screen.SETTINGS) }
            language=label
        }
        compose.runOnIdle { scale=2f }
        val top=compose.onNodeWithTag("import").assertIsDisplayed().fetchSemanticsNode().boundsInRoot
        val bottom=compose.onNodeWithTag("vault").assertIsDisplayed().fetchSemanticsNode().boundsInRoot
        assertTrue(top.bottom<=bottom.top)
        capture("dock-de-2.0x-large")
        compose.runOnIdle { vm.push(Screen.SETTINGS) }
        compose.onNodeWithText("Datenschutz").assertIsDisplayed()
        capture("settings-de-2.0x-large")
        compose.runOnIdle { vm.prefs.edit().putString("locale","en").apply() }
    }
}
