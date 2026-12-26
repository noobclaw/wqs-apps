package com.qunsheng.billstead

import android.app.Application
import android.os.Looper
import androidx.activity.compose.LocalActivity
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.test.core.app.ApplicationProvider
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.model.*
import com.qunsheng.billstead.ui.*
import java.util.Locale
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[34],qualifiers="en-rUS-w390dp-h844dp-port")
class ComposeUiAndComplianceTest {
    @get:Rule val compose = createComposeRule()

    private fun start(): BillsteadModel {
        val app = ApplicationProvider.getApplicationContext<Application>()
        app.getSharedPreferences("ledger",0).edit().clear().commit()
        val vm = compose.runOnUiThread { BillsteadModel(app) }
        compose.setContent { BillsteadApp(checkNotNull(LocalActivity.current),vm) }
        compose.waitUntil(10000) {
            // Room loads on the disk executor and posts the result to the paused main looper.
            shadowOf(Looper.getMainLooper()).idle()
            vm.loaded && !vm.busy
        }
        return vm
    }

    @Test fun TC_SET_01_TC_L10N_02_visibleRowsAndImmediateLocaleSwitch() {
        start()
        compose.onNodeWithContentDescription("Settings").performClick()
        val language = compose.onNodeWithText("Language").assertIsDisplayed().fetchSemanticsNode()
        val privacy = compose.onNodeWithText("Privacy Policy").assertIsDisplayed().fetchSemanticsNode()
        assertTrue(language.boundsInRoot.bottom <= privacy.boundsInRoot.top)
        var label = "Language"
        for ((tag,next) in listOf("zh-Hant" to "語言","ja" to "言語","de" to "Sprache")) {
            compose.onNodeWithText(label).performClick()
            val locale = Locale.forLanguageTag(tag)
            compose.onNodeWithText(locale.getDisplayName(locale)).performScrollTo().performClick()
            compose.onNodeWithText(next).assertIsDisplayed()
            label = next
        }
        compose.onNodeWithText("Datenschutzrichtlinie").assertIsDisplayed()
        assertEquals("https://billstead-privacy.pending.invalid/privacy/",AppConfig.PRIVACY_POLICY_URL)
    }

    @Test fun TC_IAP_01_fourthExportShowsPaywallFirst() {
        val vm = start()
        compose.runOnIdle {
            repeat(3) { vm.quota.complete("doc-$it") }
            vm.requestPreview(invoice())
            assertTrue(vm.paywall)
            assertFalse(vm.preview)
        }
        listOf("Unlimited documents","Print and share PDFs","Unlimited clients and items",
            "Full ZIP and CSV backups","Unlock Billstead Forever","Restore Purchases","Privacy Policy").forEach {
            compose.onNodeWithText(it).performScrollTo().assertIsDisplayed()
        }
    }
}
