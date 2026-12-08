package com.sonora.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.os.Build
import android.os.IBinder
import com.yausername.youtubedl_android.YoutubeDL

/**
 * Ongoing notification for the shared Dart job queue.
 *
 * The service is deliberately dumb: Dart drives start/update/stop, and the
 * Cancel action only asks the same yt-dlp process registry used by
 * MainActivity's cancelDownload handler to stop. Job completion still comes
 * from the Dart JobManager going idle.
 */
class SonoraJobService : Service() {

    companion object {
        const val CHANNEL_ID = "sonora_jobs"
        const val NOTIFICATION_ID = 4201

        const val ACTION_START = "com.sonora.app.jobs.START"
        const val ACTION_UPDATE = "com.sonora.app.jobs.UPDATE"
        const val ACTION_CANCEL = "com.sonora.app.jobs.CANCEL"

        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val EXTRA_PROGRESS = "progressPercent"
    }

    private var title = "Sonora job"
    private var text = "Working…"
    private var progressPercent = -1

    override fun onCreate() {
        super.onCreate()
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_CANCEL -> {
                cancelActiveJob()
                text = "Canceling…"
                showNotification(text)
                return START_NOT_STICKY
            }

            ACTION_START, ACTION_UPDATE, null -> {
                title = intent?.getStringExtra(EXTRA_TITLE) ?: title
                text = intent?.getStringExtra(EXTRA_TEXT) ?: text
                progressPercent = intent?.getIntExtra(EXTRA_PROGRESS, progressPercent)
                    ?: progressPercent
                showNotification(text)
            }
        }
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun cancelActiveJob() {
        val processId = SonoraEngineState.currentProcessId ?: return
        Thread {
            try {
                YoutubeDL.getInstance().destroyProcessById(processId)
            } catch (_: Throwable) {
                // The job may already have finished; Dart still receives the
                // normal completion/cancel error and stops the service.
            }
        }.start()
    }

    private fun showNotification(textOverride: String) {
        val notification = buildNotification(textOverride)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Throwable) {
            // Missing POST_NOTIFICATIONS/FGS permission: never crash the app
            // just because the progress notification could not be posted.
            stopSelf()
        }
    }

    private fun buildNotification(textOverride: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val cancelIntent = Intent(this, SonoraJobService::class.java).apply {
            action = ACTION_CANCEL
        }
        val cancelPending = PendingIntent.getService(
            this,
            1,
            cancelIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = Notification.Builder(this, CHANNEL_ID)
            .setContentTitle(title)
            .setContentText(textOverride)
            .setSmallIcon(applicationInfo.icon)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openPending)
            .addAction(
                Notification.Action.Builder(
                    Icon.createWithResource(this, android.R.drawable.ic_menu_view),
                    "Open",
                    openPending,
                ).build(),
            )
            .addAction(
                Notification.Action.Builder(
                    Icon.createWithResource(
                        this,
                        android.R.drawable.ic_menu_close_clear_cancel,
                    ),
                    "Cancel",
                    cancelPending,
                ).build(),
            )

        if (progressPercent in 0..100) {
            builder.setProgress(100, progressPercent, false)
        } else {
            builder.setProgress(0, 0, true)
        }
        return builder.build()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Download jobs",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Progress for Sonora downloads and conversions"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }
}
