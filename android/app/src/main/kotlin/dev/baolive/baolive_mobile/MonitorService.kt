package dev.baolive.baolive_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

/**
 * Keeps the Flutter isolate alive while the user is not looking at the app.
 *
 * Android freezes a backgrounded process after a few minutes of Doze, which
 * stopped the 12 s live poll and therefore the "开播了" notification. A silent
 * ongoing foreground service is the cheapest way to stay scheduled without
 * extra plugins: the Dart side still owns all the polling logic, this service
 * only holds the process awake.
 *
 * Service type: `dataSync` is capped at 6 hours per day on Android 15+
 * (API 35), so Android 14+ uses `specialUse` instead and declares
 * `android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE` in the manifest (required by
 * Play). Android 10–13 keeps `dataSync`, which has no such cap there.
 */
class MonitorService : Service() {
    companion object {
        const val CHANNEL_ID = "baolive_monitor"
        const val NOTIFICATION_ID = 0x6201
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_BODY = "body"

        /** Runs on API 34+. Written as a literal so it compiles on any compileSdk. */
        private const val FGS_TYPE_SPECIAL_USE = 1 shl 30 // 0x40000000
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val title = intent?.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() }
            ?: "biliLive 监控中"
        val body = intent?.getStringExtra(EXTRA_BODY) ?: ""
        val notification = buildNotification(title, body)
        try {
            when {
                Build.VERSION.SDK_INT >= 34 -> startForeground(
                    NOTIFICATION_ID,
                    notification,
                    FGS_TYPE_SPECIAL_USE
                )
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q -> startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                )
                else -> startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Throwable) {
            // If the platform refuses the foreground promotion (e.g. the OEM
            // banned it), fall back to a normal notification instead of dying.
            try {
                val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.notify(NOTIFICATION_ID, notification)
            } catch (_: Throwable) {
            }
            stopSelf()
            return START_NOT_STICKY
        }
        return START_STICKY
    }

    private fun buildNotification(title: String, body: String): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val pi = PendingIntent.getActivity(this, NOTIFICATION_ID, launchIntent, flags)

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_baolive)
            .setContentTitle(title)
            .setContentText(body)
            .setOngoing(true)
            .setShowWhen(false)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(pi)
            .build()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "后台监控",
                    NotificationManager.IMPORTANCE_MIN
                ).apply {
                    description = "保持 App 在后台继续检查开播（常驻通知，可静音）"
                    setShowBadge(false)
                }
                nm.createNotificationChannel(channel)
            }
        }
    }
}
