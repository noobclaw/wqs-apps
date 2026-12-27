package com.qunsheng.formdock

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.net.Uri
import android.os.Bundle
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.print.*
import android.widget.Toast
import android.view.ContextThemeWrapper
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource as tr
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.withResumed
import com.google.android.play.core.review.ReviewManagerFactory
import com.qunsheng.formdock.R
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.Locale

class MainActivity : ComponentActivity() {
    val vm by viewModels<Workspace>()
    var tag by mutableStateOf("")
    private val callbacks = mutableSetOf<BroadcastReceiver>()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val locale = resources.configuration.locales[0]
        val fallback = when(locale.language) {
            "zh" -> if (locale.script=="Hant" || locale.country in listOf("TW","HK","MO")) "zh-Hant" else "zh-CN"
            "pt" -> "pt-BR"
            else -> locale.language.takeIf { it in languages } ?: "en"
        }
        tag=vm.prefs.getString("locale",fallback)!!
        setContent { FormDockRoot() }
    }

    @Composable fun FormDockRoot(dark:Boolean=isSystemInDarkTheme(), workspace:Workspace=vm) {
        val system = LocalConfiguration.current
        val context = remember(tag, system) {
            // Keep the Activity in the wrapper chain for SAF, dialogs and BackHandler.
            ContextThemeWrapper(this, R.style.FormDock).apply {
                applyOverrideConfiguration(Configuration(system).apply {
                    setLocale(Locale.forLanguageTag(tag))
                })
            }
        }
        CompositionLocalProvider(
            LocalConfiguration provides context.resources.configuration,
            LocalContext provides context
        ) {
            Blueprint(dark) {
                Surface(Modifier.fillMaxSize(), color=colors.background, contentColor=colors.onBackground) {
                    Box(Modifier.safeDrawingPadding().fillMaxSize()) {
                        App(workspace, this@MainActivity)
                    }
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        vm.billing.refresh()
    }
    override fun onDestroy() {
        callbacks.forEach { unregisterReceiver(it) }
        callbacks.clear()
        super.onDestroy()
    }

    fun send(file:File,mime:String,doc:Draft?=null) {
        val uri = FileProvider.getUriForFile(this,"$packageName.files",file)
        val share = Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM,uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        if (doc==null) {
            startActivity(Intent.createChooser(share,null))
            return
        }
        val action="$packageName.${uid()}"
        val chosen=object: BroadcastReceiver() {
            override fun onReceive(context:Context,intent:Intent) {
                if (callbacks.remove(this)) {
                    unregisterReceiver(this)
                    vm.complete(doc)
                }
            }
        }
        ContextCompat.registerReceiver(this,chosen,IntentFilter(action),ContextCompat.RECEIVER_NOT_EXPORTED)
        callbacks.add(chosen)
        val callback=PendingIntent.getBroadcast(this,0,Intent(action).setPackage(packageName),
            PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_IMMUTABLE)
        startActivity(Intent.createChooser(share,null,callback.intentSender))
    }

    fun printCopy(file:File,doc:Draft) {
        val manager = getSystemService(PrintManager::class.java) ?: run {
            vm.notice = R.string.failed
            return
        }
        val adapter = object : PrintDocumentAdapter() {
            lateinit var job: PrintJob
            override fun onLayout(oldAttributes:PrintAttributes?,newAttributes:PrintAttributes,
                                  cancellationSignal:CancellationSignal,callback:LayoutResultCallback,extras:Bundle?) {
                if (cancellationSignal.isCanceled) callback.onLayoutCancelled()
                else callback.onLayoutFinished(PrintDocumentInfo.Builder(file.name)
                    .setContentType(PrintDocumentInfo.CONTENT_TYPE_DOCUMENT).setPageCount(doc.pages).build(),false)
            }
            override fun onWrite(pages:Array<out PageRange>,destination:ParcelFileDescriptor,
                                 cancellationSignal:CancellationSignal,callback:WriteResultCallback) {
                lifecycleScope.launch {
                    val result=runCatching {
                        withContext(Dispatchers.IO) {
                            ParcelFileDescriptor.AutoCloseOutputStream(destination).use { out ->
                                file.inputStream().use { it.copyTo(out) }
                            }
                        }
                    }
                    when {
                        cancellationSignal.isCanceled -> callback.onWriteCancelled()
                        result.isFailure -> callback.onWriteFailed(null)
                        else -> callback.onWriteFinished(arrayOf(PageRange.ALL_PAGES))
                    }
                }
            }
            override fun onFinish() {
                if (!::job.isInitialized) return
                val submitted = job
                lifecycleScope.launch {
                    while (submitted.isQueued || submitted.isStarted || submitted.isBlocked) delay(750L)
                    if (submitted.isCompleted) vm.complete(doc)
                    else if (submitted.isFailed) vm.notice = R.string.failed
                }
            }
        }
        val job = manager.print(file.name,adapter,null)
        if (job == null) vm.notice = R.string.failed else adapter.job = job
    }

    suspend fun review() {
        lifecycle.withResumed {
            if (vm.screen==Screen.PRO || vm.notice==R.string.failed) return@withResumed
            val manager=ReviewManagerFactory.create(this)
            manager.requestReviewFlow().addOnSuccessListener(this) {
                if (lifecycle.currentState==Lifecycle.State.RESUMED && vm.screen!=Screen.PRO && vm.notice!=R.string.failed) {
                    vm.prefs.edit().putLong("review",System.currentTimeMillis()).apply()
                    manager.launchReviewFlow(this,it)
                }
            }
        }
    }
}

@Composable private fun App(vm:Workspace,activity:MainActivity) {
    val context=LocalContext.current
    val open=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { it?.let(vm::importPdf) }
    val save=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/pdf")) { uri ->
        val doc=vm.pendingSave
        if (uri!=null && doc!=null) vm.export(doc,uri) {}
        vm.pendingSave=null
    }
    val backup=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) {
        it?.let(vm::backup)
        vm.pendingBackup=null
    }
    var restoreUri by remember { mutableStateOf<Uri?>(null) }
    val restore=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { restoreUri=it }
    BackHandler(vm.screen!=Screen.DOCK) { vm.back() }
    val notice=vm.notice
    LaunchedEffect(notice) {
        if (notice!=null) {
            Toast.makeText(context,context.getString(notice),Toast.LENGTH_LONG).show()
            vm.notice=null
        }
    }
    LaunchedEffect(vm.requestReview) {
        if (vm.requestReview) {
            activity.review()
            vm.requestReview=false
        }
    }
    when(vm.screen) {
        Screen.DOCK -> if (vm.loaded) Dock(vm) { open.launch(arrayOf("application/pdf")) }
            else if (!vm.busy) Text(tr(R.string.failed))
        Screen.EDIT -> Editor(vm)
        Screen.SIGN -> SignScreen(vm)
        Screen.VAULT -> VaultScreen(vm)
        Screen.SETTINGS -> Settings(vm,activity)
        Screen.PRO -> PaywallScreen(vm,activity)
        Screen.SHARE -> ShareScreen(vm,activity)
        Screen.LICENSE -> Sheet(vm,tr(R.string.fonts)) {
            Text(remember { context.assets.open("OFL-BricolageGrotesque.txt").bufferedReader().use { it.readText() } })
        }
        Screen.BACKUP -> Sheet(vm,tr(R.string.backup)) {
            Text(tr(R.string.sensitive))
            Action(tr(R.string.save),Modifier.fillMaxWidth()) {
                vm.pendingBackup=vm.vault
                backup.launch("FormDock.json")
            }
            Action(tr(R.string.load),Modifier.fillMaxWidth()) { restore.launch(arrayOf("application/json","text/plain")) }
            restoreUri?.let { uri ->
                AlertDialog(onDismissRequest={restoreUri=null},title={Text(tr(R.string.replace))},
                    confirmButton={ TextButton({restoreUri=null; vm.restore(uri)}) {Text(tr(R.string.load))} },
                    dismissButton={ TextButton({restoreUri=null}) {Text(tr(R.string.cancel))} })
            }
        }
        Screen.VERIFY -> Sheet(vm,tr(R.string.verify)) {
            val doc=vm.draft
            val info=doc.inspection
            Heading(doc.name,21)
            Text(tr(R.string.progress,info.filledPages,doc.pages),style=digits)
            DocumentInspectionBar(info) { vm.back(); vm.jump(it) }
            if (info.blankPages.isNotEmpty()) Text(tr(R.string.blank)+" · "+info.blankPages.joinToString(),color=blank)
            if (!info.hasSignature) Text(tr(R.string.needs),color=blank)
            if (info.ready) Text(tr(R.string.ready),color=signed)
            if (doc.hasDigitalSignature) Text(tr(R.string.certificate),color=colors.error)
            Text(tr(R.string.promise))
            Action(tr(R.string.save),Modifier.fillMaxWidth()) {
                vm.pendingSave=doc
                save.launch(doc.name.substringBeforeLast('.')+"-signed.pdf")
            }
            Action(tr(R.string.share),Modifier.fillMaxWidth()) {
                vm.export(doc) { activity.send(it,"application/pdf",doc) }
            }
            Action(tr(R.string.print_pdf),Modifier.fillMaxWidth()) {
                vm.export(doc) { activity.printCopy(it,doc) }
            }
        }
    }
    vm.warning?.let { (doc,page) ->
        AlertDialog(onDismissRequest={vm.warning=null},title={Text(doc.name)},text={Text(tr(R.string.certificate))},
            confirmButton={ TextButton({ vm.open(doc,page,true) }) { Text(tr(R.string.resume)) } },
            dismissButton={ TextButton({ vm.warning=null }) { Text(tr(R.string.cancel)) } })
    }
    if (vm.busy) Dialog({},properties=DialogProperties(dismissOnBackPress=false,dismissOnClickOutside=false)) {
        CircularProgressIndicator()
    }
}
