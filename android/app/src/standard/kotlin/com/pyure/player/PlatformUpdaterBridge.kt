package com.pyure.player

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.lang.ref.WeakReference
import java.util.concurrent.Executors

/**
 * Мост встроенного механизма самообновления из GitHub Releases для стандартной сборки.
 *
 * Использует официальный `PackageInstaller.Session` API вместо `ACTION_VIEW` + `FileProvider`,
 * чтобы:
 * 1) предварительно скопировать APK в `system_server` (без дедлоков при замене собственного процесса);
 * 2) очищать зависшие прошлые сессии установки (`abandonSession`);
 * 3) возвращать в Dart точный статус/код ошибки Android при сбое или отмене установки.
 */
object PlatformUpdaterBridge {
    private const val ACTION_INSTALL_COMMIT = "com.pyure.player.action.INSTALL_COMMIT"
    private const val COPY_BUFFER_BYTES = 64 * 1024

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var receiverRegistered = false
    private var activityRef: WeakReference<MainActivity>? = null
    private var appContextRef: WeakReference<Context>? = null
    private var channelRef: WeakReference<MethodChannel>? = null

    private val commitReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent?) {
            if (intent == null || intent.action != ACTION_INSTALL_COMMIT) return
            val status = intent.getIntExtra(
                PackageInstaller.EXTRA_STATUS,
                PackageInstaller.STATUS_FAILURE,
            )
            val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: ""

            when (status) {
                PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                    val confirmIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(Intent.EXTRA_INTENT)
                    }
                    if (confirmIntent != null) {
                        confirmIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        try {
                            val act = activityRef?.get()
                            if (act != null && !act.isFinishing && !act.isDestroyed) {
                                act.startActivity(confirmIntent)
                            } else {
                                context.applicationContext.startActivity(confirmIntent)
                            }
                        } catch (e: Throwable) {
                            emitInstallResult(
                                status = "failure",
                                code = PackageInstaller.STATUS_FAILURE,
                                message = e.message ?: "Failed to launch installer prompt",
                            )
                        }
                    } else {
                        emitInstallResult(
                            status = "failure",
                            code = PackageInstaller.STATUS_FAILURE,
                            message = "Missing installer confirmation intent",
                        )
                    }
                }

                PackageInstaller.STATUS_SUCCESS -> emitInstallResult(
                    status = "success",
                    code = status,
                    message = message,
                )

                PackageInstaller.STATUS_FAILURE_ABORTED -> emitInstallResult(
                    status = "aborted",
                    code = status,
                    message = message,
                )

                else -> emitInstallResult(
                    status = "failure",
                    code = status,
                    message = message,
                )
            }
        }
    }

    private fun emitInstallResult(status: String, code: Int, message: String) {
        mainHandler.post {
            try {
                channelRef?.get()?.invokeMethod(
                    "installResult",
                    mapOf(
                        "status" to status,
                        "code" to code,
                        "message" to message,
                    ),
                )
            } catch (_: Throwable) {}
        }
    }

    private fun ensureReceiverRegistered(appContext: Context) {
        if (receiverRegistered) return
        try {
            ContextCompat.registerReceiver(
                appContext,
                commitReceiver,
                IntentFilter(ACTION_INSTALL_COMMIT),
                ContextCompat.RECEIVER_NOT_EXPORTED,
            )
            receiverRegistered = true
        } catch (_: Throwable) {}
    }

    fun register(
        activity: MainActivity,
        appContext: Context,
        channel: MethodChannel,
    ) {
        activityRef = WeakReference(activity)
        appContextRef = WeakReference(appContext)
        channelRef = WeakReference(channel)
        ensureReceiverRegistered(appContext)

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppInfo" -> {
                    try {
                        val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            activity.packageManager.getPackageInfo(
                                activity.packageName,
                                PackageManager.PackageInfoFlags.of(0),
                            )
                        } else {
                            @Suppress("DEPRECATION")
                            activity.packageManager.getPackageInfo(activity.packageName, 0)
                        }
                        result.success(
                            mapOf(
                                "versionName" to (pkgInfo.versionName ?: ""),
                                "versionCode" to PackageInfoCompat.getLongVersionCode(pkgInfo),
                                "cacheDir" to appContext.cacheDir.absolutePath,
                                "selfUpdateSupported" to true,
                            ),
                        )
                    } catch (e: Exception) {
                        result.error("APP_INFO_ERROR", e.message, null)
                    }
                }

                "canRequestPackageInstalls" -> {
                    val allowed = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                        activity.packageManager.canRequestPackageInstalls()
                    result.success(allowed)
                }

                "openUnknownSourcesSettings" -> {
                    openManageUnknownAppSources(activity)
                    result.success(true)
                }

                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing APK path", null)
                        return@setMethodCallHandler
                    }
                    val apkFile = File(path)
                    if (!apkFile.isFile) {
                        result.error("FILE_NOT_FOUND", "APK file not found: $path", null)
                        return@setMethodCallHandler
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !activity.packageManager.canRequestPackageInstalls()
                    ) {
                        openManageUnknownAppSources(activity)
                        result.success("needs_permission")
                        return@setMethodCallHandler
                    }
                    startPackageInstallerSession(appContext, apkFile, result)
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun startPackageInstallerSession(
        appContext: Context,
        apkFile: File,
        result: MethodChannel.Result,
    ) {
        ensureReceiverRegistered(appContext)
        executor.execute {
            val packageInstaller = appContext.packageManager.packageInstaller
            var sessionId = -1
            var session: PackageInstaller.Session? = null
            try {
                // Очищаем зависшие прошлые сессии установки от нашего приложения.
                try {
                    for (info in packageInstaller.mySessions) {
                        try {
                            packageInstaller.abandonSession(info.sessionId)
                        } catch (_: Throwable) {}
                    }
                } catch (_: Throwable) {}

                val totalBytes = apkFile.length()
                val params = PackageInstaller.SessionParams(
                    PackageInstaller.SessionParams.MODE_FULL_INSTALL,
                ).apply {
                    setAppPackageName(appContext.packageName)
                    setSize(totalBytes)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED)
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        setPackageSource(PackageInstaller.PACKAGE_SOURCE_OTHER)
                    }
                }

                sessionId = packageInstaller.createSession(params)
                session = packageInstaller.openSession(sessionId)

                session.openWrite("base.apk", 0L, totalBytes).use { out ->
                    FileInputStream(apkFile).use { input ->
                        val buffer = ByteArray(COPY_BUFFER_BYTES)
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            out.write(buffer, 0, read)
                        }
                    }
                    session.fsync(out)
                }

                val commitIntent = Intent(ACTION_INSTALL_COMMIT).setPackage(appContext.packageName)
                val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val pendingIntent = PendingIntent.getBroadcast(
                    appContext,
                    sessionId,
                    commitIntent,
                    piFlags,
                )

                session.commit(pendingIntent.intentSender)
                session.close()
                session = null

                mainHandler.post {
                    result.success("started")
                }
            } catch (e: Throwable) {
                try {
                    session?.close()
                } catch (_: Throwable) {}
                if (sessionId >= 0) {
                    try {
                        packageInstaller.abandonSession(sessionId)
                    } catch (_: Throwable) {}
                }
                val msg = e.message ?: "PackageInstaller session failed"
                mainHandler.post {
                    result.error("INSTALL_ERROR", msg, null)
                }
            }
        }
    }

    private fun openManageUnknownAppSources(activity: MainActivity) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val intent = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:${activity.packageName}"),
        ).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        activity.startActivity(intent)
    }
}
