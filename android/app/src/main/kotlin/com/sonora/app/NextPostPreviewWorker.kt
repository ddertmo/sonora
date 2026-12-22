package com.sonora.app

import android.content.Context
import android.provider.Settings
import androidx.work.Worker
import androidx.work.WorkerParameters

/**
 * Lightweight periodic check for a new next-post preview while the app is closed.
 * Reads only the locally stored draft id + intended time (no tokens, no network)
 * and flags a floating message to be shown on the next app open if permitted.
 */
class NextPostPreviewWorker(
    context: Context,
    params: WorkerParameters,
) : Worker(context, params) {

    override fun doWork(): Result {
        val prefs = applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val draftId = prefs.getString(KEY_DRAFT_ID, "").orEmpty()
        if (draftId.isEmpty()) return Result.success()
        if (draftId == prefs.getString(KEY_LAST_SEEN_DRAFT_ID, "")) return Result.success()
        if (!Settings.canDrawOverlays(applicationContext)) return Result.success()

        prefs.edit()
            .putBoolean(KEY_PENDING_FLOAT, true)
            .putString(KEY_LAST_SEEN_DRAFT_ID, draftId)
            .apply()
        return Result.success()
    }

    companion object {
        const val PREFS_NAME = "next_post_preview"
        const val KEY_DRAFT_ID = "draft_id"
        const val KEY_INTENDED_AT_MS = "intended_at_ms"
        const val KEY_LAST_SEEN_DRAFT_ID = "last_seen_draft_id"
        const val KEY_PENDING_FLOAT = "pending_float"
    }
}
