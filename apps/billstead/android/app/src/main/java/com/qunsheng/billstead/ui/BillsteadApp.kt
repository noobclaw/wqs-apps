package com.qunsheng.billstead.ui

import android.app.Activity
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.unit.*
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.design.*
import com.qunsheng.billstead.model.*
import com.qunsheng.billstead.ui.directory.DirectoryScreen
import com.qunsheng.billstead.ui.editor.*
import com.qunsheng.billstead.ui.ledger.LedgerScreen
import com.qunsheng.billstead.ui.paywall.PaywallScreen
import com.qunsheng.billstead.ui.settings.*
import com.qunsheng.billstead.ui.share.ShareCardSheet

@Composable
fun BillsteadApp(activity: Activity, vm: BillsteadModel) {
    Localized(vm.tag) {
        BillsteadTheme {
            BackHandler(vm.screen != Screen.HOME || vm.paywall || vm.preview || vm.busy) {
                if (!vm.busy) vm.back()
            }
            LaunchedEffect(vm.billing.pro,vm.paywall) { if (vm.billing.pro && vm.paywall) vm.closePro() }
            val entry = vm.book.entries.find { it.doc.id == vm.current }
            Column(Modifier.fillMaxSize()) {
                if (vm.storageError) {
                    TextButton({ vm.update(vm.book) }) { Text(s(R.string.save_error),color=colors.error) }
                }
                when {
                    !vm.loaded -> if (!vm.busy) Action(s(R.string.retry), click=vm::load)
                    vm.paywall -> PaywallScreen(activity,vm)
                    vm.preview && entry != null -> PdfPreviewDialog(activity,vm,entry)
                    vm.screen == Screen.EDIT && entry != null -> DocumentEditorScreen(activity,vm,entry)
                    vm.screen == Screen.SETTINGS -> SettingsScreen(activity,vm)
                    vm.screen == Screen.DIRECTORY -> DirectoryScreen(vm)
                    vm.screen == Screen.PROFILE -> ProfileScreen(vm)
                    vm.screen == Screen.LICENSE -> LicenseScreen(vm)
                    vm.screen == Screen.SHARE -> ShareCardSheet(activity,vm)
                    else -> LedgerScreen(activity,vm)
                }
            }
            if (vm.busy) {
                androidx.compose.ui.window.Dialog(onDismissRequest={}) { CircularProgressIndicator() }
            }
        }
    }
}
