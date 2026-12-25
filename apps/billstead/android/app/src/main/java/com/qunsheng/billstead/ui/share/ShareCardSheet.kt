package com.qunsheng.billstead.ui.share

import android.app.Activity
import android.graphics.Bitmap
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.CreateDocument
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource as s
import androidx.compose.ui.unit.*
import com.qunsheng.billstead.R
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.design.*
import com.qunsheng.billstead.export.*
import com.qunsheng.billstead.model.*
import com.qunsheng.billstead.ui.*
import kotlinx.coroutines.*

@Composable
fun ShareCardSheet(activity: Activity, vm: BillsteadModel) {
    val ctx = LocalContext.current
    val renderer = remember(ctx) { ShareCardRenderer(ctx) }
    var hide by remember { mutableStateOf(true) }
    val save = rememberLauncherForActivityResult(CreateDocument("image/png")) { uri ->
        if (uri != null) vm.work({
            val bitmap = renderer.render(vm.book,vm.code,hide)
            checkNotNull(ctx.contentResolver.openOutputStream(uri)).use { renderer.png(bitmap,it) }
        }) { vm.notice(R.string.saved) }
    }
    Column(Modifier.fillMaxSize()) {
        Header(s(R.string.share_card),vm::back)
        key(hide) {
            val mask = hide
            val bitmap by produceState<Bitmap?>(null) {
                value=withContext(Dispatchers.Default) { renderer.render(vm.book,vm.code,mask) }
            }
            Box(Modifier.fillMaxWidth().weight(1f).background(colors.surfaceVariant).padding(20.dp)) {
                bitmap?.let { Image(it.asImageBitmap(),null,Modifier.fillMaxSize()) }
            }
            Row(Modifier.fillMaxWidth().padding(horizontal=16.dp),verticalAlignment=Alignment.CenterVertically) {
                Text(s(R.string.hide),Modifier.weight(1f))
                Switch(hide,{ hide=it })
            }
            Row(Modifier.padding(16.dp),horizontalArrangement=Arrangement.spacedBy(12.dp)) {
                val ready = bitmap
                Action(s(R.string.save),Modifier.weight(1f),true,ready!=null) {
                    if (Build.VERSION.SDK_INT < 29) vm.safe { save.launch("Billstead.png") }
                    else vm.work({ renderer.save(checkNotNull(ready)) }) { vm.notice(R.string.saved) }
                }
                Action(s(R.string.share),Modifier.weight(1f),enabled=ready!=null) {
                    vm.work({ renderer.file(checkNotNull(ready)) }) { file ->
                        activity.startActivity(shareIntent(ctx,file,"image/png"))
                    }
                }
            }
        }
    }
}
