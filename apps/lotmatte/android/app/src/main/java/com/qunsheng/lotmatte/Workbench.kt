package com.qunsheng.lotmatte

import android.app.Application
import android.net.Uri
import android.provider.DocumentsContract
import androidx.compose.runtime.*
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.*
import java.io.File

enum class Page { HOME, REFINE, SETTINGS, PAYWALL, OUTPUT, CARD }

class Workbench(app: Application) : AndroidViewModel(app) {
    val disk = Studio(File(app.filesDir,"studio"))
    val out = File(app.filesDir,"out").apply { mkdirs() }
    var state by mutableStateOf(Session())
        private set
    var busy by mutableStateOf(false)
        private set
    var error by mutableIntStateOf(0)
    var progress by mutableIntStateOf(0)
    var selected by mutableStateOf("")
    var page by mutableStateOf(Page.HOME)
    var prior by mutableStateOf(Page.HOME)
    var inspect by mutableIntStateOf(0)
    var share by mutableStateOf<File?>(null)
    var review by mutableStateOf(false)
    var pending by mutableStateOf<Delivery?>(null)
    val item get() = state.items.firstOrNull { it.id == selected }
    val ready get() = state.items.filter { it.stage == Stage.READY }
    val billing = BillingManager(app) { error = it }

    init {
        work {
            val saved = disk.load() ?: Session(items=disk.samples(app))
            val restored = saved.items.map {
                if (it.stage == Stage.READY && !disk.file(it.id+".png").exists()) it.copy(stage=Stage.WAITING) else it
            }
            selected = restored.firstOrNull()?.id.orEmpty()
            runQueue(saved.copy(items=restored))
        }
    }

    private fun work(body: () -> Unit) {
        if (busy) return
        busy = true
        progress = 0
        viewModelScope.launch {
            try { withContext(Dispatchers.IO) { body() } }
            catch (e: CancellationException) { throw e }
            catch (_: Exception) { error = R.string.error_message }
            finally { busy = false }
        }
    }
    private fun runQueue(next: Session) {
        update(next)
        state = disk.run(next) { current ->
            state = current
            progress = current.items.count { it.stage != Stage.WAITING }
        }
    }
    fun update(next: Session) {
        disk.persist(next)
        state = next
    }
    fun importPhotos(uris: List<Uri>) = work {
        var first = true
        for (uri in uris) {
            try {
                val added = disk.add(getApplication(),uri)
                if (first) {
                    selected = added.id
                    first = false
                }
                update(state.copy(items=state.items.filterNot { it.sample }+added))
            } catch (_: Exception) { error = R.string.error_message }
        }
        runQueue(state)
    }
    fun process(format: Format = state.format, retry: Boolean = false) = work {
        runQueue(state.copy(format=format,items=state.items.map {
            if (!retry || it.stage == Stage.FAILED) it.copy(stage=Stage.WAITING) else it
        }))
    }
    fun apply(recipe: Recipe, all: Boolean) {
        page = Page.HOME
        work {
            runQueue(state.copy(items=state.items.map {
                when {
                    it.id == selected -> it.copy(recipe=recipe,stage=Stage.WAITING)
                    all -> it.copy(recipe=it.recipe.copy(halo=recipe.halo,feather=recipe.feather),stage=Stage.WAITING)
                    else -> it
                }
            }))
        }
    }
    fun remove() {
        val id = selected
        update(state.copy(items=state.items.filter { it.id != id }))
        selected = state.items.firstOrNull()?.id.orEmpty()
        listOf("",".png","-thumb.png").forEach { disk.file(id+it).delete() }
        page = Page.HOME
    }
    fun allowed(mode: Delivery): Boolean {
        val ids = ready.filter { mode != Delivery.ONE || it.id == selected }.map { it.id }
        if (ids.isEmpty()) return false
        if (!state.permits(ids,billing.pro)) {
            prior = page
            page = Page.PAYWALL
            return false
        }
        return true
    }
    fun export(mode: Delivery, folder: Uri? = null) {
        if (!allowed(mode)) return
        val app = getApplication<Application>()
        work {
            val (final,zip) = disk.deliver(state,selected,mode,out,{ file ->
                if (folder == null) savePhoto(app,file)
                else {
                    val parent = DocumentsContract.buildDocumentUriUsingTree(folder,DocumentsContract.getTreeDocumentId(folder))
                    val type = if (file.extension=="png") "image/png" else "image/jpeg"
                    val dest = requireNotNull(DocumentsContract.createDocument(app.contentResolver,parent,type,file.name))
                    requireNotNull(app.contentResolver.openOutputStream(dest)).use { output ->
                        file.inputStream().use { it.copyTo(output) }
                    }
                }
            }) { next,k -> state = next; progress = k }
            state = final
            page = Page.HOME
            if (final.items.any { it.stage == Stage.FAILED }) error = R.string.error_message
            share = zip
            if (zip == null && error == 0) error = R.string.saved
            if (mode != Delivery.ONE && final.batchDone) review = true
        }
    }
    fun back() { page = if (page == Page.PAYWALL) prior else Page.HOME }
    override fun onCleared() { billing.close() }
}
