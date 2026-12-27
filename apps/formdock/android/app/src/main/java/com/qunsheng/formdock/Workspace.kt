package com.qunsheng.formdock

import android.app.Application
import android.net.Uri
import android.provider.OpenableColumns
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.qunsheng.formdock.R
import com.qunsheng.formdock.export.PdfFlattener
import com.qunsheng.formdock.export.LockedPdf
import com.qunsheng.formdock.export.Sources
import com.qunsheng.formdock.export.lease
import com.qunsheng.formdock.export.sha256
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.InputStream
import java.util.concurrent.Executors

private val EMPTY_DIGEST = ByteArray(0).inputStream().sha256()

object AppConfig {
    const val PRODUCT = "com.qunsheng.formdock.pro_unlock"
    const val PRIVACY = "https://bigpump.cc/privacy/"
}

enum class Screen { DOCK, EDIT, VERIFY, VAULT, SIGN, SETTINGS, PRO, SHARE, LICENSE, BACKUP }

class Workspace(
    private val app: Application,
    private val db: FormDatabase,
    val sources: Sources
) : AndroidViewModel(app) {
    constructor(app: Application) : this(app, FormDatabase.open(app), Sources(File(app.filesDir, "originals")))
    val prefs = app.getSharedPreferences("settings", 0)
    val first = prefs.getLong("first", 0).takeIf { it != 0L } ?: System.currentTimeMillis().also {
        prefs.edit().putLong("first", it).apply()
    }
    var notice by mutableStateOf<Int?>(null)
    val billing = BillingManager(app) { notice = it }
    var ink by mutableStateOf(Ink.valueOf(prefs.getString("ink", "BLUE")!!))
    var dateFormat by mutableStateOf(prefs.getString("date", "MM/dd/yyyy")!!)
    private val store = db.store()
    private val worker = Executors.newSingleThreadExecutor().asCoroutineDispatcher()
    private val resolver = app.contentResolver
    var stack by mutableStateOf(listOf(Screen.DOCK))
        private set
    val screen get() = stack.last()
    var docs by mutableStateOf(emptyList<Draft>())
        private set
    var loaded by mutableStateOf(false)
        private set
    var vault by mutableStateOf(Vault(1, emptyList(), emptyList()))
        private set
    var receipts by mutableStateOf(emptySet<String>())
        private set
    var busy by mutableStateOf(false)
        private set
    var pendingEdits by mutableStateOf(0)
        private set
    var page by mutableStateOf(1)
    var selection by mutableStateOf<String?>(null)
    var warning by mutableStateOf<Pair<Draft, Int>?>(null)
    val draft get() = docs.first()
    val editing get() = Screen.EDIT in stack
    private var undo by mutableStateOf(emptyList<List<Field>>())
    private var redo by mutableStateOf(emptyList<List<Field>>())
    val canUndo get() = undo.isNotEmpty()
    val canRedo get() = redo.isNotEmpty()
    var requestReview by mutableStateOf(false)
    var pendingSave: Draft? = null
    var pendingBackup: Vault? = null

    init {
        task({
            File(app.cacheDir, "share").listFiles()?.filter {
                it.lastModified() < System.currentTimeMillis() - 86_400_000L
            }?.forEach { it.deleteRecursively() }
            val existing = store.load()
            val drafts = if (existing.isEmpty() && !store.hasVault()) {
                listOf(sources.lease().also(store::save))
            } else existing
            Triple(drafts, store.loadOrSeedVault(app.getString(R.string.personal)), store.receipts().toSet())
        }) { (documents, library, exports) ->
            docs = documents
            vault = library
            receipts = exports
            loaded = true
        }
    }

    fun push(route: Screen) {
        if (route == Screen.VERIFY && !canExport(draft.hash, receipts, billing.pro)) push(Screen.PRO)
        else stack = stack + route
    }
    fun back() {
        if (stack.size > 1) stack = stack.dropLast(1)
    }

    fun <T> task(work: () -> T, done: (T) -> Unit) {
        if (busy) return
        busy = true
        viewModelScope.launch {
            try {
                val result = withContext(worker) { work() }
                busy = false
                done(result)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                busy = false
                notice = if (e is LockedPdf) R.string.locked_pdf else R.string.failed
            }
        }
    }

    fun importPdf(uri: Uri) {
        task({
            val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            } ?: "FormDock.pdf"
            requireNotNull(resolver.openInputStream(uri)).use { sources.importPdf(it, name) }
        }) { incoming ->
            prefs.edit().putString("source:$uri",incoming.hash).apply()
            // Reopening the same bytes keeps the annotations and locks the newly selected filename.
            task({
                val prior = revisions[incoming.hash] ?: docs.find { it.hash == incoming.hash }
                val doc = incoming.copy(fields = prior?.fields.orEmpty())
                store.save(doc)
                revisions[doc.hash] = doc
                doc
            }) { doc ->
                docs = listOf(doc) + docs.filterNot { it.hash == doc.hash }
                open(doc, 1)
            }
        }
    }

    fun open(doc: Draft, target: Int = doc.inspection.blankPages.firstOrNull() ?: 1, accepted: Boolean = false) {
        if (doc.hasDigitalSignature && !accepted) {
            warning = doc to target
            return
        }
        warning = null
        undo = emptyList()
        redo = emptyList()
        jump(target)
        docs = listOf(doc) + docs.filterNot { it.hash == doc.hash }
        push(Screen.EDIT)
    }
    fun jump(target: Int) {
        page = target
        selection = null
    }

    fun deleteDocument(doc: Draft) {
        if (screen != Screen.DOCK || pendingEdits != 0) return
        task({
            store.deleteDocument(doc.hash)
            revisions.remove(doc.hash)
            // Remove only the private copy. Keep receipts and external URI protections.
            val local = sources.original(doc.hash)
            !local.exists() || local.delete()
        }) { removed ->
            docs = docs.filterNot { it.hash == doc.hash }
            undo = emptyList()
            redo = emptyList()
            if (!removed) notice = R.string.failed
        }
    }

    // Commits are serialized, never debounced. Publish only SQLite-committed revisions.
    private fun commit(change: (List<Field>) -> List<Field>, history: Int = 0, settled: () -> Unit = {}) {
        val hash = draft.hash
        pendingEdits++
        viewModelScope.launch {
            try {
                val (old, next) = withContext(worker) {
                    val old = revisions[hash] ?: docs.first { it.hash == hash }
                    val next = old.copy(fields = change(old.fields), modified = System.currentTimeMillis())
                    store.save(next)
                    revisions[hash] = next
                    old to next
                }
                docs = docs.map { if (it.hash == hash) next else it }
                if (draft.hash == hash) {
                    if (history == -1) {
                        undo = undo.dropLast(1)
                        redo = redo + listOf(old.fields)
                    } else {
                        undo = (undo + listOf(old.fields)).takeLast(64)
                        redo = if (history == 1) redo.dropLast(1) else emptyList()
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                notice = R.string.failed
            } finally {
                pendingEdits--
                settled()
            }
        }
    }
    private val revisions = mutableMapOf<String, Draft>()
    fun undo() { undo.lastOrNull()?.let { previous -> commit({ previous }, -1) } }
    fun redo() { redo.lastOrNull()?.let { next -> commit({ next }, 1) } }
    fun add(field: Field) {
        selection = field.id
        commit({ rows ->
            // Prefer a free insertion slot so successive one-tap chips stay independently selectable.
            val onPage = rows.filter { it.page == field.page }
            val placed = (0..18).asSequence().map { offset ->
                field.place(top = (field.y + offset * .05f) % .95f)
            }.firstOrNull { candidate ->
                onPage.none { other ->
                    candidate.x < other.x + other.w && candidate.x + candidate.w > other.x &&
                        candidate.y < other.y + other.h && candidate.y + candidate.h > other.y
                }
            }
            rows + (placed ?: field.place())
        })
        stack = stack.takeWhile { it != Screen.EDIT } + Screen.EDIT
    }
    fun move(f: Field, settled: () -> Unit = {}) =
        commit({ rows -> rows.map { if (it.id == f.id) f else it } }, settled = settled)
    fun delete(f: Field) {
        selection = null
        commit({ rows -> rows.filterNot { it.id == f.id } })
    }
    fun stamp(f: Field, targets: Iterable<Int>) {
        val more = f.duplicate(targets, draft.pages)
        commit({ it + more })
    }

    fun saveVault(new: Vault, then: () -> Unit = {}) {
        task({ store.restore(new.encode()) }) { vault = it; then() }
    }
    private fun writeDocument(uri: Uri, length: Long, source: () -> InputStream) {
        require(!prefs.contains("source:$uri") && length > 0)
        val written = requireNotNull(resolver.openOutputStream(uri, "w")).use { out ->
            val count = source().use { it.copyTo(out) }
            out.flush()
            count
        }
        check(written == length)
        // Cloud providers may grant write-only access or defer visibility until upload.
        val local = uri.scheme == "file" || uri.authority in setOf(
            "${app.packageName}.files", "com.android.externalstorage.documents",
            "com.android.providers.downloads.documents", "com.android.providers.media.documents"
        )
        val digest = try {
            resolver.openInputStream(uri)?.use { it.sha256() }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            if (local) throw e
            null
        }
        if (local || (digest != null && digest != EMPTY_DIGEST)) {
            check(digest == source().use { it.sha256() })
        }
    }

    fun backup(uri: Uri) {
        val data = pendingBackup ?: return
        task({
            val bytes = data.encode().encodeToByteArray()
            writeDocument(uri, bytes.size.toLong()) { bytes.inputStream() }
        }) { notice = R.string.saved }
    }
    fun restore(uri: Uri) {
        task({
            val raw = requireNotNull(resolver.openInputStream(uri)).bufferedReader().use { it.readText() }
            store.restore(raw)
        }) { vault = it; notice = R.string.saved }
    }

    fun export(snapshot: Draft, destination: Uri? = null, deliver: (File) -> Unit) {
        if (!canExport(snapshot.hash, receipts, billing.pro)) {
            push(Screen.PRO)
            return
        }
        task({
            val folder = File(app.cacheDir, "share/${uid()}").apply { mkdirs() }
            val file = File(folder, "FormDock-signed.pdf")
            try {
                PdfFlattener.export(sources.original(snapshot.hash), snapshot, file)
                if (destination != null) {
                    writeDocument(destination, file.length()) { file.inputStream() }
                    folder.deleteRecursively()
                }
                file
            } catch (e: Exception) { folder.deleteRecursively(); throw e }
        }) { file ->
            if (destination != null) complete(snapshot) else deliver(file)
        }
    }

    fun complete(doc: Draft) {
        viewModelScope.launch {
            try {
                val fresh = withContext(worker) { store.record(Receipt(doc.hash)) != -1L }
                receipts = receipts + doc.hash
                val now = System.currentTimeMillis()
                requestReview = shouldReview(receipts.size, fresh, now, first, prefs.getLong("review",0),
                    notice == R.string.failed, screen == Screen.PRO)
                notice = R.string.saved
                if (screen == Screen.VERIFY && draft.hash == doc.hash) back()
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                notice = R.string.failed
            }
        }
    }
    override fun onCleared() {
        billing.close()
        worker.executor.execute { db.close() }
        worker.close()
    }
}
