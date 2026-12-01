package com.pyure.player

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.plugin.common.MethodChannel

/**
 * Заглушка моста обновлений для F-Droid сборки (обновления распространяются через F-Droid).
 */
object PlatformUpdaterBridge {
    fun register(
        activity: MainActivity,
        appContext: Context,
        channel: MethodChannel,
    ) {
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
                                "selfUpdateSupported" to false,
                            ),
                        )
                    } catch (e: Exception) {
                        result.error("APP_INFO_ERROR", e.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }
    }
}
