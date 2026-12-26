package com.qunsheng.turnindex

import android.content.ContentValues
import android.content.res.Configuration
import android.graphics.*
import android.provider.MediaStore
import androidx.activity.compose.setContent
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.*
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.Density
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith
import java.io.File
import java.security.MessageDigest
import java.util.zip.ZipFile

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion=35)
class Screens {
    @get:org.junit.Rule val compose = createAndroidComposeRule<MainActivity>()

    private fun capture(name: String) {
        compose.waitForIdle()
        val bitmap = compose.onRoot().captureToImage().asAndroidBitmap()
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME,"$name.png")
            put(MediaStore.MediaColumns.MIME_TYPE,"image/png")
            put(MediaStore.MediaColumns.RELATIVE_PATH,"Pictures/TurnIndex")
        }
        val resolver = compose.activity.contentResolver
        val uri = requireNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
        requireNotNull(resolver.openOutputStream(uri)).use { check(bitmap.compress(Bitmap.CompressFormat.PNG,100,it)) }
    }
    @Test fun TC_L10N_01_SHR_01_IAP_01() {
        val activity = compose.activity
        val m = activity.vm
        var dark by mutableStateOf(false)
        var scale by mutableFloatStateOf(1f)
        val initial=m.state
        compose.runOnUiThread {
            m.update(initial.copy(language="en"))
            activity.setContent {
                val density=LocalDensity.current
                val config=Configuration(LocalConfiguration.current).apply { fontScale=scale }
                CompositionLocalProvider(LocalConfiguration provides config,LocalDensity provides Density(density.density,scale)) {
                    activity.Root(dark)
                }
            }
        }
        compose.onNodeWithContentDescription("Share").assertIsDisplayed()
        capture("workbench-light")
        compose.runOnIdle { dark=true }
        capture("workbench-dark")
        compose.runOnIdle { dark=false }
        compose.onNodeWithText("Speakers & Glossary").performClick()
        compose.onNodeWithText("Speakers & Glossary").assertIsDisplayed()
        capture("speakers")
        compose.runOnIdle { m.back() }
        compose.onNodeWithText("Export Transcript").performClick()
        compose.onNodeWithText("DOCX").assertIsDisplayed()
        capture("export")
        compose.runOnIdle { m.back() }
        compose.onNodeWithContentDescription("Share").performClick()
        compose.onNodeWithText("Anonymize speakers & filenames").assertIsDisplayed()
        capture("share")
        compose.runOnIdle { m.back() }
        compose.onNodeWithContentDescription("Settings").performClick()
        compose.onNodeWithText("Language").assertIsDisplayed()
        compose.onNodeWithText("Privacy Policy").assertIsDisplayed()
        capture("settings")
        compose.onNodeWithText("TurnIndex Pro").performClick()
        compose.onNodeWithText("Unlock TurnIndex Forever").assertIsDisplayed()
        capture("paywall")
        for(tag in listOf("zh-Hant","ja","de")) {
            compose.runOnIdle { m.page=Page.HOME; m.update(initial.copy(language=tag)) }
            capture("workbench-$tag")
        }
        compose.runOnIdle { scale=2f }
        capture("workbench-de-2.0x-large")
        compose.runOnIdle { m.page=Page.SETTINGS }
        compose.onNodeWithText("Sprache").assertIsDisplayed()
        capture("settings-de-2.0x-large")
        compose.runOnIdle { m.update(initial) }
    }
}
