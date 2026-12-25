package com.qunsheng.billstead.core

import android.content.SharedPreferences

class QuotaManager(private val prefs: SharedPreferences) {
    val used: Set<String> get() = prefs.getStringSet("exported", emptySet()).orEmpty().toSet()
    fun allowed(id: String, pro: Boolean): Boolean {
        val recorded = used
        if (pro || id in recorded) return true
        val printing = if (prefs.contains("print")) prefs.getString("printDoc",null) else null
        // Reserve the last slot while the spooler is active. Cancellation releases it.
        val reserved = if (printing != null && printing != id && printing !in recorded) 1 else 0
        return recorded.size + reserved < LIMIT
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
