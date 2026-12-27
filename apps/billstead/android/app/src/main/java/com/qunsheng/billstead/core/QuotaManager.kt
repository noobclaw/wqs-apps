package com.qunsheng.billstead.core

import android.content.SharedPreferences

class QuotaManager(private val prefs: SharedPreferences) {
    val used: Set<String> get() = prefs.getStringSet("exported", emptySet()).orEmpty().toSet()
    fun allowed(id: String, pro: Boolean): Boolean {
        val recorded = used
        if (pro || id in recorded) return true
        val reserved = pendingPrints().map { it.document }.toSet() - recorded
        return id in reserved || recorded.size + reserved.size < LIMIT
    }

    data class PendingPrint(val job: String, val document: String, val file: String)

    fun trackPrint(job: String, document: String, file: String) {
        prefs.edit().putString("printDoc:$job", document).putString("printFile:$job", file).apply()
    }

    fun pendingPrints(): List<PendingPrint> {
        val all = prefs.all
        val jobs = all.keys.filter { it.startsWith("printDoc:") }.map { it.removePrefix("printDoc:") }
        val pending = jobs.mapNotNull { job ->
            val document = all["printDoc:$job"] as? String ?: return@mapNotNull null
            val file = all["printFile:$job"] as? String ?: return@mapNotNull null
            PendingPrint(job, document, file)
        }
        // Finish any single-job reservation left by the previous version.
        val legacy = all["print"] as? String ?: return pending
        val document = all["printDoc"] as? String ?: return pending
        return pending + PendingPrint(legacy, document, all["printFile"] as? String ?: "")
    }

    fun releasePrint(job: String) {
        val edit = prefs.edit().remove("printDoc:$job").remove("printFile:$job")
        if (prefs.getString("print",null) == job) edit.remove("print").remove("printDoc").remove("printFile")
        edit.apply()
    }

    // Called only for a completed save, chooser selection or completed print job.
    fun complete(id: String): Boolean = synchronized(lock) {
        val prior = used
        id !in prior && prefs.edit().putStringSet("exported", prior + id).commit()
    }

    fun merge(ids: Set<String>) = synchronized(lock) {
        check(prefs.edit().putStringSet("exported", used + ids).commit())
    }

    companion object {
        const val LIMIT = 3
        private val lock = Any()
    }
}
