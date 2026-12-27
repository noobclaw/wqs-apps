package com.qunsheng.billstead.export

import android.app.Activity
import android.app.PendingIntent
import android.content.*
import android.net.Uri
import android.os.*
import android.print.*
import androidx.core.content.FileProvider
import com.qunsheng.billstead.core.QuotaManager
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.model.PaperSize
import kotlinx.coroutines.flow.MutableSharedFlow
import java.io.File
import java.util.concurrent.Executors

val disk = Executors.newSingleThreadExecutor()

internal val completedExports = MutableSharedFlow<String>(extraBufferCapacity = 64)

fun finishExport(context: Context, id: String, file: File) {
    val prefs = context.getSharedPreferences("ledger", Context.MODE_PRIVATE)
    val repo = BillsteadRepository(BillsteadDatabase.get(context))
    repo.archive(id, file.readBytes())
    completedExports.tryEmit(id)
    val quota = QuotaManager(prefs)
    if (quota.complete(id) && quota.used.size == 2) {
        prefs.edit().putBoolean("second",true).apply()
    }
}

class ShareSelected : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra("doc") ?: return
        val file = File(context.cacheDir, "out/" + intent.getStringExtra("file"))
        val pending = goAsync()
        disk.execute {
            try {
                finishExport(context,id,file)
            } catch (_: Exception) {
                context.getSharedPreferences("ledger",0).edit().putBoolean("exportError",true).apply()
            } finally {
                pending.finish()
            }
        }
    }
}

fun shareIntent(context: Context, file: File, mime: String, id: String? = null): Intent {
    val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
    val send = Intent(Intent.ACTION_SEND).apply {
        type = mime
        putExtra(Intent.EXTRA_STREAM, uri)
        clipData = ClipData.newRawUri(file.name, uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    if (id == null) return Intent.createChooser(send,null)
    val callback = Intent(context,ShareSelected::class.java).setData(Uri.fromParts("bill",file.name,null))
        .putExtra("doc",id).putExtra("file",file.name)
    val pending = PendingIntent.getBroadcast(context,0,callback,
        PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    return Intent.createChooser(send,null,pending.intentSender)
}

fun printPdf(activity: Activity, file: File, paper: PaperSize, title: String): PrintJob {
    val manager = activity.getSystemService(Context.PRINT_SERVICE) as PrintManager
    val adapter = object : PrintDocumentAdapter() {
        override fun onLayout(oldAttributes: PrintAttributes?, newAttributes: PrintAttributes,
                              cancellationSignal: CancellationSignal, callback: LayoutResultCallback, extras: Bundle?) {
            if (cancellationSignal.isCanceled) callback.onLayoutCancelled()
            else callback.onLayoutFinished(PrintDocumentInfo.Builder("$title.pdf")
                .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT).build(), false)
        }
        override fun onWrite(pages: Array<out PageRange>, destination: ParcelFileDescriptor,
                             cancellationSignal: CancellationSignal, callback: WriteResultCallback) {
            disk.execute {
                try {
                    ParcelFileDescriptor.AutoCloseOutputStream(destination).use { output ->
                        file.inputStream().use { it.copyTo(output) }
                    }
                    if (cancellationSignal.isCanceled) callback.onWriteCancelled()
                    else callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                } catch (_: Exception) {
                    callback.onWriteFailed(null)
                }
            }
        }
    }
    return manager.print(title, adapter, PrintAttributes.Builder().setMediaSize(
        if (paper == PaperSize.A4) PrintAttributes.MediaSize.ISO_A4 else PrintAttributes.MediaSize.NA_LETTER
    ).build())
}
