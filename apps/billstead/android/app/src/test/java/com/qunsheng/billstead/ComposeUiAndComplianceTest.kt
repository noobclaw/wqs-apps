package com.qunsheng.billstead

import android.app.Application
import android.os.Looper
import androidx.activity.compose.LocalActivity
import androidx.compose.ui.test.*
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.test.core.app.ApplicationProvider
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.model.*
import com.qunsheng.billstead.ui.*
import com.qunsheng.billstead.ui.paywall.PaywallScreen
import com.qunsheng.billstead.design.BillsteadTheme
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingResult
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

    @Test fun workerNoticeAndStorageResultArePublishedOnMain() {
        val vm = start()
        val work = java.util.concurrent.FutureTask<Unit> { vm.notice(R.string.no_purchase) }
        Thread(work).start()
        work.get()
        shadowOf(Looper.getMainLooper()).idle()
        assertEquals(vm.app.getString(R.string.no_purchase),
            org.robolectric.shadows.ShadowToast.getTextOfLatestToast())
        compose.runOnIdle {
            vm.storageError = true
            vm.update(vm.book)
            com.qunsheng.billstead.export.disk.submit(Runnable {}).get()
            assertTrue(vm.storageError)
        }
        shadowOf(Looper.getMainLooper()).idle()
        compose.runOnIdle { assertFalse(vm.storageError) }
    }

    @Test fun priceShowsProgressUntilPlayReturnsAnError() {
        val app = ApplicationProvider.getApplicationContext<Application>()
        val vm = compose.runOnUiThread { BillsteadModel(app) }
        compose.setContent { BillsteadTheme { PaywallScreen(checkNotNull(LocalActivity.current),vm) } }
        val progress = SemanticsMatcher.keyIsDefined(SemanticsProperties.ProgressBarRangeInfo)
        compose.onNode(progress).assertExists()
        compose.onNodeWithText(app.getString(R.string.store_error)).assertDoesNotExist()
        compose.onNodeWithText(app.getString(R.string.unlock)).assertIsNotEnabled()
        compose.runOnIdle {
            vm.billing.onBillingSetupFinished(BillingResult.newBuilder()
                .setResponseCode(BillingClient.BillingResponseCode.ERROR).build())
        }
        shadowOf(Looper.getMainLooper()).idle()
        compose.onNode(progress).assertDoesNotExist()
        compose.onNodeWithText(app.getString(R.string.store_error)).assertExists()
        compose.onNodeWithText(app.getString(R.string.retry)).assertExists()
        vm.billing.close()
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
        assertEquals("https://bigpump.cc/privacy/",AppConfig.PRIVACY_POLICY_URL)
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
