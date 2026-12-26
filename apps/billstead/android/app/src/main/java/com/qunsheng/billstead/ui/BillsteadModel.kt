package com.qunsheng.billstead.ui

import android.app.Activity
import android.app.Application
import android.content.Context
import android.net.Uri
import android.print.PrintManager
import android.widget.Toast
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.runtime.*
import androidx.lifecycle.*
import com.qunsheng.billstead.AppConfig
import com.qunsheng.billstead.R
import com.qunsheng.billstead.billing.BillingManager
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.export.*
import com.qunsheng.billstead.model.*
import java.io.File
import kotlinx.coroutines.*

enum class Screen { HOME, EDIT, SETTINGS, DIRECTORY, SHARE, PROFILE, LICENSE }

class BillsteadModel(val app: Application) : AndroidViewModel(app) {
    val prefs = app.getSharedPreferences("ledger",0)
    val quota = QuotaManager(prefs)
    val review = ReviewPromptManager(prefs)
    val billing = BillingManager(app,::notice)
    private val repo = BillsteadRepository(BillsteadDatabase.get(app))
    val backup = PortableBackupService(repo,quota)
    private val writer = disk.asCoroutineDispatcher()
    var book by mutableStateOf(Ledger())
        private set
    var loaded by mutableStateOf(false)
    var screen by mutableStateOf(Screen.HOME)
    var current by mutableStateOf("")
    var code by mutableStateOf("USD")
    var tag by mutableStateOf(prefs.getString("language","").orEmpty())
    var paywall by mutableStateOf(false)
        private set
    private var gatedId: String? = null
    var preview by mutableStateOf(false)
    var busy by mutableStateOf(false)
    var storageError by mutableStateOf(false)
    private var committed = Ledger()
    private var printWatcher: Job? = null

    init { load() }

    fun load() {
        work({
            File(app.cacheDir,"out").listFiles()?.filter { it.lastModified() < System.currentTimeMillis() -
                ReviewPromptManager.DAY }?.forEach { it.delete() }
            repo.load().also { committed = it }
        }) { restored -> install(restored) }
    }

    fun install(restored: Ledger) {
        committed = restored
        book = restored
        code = restored.profile.currency
        loaded = true
    }

    fun notice(id: Int) {
        if (id != R.string.saved && id != R.string.unlocked) review.suppress()
        val ctx = if (tag.isEmpty()) app else app.createConfigurationContext(
            android.content.res.Configuration(app.resources.configuration).apply {
                setLocale(java.util.Locale.forLanguageTag(tag))
            })
        Toast.makeText(app,ctx.getString(id),Toast.LENGTH_LONG).show()
    }

    fun safe(block: () -> Unit) {
        try { block() } catch (_: Exception) { notice(R.string.error_action) }
    }

    fun <T> work(task: () -> T, done: (T) -> Unit) {
        viewModelScope.launch {
            busy = true
            try {
                done(withContext(writer) { task() })
            } catch (ex: CancellationException) {
                throw ex
            } catch (_: Exception) {
                notice(R.string.error_action)
            } finally {
                busy = false
            }
        }
    }

    fun update(next: Ledger) {
        book = next
        disk.execute {
            try {
                repo.commit(committed,next)
                committed = next
                storageError = false
            } catch (_: Exception) {
                storageError = true
                viewModelScope.launch { notice(R.string.save_error) }
            }
        }
    }

    fun open(entry: Entry) {
        current = entry.doc.id
        screen = Screen.EDIT
    }
    fun create(kind: Kind, sample: String? = null) {
        var next = book.create(kind)
        if (sample != null) {
            val e = next.entries.first()
            next = next.replace(e.copy(doc=e.doc.copy(client=sample,rate="10"),
                lines=listOf(Line(e.doc.id,0,sample,"1","250.00"))))
        }
        update(next)
        open(next.entries.first())
    }
    fun convert(entry: Entry) {
        val next = book.convert(entry)
        update(next)
        open(next.entries.first())
    }
    fun askPro() {
        review.suppress()
        paywall = true
        billing.refresh()
    }
    fun closePro() {
        if (billing.pro && gatedId == current) preview = true
        gatedId = null
        review.suppress()
        paywall = false
    }
    fun requestPreview(entry: Entry) {
        when {
            !entry.valid() -> notice(R.string.invalid)
            !quota.allowed(entry.doc.id,billing.pro) -> {
                gatedId = entry.doc.id
                askPro()
            }
            else -> preview = true
        }
    }
    fun issue(e: Entry) {
        if (e.doc.draft) update(book.replace(e.copy(doc=e.doc.copy(draft=false))))
    }

    fun back() {
        when {
            paywall -> closePro()
            preview -> preview = false
            screen in listOf(Screen.DIRECTORY,Screen.PROFILE,Screen.LICENSE) -> screen = Screen.SETTINGS
            else -> screen = Screen.HOME
        }
    }

    fun privacy(activity: Activity) = safe {
        CustomTabsIntent.Builder().build().launchUrl(activity,Uri.parse(AppConfig.PRIVACY_POLICY_URL))
    }

    fun resume(activity: Activity) {
        billing.refresh()
        checkReview(activity)
        if (prefs.contains("print")) watchPrint(activity)
    }

    fun checkReview(activity: Activity) {
        if (prefs.getBoolean("exportError",false)) {
            prefs.edit().remove("exportError").apply()
            notice(R.string.error_action)
        }
        if (prefs.getBoolean("second",false)) {
            prefs.edit().remove("second").apply()
            review.achievement(activity,exports=2) { paywall || storageError }
        }
    }

    fun watchPrint(activity: Activity) {
        printWatcher?.cancel()
        printWatcher = viewModelScope.launch {
            val manager = activity.getSystemService(Context.PRINT_SERVICE) as PrintManager
            val key = prefs.getString("print",null) ?: return@launch
            var missing = 0
            while (isActive) {
                val jobs = runCatching { manager.printJobs }.getOrElse {
                    notice(R.string.error_action)
                    return@launch
                }
                val job = jobs.find { it.id.toString() == key }
                if (job == null) {
                    // A newly created job may not yet be visible to the spooler.
                    if (++missing > 10) break
                    delay(500)
                    continue
                }
                if (job.isCompleted) {
                    val id = prefs.getString("printDoc","").orEmpty()
                    val file = File(app.cacheDir,"out/" + prefs.getString("printFile",""))
                    work({ finishExport(app,id,file) }) { checkReview(activity) }
                    break
                }
                if (job.isFailed) notice(R.string.error_action)
                if (job.isCancelled || job.isFailed) break
                delay(1000)
            }
            prefs.edit().remove("print").apply()
        }
    }

    override fun onCleared() { billing.close() }
}
