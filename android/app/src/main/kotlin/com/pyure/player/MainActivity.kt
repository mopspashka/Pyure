package com.pyure.player

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.Process
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.system.exitProcess

class MainActivity : AudioServiceActivity() {
    private var homeWidgetChannel: MethodChannel? = null
    private var pendingOpenNowPlaying = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (isOpenNowPlayingIntent(intent)) {
            pendingOpenNowPlaying = true
        }
        requestNotificationPermissionOnceIfNeeded()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (isOpenNowPlayingIntent(intent)) {
            val ch = homeWidgetChannel
            if (ch != null) {
                ch.invokeMethod("openNowPlaying", null)
            } else {
                pendingOpenNowPlaying = true
            }
        }
    }

    private fun isOpenNowPlayingIntent(intent: Intent?): Boolean {
        return intent?.action == PyureWidgetProvider.ACTION_OPEN_NOW_PLAYING ||
            intent?.getBooleanExtra(PyureWidgetProvider.EXTRA_OPEN_NOW_PLAYING, false) == true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val appContext = applicationContext
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            BACKGROUND_SCAN_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "startScan" -> {
                    val folderName = call.argument<String>("folderName")
                    ScanForegroundService.start(appContext, folderName)
                    result.success(true)
                }

                "updateScanProgress" -> {
                    val processed = call.argument<Int>("processed") ?: 0
                    val total = call.argument<Int>("total") ?: 0
                    val fileName = call.argument<String>("fileName")
                    ScanForegroundService.updateProgress(
                        appContext,
                        processed,
                        total,
                        fileName,
                    )
                    result.success(null)
                }

                "stopScan" -> {
                    ScanForegroundService.stop(appContext)
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }

        val updaterChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            APP_UPDATER_CHANNEL,
        )
        PlatformUpdaterBridge.register(this, appContext, updaterChannel)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            MEDIA_SESSION_FIX_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "install" -> result.success(MediaSessionHeadsetFix.install(appContext))
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            APP_LIFECYCLE_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "closeApp" -> {
                    try {
                        ScanForegroundService.stop(appContext)
                    } catch (_: Throwable) {}
                    try {
                        val serviceClass = Class.forName("com.ryanheise.audioservice.AudioService")
                        appContext.stopService(Intent(appContext, serviceClass))
                    } catch (_: Throwable) {}
                    try {
                        val nm = appContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                        nm?.cancelAll()
                    } catch (_: Throwable) {}
                    result.success(true)
                    try {
                        finishAndRemoveTask()
                    } catch (_: Throwable) {
                        finish()
                    }
                    Handler(Looper.getMainLooper()).postDelayed(
                        {
                            Process.killProcess(Process.myPid())
                            exitProcess(0)
                        },
                        150L,
                    )
                }

                else -> result.notImplemented()
            }
        }

        val widgetChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            HOME_WIDGET_CHANNEL,
        )
        homeWidgetChannel = widgetChannel
        widgetChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "updateTrack" -> {
                    val artworkPath = call.argument<String>("artworkPath")
                    val positionMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
                    val durationMs = call.argument<Number>("durationMs")?.toLong() ?: 0L
                    PyureWidgetProvider.updateFull(appContext, artworkPath, positionMs, durationMs)
                    result.success(true)
                }

                "updateProgress" -> {
                    val positionMs = call.argument<Number>("positionMs")?.toLong() ?: 0L
                    val durationMs = call.argument<Number>("durationMs")?.toLong() ?: 0L
                    PyureWidgetProvider.updateProgressOnly(appContext, positionMs, durationMs)
                    result.success(true)
                }

                "consumePendingOpenNowPlaying" -> {
                    val pending = pendingOpenNowPlaying
                    pendingOpenNowPlaying = false
                    result.success(pending)
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun requestNotificationPermissionOnceIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
            return
        }
        val prefs = getSharedPreferences("pyure_android_prefs", Context.MODE_PRIVATE)
        if (prefs.getBoolean("asked_post_notifications", false)) return
        prefs.edit().putBoolean("asked_post_notifications", true).apply()
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
    }

    companion object {
        private const val BACKGROUND_SCAN_CHANNEL = "com.pyure.player/background_scan"
        private const val APP_UPDATER_CHANNEL = "com.pyure.player/app_updater"
        private const val MEDIA_SESSION_FIX_CHANNEL = "com.pyure.player/media_session_fix"
        private const val APP_LIFECYCLE_CHANNEL = "com.pyure.player/app_lifecycle"
        private const val HOME_WIDGET_CHANNEL = "com.pyure.player/home_widget"
    }
}
