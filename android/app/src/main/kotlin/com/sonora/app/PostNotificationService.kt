package com.sonora.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.TextView

/**
 * Shows a brief floating confirmation when a post goes live.
 *
 * The foreground notification lasts only as long as the floating message
 * (8 seconds) so the app never leaves an always-on-top window behind.
 */
class PostNotificationService : Service() {

    companion object {
        const val CHANNEL_ID = "sonora_post_updates"
        const val NOTIFICATION_ID = 4301

        const val EXTRA_TITLE = "title"
        const val EXTRA_TEXT = "text"
        const val DEFAULT_TITLE = "Post published to Facebook"

        private const val OVERLAY_DURATION_MS = 8000L
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var overlayView: TextView? = null
    private var windowManager: WindowManager? = null

    private val dismissRunnable = Runnable { dismiss() }

    override fun onCreate() {
        super.onCreate()
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() }
            ?: DEFAULT_TITLE
        val text = intent?.getStringExtra(EXTRA_TEXT)?.trim().orEmpty()

        if (!showNotification(title, text)) {
            stopSelf()
            return START_NOT_STICKY
        }
        showOverlay(title, text)

        mainHandler.removeCallbacks(dismissRunnable)
        mainHandler.postDelayed(dismissRunnable, OVERLAY_DURATION_MS)
        return START_NOT_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun showNotification(title: String, text: String): Boolean {
        val notification = buildNotification(title, text)
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            true
        } catch (_: Throwable) {
            // Missing POST_NOTIFICATIONS or FGS restrictions: never crash.
            false
        }
    }

    private fun buildNotification(title: String, text: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPending = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setContentTitle(title)
            .setContentText(text.ifBlank { title })
            .setSmallIcon(applicationInfo.icon)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openPending)
            .build()
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Post updates",
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = "Confirmation when a post goes live"
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun showOverlay(title: String, text: String) {
        if (!Settings.canDrawOverlays(this)) {
            removeOverlay()
            return
        }
        try {
            val manager = applicationContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager
            windowManager = manager
            val existing = overlayView
            if (existing != null) {
                existing.text = listOf(title, text).filter { it.isNotEmpty() }.joinToString("\n")
                return
            }

            val density = resources.displayMetrics.density
            val view = TextView(applicationContext).apply {
                this.text = listOf(title, text).filter { it.isNotEmpty() }.joinToString("\n")
                setTextColor(Color.rgb(0xF5, 0xF5, 0xF7))
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
                maxLines = 2
                setPadding(
                    (16 * density).toInt(),
                    (12 * density).toInt(),
                    (16 * density).toInt(),
                    (12 * density).toInt(),
                )
                background = GradientDrawable().apply {
                    shape = GradientDrawable.RECTANGLE
                    setColor(Color.argb(230, 0x15, 0x15, 0x1D))
                    cornerRadius = 14 * density
                }
                setOnClickListener { dismiss() }
            }

            val params = WindowManager.LayoutParams(
                WindowManager.LayoutParams.WRAP_CONTENT,
                WindowManager.LayoutParams.WRAP_CONTENT,
                windowType(),
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
                PixelFormat.TRANSLUCENT,
            ).apply {
                gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL
                y = (48 * density).toInt()
            }
            manager.addView(view, params)
            overlayView = view
        } catch (_: Throwable) {
            // Overlay is best-effort; the notification still confirms the post.
            removeOverlay()
        }
    }

    @Suppress("DEPRECATION")
    private fun windowType(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            WindowManager.LayoutParams.TYPE_SYSTEM_ALERT
        }

    private fun removeOverlay() {
        val view = overlayView ?: return
        overlayView = null
        try {
            (windowManager ?: applicationContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager)
                .removeView(view)
        } catch (_: Throwable) {
            // Already detached.
        }
        windowManager = null
    }

    private fun dismiss() {
        mainHandler.removeCallbacks(dismissRunnable)
        removeOverlay()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(dismissRunnable)
        removeOverlay()
        super.onDestroy()
    }
}
