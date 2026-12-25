package com.qunsheng.billstead.core

import android.app.Activity
import android.content.SharedPreferences
import com.google.android.play.core.review.ReviewManagerFactory

class ReviewPromptManager(private val prefs: SharedPreferences, private val now: () -> Long = System::currentTimeMillis) {
    init {
        if (!prefs.contains("first")) prefs.edit().putLong("first", now()).apply()
    }

    fun suppress() = prefs.edit().putLong("blocked", now()).apply()

    fun eligible(exports: Int, firstPaid: Boolean, blocked: Boolean = false): Boolean {
        val t = now()
        val age = t - prefs.getLong("first", t)
        return !blocked && age >= GUARD &&
            t - prefs.getLong("blocked", -GUARD) >= GUARD &&
            t - prefs.getLong("last", -COOLDOWN) >= COOLDOWN &&
            (exports == 2 || (firstPaid && age >= 3 * DAY))
    }

    fun achievement(activity: Activity, exports: Int = 0, paid: Boolean = false, blocked: () -> Boolean) {
        val first = paid && !prefs.getBoolean("paid", false)
        if (paid) prefs.edit().putBoolean("paid", true).apply()
        if (!eligible(exports, first, blocked())) return
        val manager = ReviewManagerFactory.create(activity)
        manager.requestReviewFlow().addOnSuccessListener(activity) { info ->
            if (eligible(exports, first, blocked()) && !activity.isFinishing && !activity.isDestroyed) {
                prefs.edit().putLong("last", now()).apply()
                manager.launchReviewFlow(activity, info)
            }
        }
    }

    companion object {
        const val DAY = 86_400_000L
        const val GUARD = 300_000L
        const val COOLDOWN = 30 * DAY
    }
}
