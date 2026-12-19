package dev.baolive.baolive_mobile

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Rational
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "dev.baolive/native"
    private val notifyChannelId = "baolive_alerts"
    private var methodChannel: MethodChannel? = null
    private var initialSharedText: String? = null
    private var initialNotifyRoute: String? = null
    private var autoPipEnabled: Boolean = false
    private var pipRatio: Rational = Rational(16, 9)

    /// PiP only accepts ratios between 1:2.39 and 2.39:1.
    private fun ratioFrom(w: Int?, h: Int?): Rational {
        if (w == null || h == null || w <= 0 || h <= 0) return Rational(16, 9)
        val r = w.toDouble() / h.toDouble()
        return when {
            r > 2.39 -> Rational(239, 100)
            r < 1 / 2.39 -> Rational(100, 239)
            else -> Rational(w, h)
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        methodChannel?.invokeMethod("onPipChanged", isInPictureInPictureMode)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ensureNotificationChannel()
        captureIntent(intent, isInitial = true)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureIntent(intent, isInitial = false)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "consumeInitialSharedText" -> {
                    val v = initialSharedText
                    initialSharedText = null
                    result.success(v)
                }
                "consumeInitialNotifyRoute" -> {
                    val v = initialNotifyRoute
                    initialNotifyRoute = null
                    result.success(v)
                }
                "enterPiP" -> {
                    pipRatio = ratioFrom(call.argument<Int>("w"), call.argument<Int>("h"))
                    result.success(enterSystemPip())
                }
                "setAutoPiP" -> {
                    autoPipEnabled = call.argument<Boolean>("enabled") ?: false
                    pipRatio = ratioFrom(call.argument<Int>("w"), call.argument<Int>("h"))
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        setPictureInPictureParams(
                            PictureInPictureParams.Builder()
                                .setAspectRatio(pipRatio)
                                .setAutoEnterEnabled(autoPipEnabled)
                                .setSeamlessResizeEnabled(true)
                                .build()
                        )
                    }
                    result.success(true)
                }
                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
                            1001
                        )
                    }
                    result.success(true)
                }
                "showAlertNotification" -> {
                    val id = call.argument<Int>("id") ?: 1
                    val title = call.argument<String>("title") ?: "biliLive 监控"
                    val body = call.argument<String>("body") ?: ""
                    val route = call.argument<String>("route") ?: ""
                    postSystemNotification(id, title, body, route)
                    result.success(true)
                }
                "getCacheDirPath" -> {
                    result.success(cacheDir.absolutePath)
                }
                "installApk" -> {
                    val filePath = call.argument<String>("path") ?: ""
                    result.success(launchApkInstaller(filePath))
                }
                "startMonitorService" -> {
                    val title = call.argument<String>("title") ?: "biliLive 监控中"
                    val body = call.argument<String>("body") ?: ""
                    result.success(startMonitorService(title, body))
                }
                "stopMonitorService" -> {
                    result.success(stopMonitorService())
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (autoPipEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            enterSystemPip()
        }
    }

    private fun startMonitorService(title: String, body: String): Boolean {
        return try {
            val intent = Intent(this, MonitorService::class.java).apply {
                putExtra("title", title)
                putExtra("body", body)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun stopMonitorService(): Boolean {
        return try {
            stopService(Intent(this, MonitorService::class.java))
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun launchApkInstaller(filePath: String): Boolean {
        return try {
            val file = File(filePath)
            if (!file.exists()) return false
            val uri: Uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                FileProvider.getUriForFile(this, "${packageName}.fileprovider", file)
            } else {
                Uri.fromFile(file)
            }
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun enterSystemPip(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            return try {
                val builder = PictureInPictureParams.Builder()
                    .setAspectRatio(pipRatio)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    builder.setAutoEnterEnabled(autoPipEnabled)
                    builder.setSeamlessResizeEnabled(true)
                }
                enterPictureInPictureMode(builder.build())
            } catch (_: Throwable) {
                false
            }
        }
        return false
    }

    private fun captureIntent(intent: Intent?, isInitial: Boolean) {
        if (intent == null) return
        if (intent.action == Intent.ACTION_SEND && intent.type?.startsWith("text/") == true) {
            val shared = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
            if (!shared.isNullOrEmpty()) {
                if (isInitial && methodChannel == null) {
                    initialSharedText = shared
                } else {
                    methodChannel?.invokeMethod("onSharedText", shared)
                }
            }
        }
        val route = intent.getStringExtra("baolive_route")?.trim()
        if (!route.isNullOrEmpty()) {
            if (isInitial && methodChannel == null) {
                initialNotifyRoute = route
            } else {
                methodChannel?.invokeMethod("onNotificationRoute", route)
            }
        }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val ch = NotificationChannel(
                notifyChannelId,
                "开播与异常提醒",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "主播开播、上传异常、空间不足与账号续期提醒"
            }
            nm.createNotificationChannel(ch)
        }
    }

    private fun postSystemNotification(id: Int, title: String, body: String, route: String) {
        try {
            val launchIntent = Intent(this, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                putExtra("baolive_route", route)
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
            val pi = PendingIntent.getActivity(this, id, launchIntent, flags)

            val notification = NotificationCompat.Builder(this, notifyChannelId)
                .setSmallIcon(R.drawable.ic_stat_baolive)
                .setContentTitle(title)
                .setContentText(body)
                .setAutoCancel(true)
                .setContentIntent(pi)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .build()

            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(id, notification)
        } catch (_: Throwable) {
        }
    }
}
