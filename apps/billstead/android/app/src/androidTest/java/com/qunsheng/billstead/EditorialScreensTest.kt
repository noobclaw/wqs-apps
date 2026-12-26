package com.qunsheng.billstead

import android.app.Application
import android.content.ContentValues
import android.content.res.Configuration
import android.graphics.Bitmap
import android.provider.MediaStore
import androidx.activity.compose.LocalActivity
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.ViewModelStore
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.model.*
import com.qunsheng.billstead.ui.*
import java.time.LocalDate
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion=35)
class EditorialScreensTest {
    @get:Rule val compose = createComposeRule()
    private val app get() = ApplicationProvider.getApplicationContext<Application>()

    private fun capture(name: String) {
        compose.waitForIdle()
        val image = compose.onRoot().captureToImage().asAndroidBitmap()
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME,"$name.png")
            put(MediaStore.MediaColumns.MIME_TYPE,"image/png")
            put(MediaStore.MediaColumns.RELATIVE_PATH,"Pictures/Billstead")
        }
        val resolver = app.contentResolver
        val uri = checkNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
        checkNotNull(resolver.openOutputStream(uri)).use { check(image.compress(Bitmap.CompressFormat.PNG,100,it)) }
    }

    @Test fun TC_UI_01_ledgerSettingsAndLargeType() {
        val store = ViewModelStore()
        val vm = compose.runOnUiThread {
            ViewModelProvider(store,ViewModelProvider.AndroidViewModelFactory.getInstance(app))[BillsteadModel::class.java]
        }
        var dark by mutableStateOf(false)
        var large by mutableStateOf(false)
        compose.setContent {
            val config = Configuration(LocalConfiguration.current).apply {
                uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or
                    (if (dark) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO)
                fontScale = if (large) 2f else 1f
            }
            val density = androidx.compose.ui.platform.LocalDensity.current
            CompositionLocalProvider(LocalConfiguration provides config,
                androidx.compose.ui.platform.LocalDensity provides androidx.compose.ui.unit.Density(density.density,config.fontScale)) {
                BillsteadApp(checkNotNull(LocalActivity.current),vm)
            }
        }
        compose.waitUntil(15000) { vm.loaded && !vm.busy }
        val names = listOf("Northbridge Studio","Alder & Co.","Harbor Electric","Finch Design","Westlake Homes","Cedar Works")
        val amounts = listOf("1485","1400","1965","2750","8600","3800")
        val entries = names.mapIndexed { i, client ->
            val estimate = i == 3
            val doc = Document(number=if (estimate) "EST-0024" else "INV-" + (1048-i),
                kind=if (estimate) Kind.ESTIMATE else Kind.INVOICE,client=client,draft=false,
                issued=LocalDate.now().minusDays(14).toString(),
                due=LocalDate.now().plusDays(if (i==1) -7L else 4L).toString())
            val bill = Entry(doc,listOf(Line(doc.id,0,"Installation","1",amounts[i])))
            if (i >= 4) bill.pay(bill.totals.total) else bill
        }
        // In-memory fixture only. No demo rows are written to the device ledger.
        compose.runOnIdle { vm.install(Ledger(entries=entries)) }
        for ((tag,label) in listOf("en" to "Language","zh-Hant" to "語言","ja" to "言語","de" to "Sprache")) {
            compose.runOnIdle { vm.tag=tag; vm.screen=Screen.HOME; dark=false }
            compose.onNodeWithText(names.first()).assertIsDisplayed()
            capture("ledger-$tag")
            compose.runOnIdle { dark=true }
            capture("ledger-dark-$tag")
            compose.runOnIdle { dark=false; vm.screen=Screen.SETTINGS }
            compose.onNodeWithText(label).assertIsDisplayed()
            capture("settings-$tag")
        }
        compose.runOnIdle { vm.screen=Screen.HOME; large=true }
        capture("ledger-de-large")
        compose.runOnIdle { store.clear() }
    }
}
