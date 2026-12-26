package com.qunsheng.billstead.ui.editor

import android.app.Activity
import android.graphics.Bitmap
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
import java.io.File
import kotlinx.coroutines.*

@Composable
fun LivePreview(entry: Entry, profile: Profile, open: () -> Unit) {
    val ctx = LocalContext.current
    var image by remember { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(entry, profile, ctx) {
        image = null
        delay(320)
        image = withContext(Dispatchers.IO) {
            runCatching {
                val renderer = PdfInvoiceRenderer(ctx)
                val file = renderer.render(entry,profile)
                try { renderer.preview(file,0).first } finally { file.delete() }
            }.getOrNull()
        }
    }
    Column(Modifier.fillMaxWidth().background(colors.surfaceVariant,sheet).clickable(onClick=open).padding(12.dp),
        horizontalAlignment=Alignment.CenterHorizontally) {
        Text(s(R.string.preview),Modifier.align(Alignment.Start))
        image?.let { Image(it.asImageBitmap(),null,Modifier.height(220.dp)) }
    }
}

@Composable
fun PdfPreviewDialog(activity: Activity, vm: BillsteadModel, entry: Entry) {
    val ctx = LocalContext.current
    val renderer = remember(ctx) { PdfInvoiceRenderer(ctx) }
    val d = entry.doc
    var page by remember { mutableIntStateOf(0) }
    var file by remember { mutableStateOf<File?>(null) }
    var result by remember { mutableStateOf<Pair<Bitmap,Int>?>(null) }
    LaunchedEffect(Unit) {
        vm.work({ renderer.render(entry,vm.book.profile) }) { file=it }
    }
    LaunchedEffect(file,page) {
        file?.let { pdf -> vm.work({ renderer.preview(pdf,page) }) { result=it } }
    }
    val save = rememberLauncherForActivityResult(CreateDocument("application/pdf")) { uri ->
        val pdf = file
        if (uri != null && pdf != null) {
            vm.work({
                checkNotNull(ctx.contentResolver.openOutputStream(uri,"wt")).use { out ->
                    pdf.inputStream().use { check(it.copyTo(out) == pdf.length()) }
                }
                finishExport(ctx,d.id,pdf)
            }) {
                vm.issue(entry)
                vm.notice(R.string.saved)
                vm.checkReview(activity)
            }
        }
    }
    Column(Modifier.fillMaxSize()) {
        Header(d.number,vm::back)
        Box(Modifier.weight(1f).fillMaxWidth().background(colors.surfaceVariant).padding(16.dp),
            contentAlignment=Alignment.Center) {
            result?.let { Image(it.first.asImageBitmap(),s(R.string.preview),Modifier.fillMaxSize()) }
            if (!vm.busy && result==null) Text(s(R.string.error_action))
        }
        val pdf = file
        if (pdf != null && result != null) {
            val count = checkNotNull(result).second
            if (count>1) Row(Modifier.fillMaxWidth(),horizontalArrangement=Arrangement.Center,
                verticalAlignment=Alignment.CenterVertically) {
                TextButton({ page-- },enabled=page>0) { Text("‹") }
                Text((page+1).toString()+" / "+count)
                TextButton({ page++ },enabled=page+1<count) { Text("›") }
            }
            Row(Modifier.padding(12.dp),horizontalArrangement=Arrangement.spacedBy(6.dp)) {
                Action(s(R.string.save),Modifier.weight(1f),true) { vm.safe { save.launch(d.number+".pdf") } }
                Action(s(R.string.print),Modifier.weight(1f),true) {
                    vm.safe {
                        check(!vm.prefs.contains("print"))
                        val job = printPdf(activity,pdf,d.paper,d.number)
                        vm.prefs.edit().putString("print",job.id.toString()).putString("printDoc",d.id)
                            .putString("printFile",pdf.name).apply()
                        vm.issue(entry)
                        vm.watchPrint(activity)
                    }
                }
                Action(s(R.string.share),Modifier.weight(1f)) {
                    vm.safe {
                        activity.startActivity(shareIntent(ctx,pdf,"application/pdf",d.id))
                        vm.issue(entry)
                    }
                }
            }
        }
    }
}
