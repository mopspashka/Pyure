package com.pyure.player

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.widget.RemoteViews
import java.io.File
import kotlin.math.min

/**
 * Minimalist sharp-square 2×2 Android home screen widget showing the current
 * album artwork edge-to-edge and a slim progress bar along the bottom edge.
 * Tapping anywhere on the widget opens Pyure directly to the current song
 * without toggling playback.
 */
class PyureWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        if (appWidgetIds.isEmpty()) return
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val artworkPath = prefs.getString(KEY_ARTWORK_PATH, null)
        val positionMs = prefs.getLong(KEY_POSITION_MS, 0L)
        val durationMs = prefs.getLong(KEY_DURATION_MS, 0L)
        val views = buildFullViews(context, artworkPath, positionMs, durationMs)
        appWidgetManager.updateAppWidget(appWidgetIds, views)
    }

    companion object {
        const val ACTION_OPEN_NOW_PLAYING = "com.pyure.player.action.OPEN_NOW_PLAYING"
        const val EXTRA_OPEN_NOW_PLAYING = "open_now_playing"

        private const val PREFS_NAME = "pyure_home_widget"
        private const val KEY_ARTWORK_PATH = "artwork_path"
        private const val KEY_POSITION_MS = "position_ms"
        private const val KEY_DURATION_MS = "duration_ms"
        private const val MAX_ARTWORK_PX = 512
        private const val PROGRESS_MAX = 1000
        private const val CLICK_REQUEST_CODE = 4201

        private val bitmapLock = Any()
        private var cachedKey: String? = null
        private var cachedBitmap: Bitmap? = null

        fun updateFull(
            context: Context,
            artworkPath: String?,
            positionMs: Long,
            durationMs: Long,
        ) {
            try {
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putString(KEY_ARTWORK_PATH, artworkPath)
                    .putLong(KEY_POSITION_MS, positionMs.coerceAtLeast(0L))
                    .putLong(KEY_DURATION_MS, durationMs.coerceAtLeast(0L))
                    .apply()

                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, PyureWidgetProvider::class.java),
                )
                if (ids.isEmpty()) return

                val views = buildFullViews(context, artworkPath, positionMs, durationMs)
                manager.updateAppWidget(ids, views)
            } catch (_: Throwable) {}
        }

        fun updateProgressOnly(
            context: Context,
            positionMs: Long,
            durationMs: Long,
        ) {
            try {
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putLong(KEY_POSITION_MS, positionMs.coerceAtLeast(0L))
                    .putLong(KEY_DURATION_MS, durationMs.coerceAtLeast(0L))
                    .apply()

                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, PyureWidgetProvider::class.java),
                )
                if (ids.isEmpty()) return

                val views = RemoteViews(context.packageName, R.layout.widget_pyure_2x2)
                views.setProgressBar(
                    R.id.widget_progress,
                    PROGRESS_MAX,
                    computeProgressPermille(positionMs, durationMs),
                    false,
                )
                manager.partiallyUpdateAppWidget(ids, views)
            } catch (_: Throwable) {}
        }

        private fun computeProgressPermille(positionMs: Long, durationMs: Long): Int {
            if (durationMs <= 0L) return 0
            val clamped = positionMs.coerceIn(0L, durationMs)
            return ((clamped * PROGRESS_MAX.toLong()) / durationMs).toInt().coerceIn(0, PROGRESS_MAX)
        }

        private fun buildFullViews(
            context: Context,
            artworkPath: String?,
            positionMs: Long,
            durationMs: Long,
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_pyure_2x2)
            val bitmap = loadArtworkBitmap(context, artworkPath)
            if (bitmap != null) {
                views.setImageViewBitmap(R.id.widget_artwork, bitmap)
            } else {
                views.setImageViewResource(R.id.widget_artwork, R.drawable.splash_icon)
            }
            views.setProgressBar(
                R.id.widget_progress,
                PROGRESS_MAX,
                computeProgressPermille(positionMs, durationMs),
                false,
            )
            val clickIntent = buildClickPendingIntent(context)
            views.setOnClickPendingIntent(R.id.widget_root, clickIntent)
            views.setOnClickPendingIntent(R.id.widget_artwork, clickIntent)
            return views
        }

        private fun buildClickPendingIntent(context: Context): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                action = ACTION_OPEN_NOW_PLAYING
                putExtra(EXTRA_OPEN_NOW_PLAYING, true)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            return PendingIntent.getActivity(
                context,
                CLICK_REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun loadArtworkBitmap(context: Context, artworkPath: String?): Bitmap? {
            val key = if (artworkPath.isNullOrBlank()) "__default__" else artworkPath
            synchronized(bitmapLock) {
                if (cachedKey == key && cachedBitmap != null && !cachedBitmap!!.isRecycled) {
                    return cachedBitmap
                }
            }

            val decoded: Bitmap? = try {
                when {
                    !artworkPath.isNullOrBlank() && artworkPath.startsWith("asset:") -> {
                        val relPath = artworkPath.removePrefix("asset:").trimStart('/')
                        decodeAssetSquare(context, "flutter_assets/$relPath")
                    }

                    !artworkPath.isNullOrBlank() -> {
                        val file = File(artworkPath)
                        if (file.exists()) {
                            decodeFileSquare(file.absolutePath)
                        } else {
                            decodeAssetSquare(context, "flutter_assets/assets/images/app_icon.png")
                        }
                    }

                    else -> decodeAssetSquare(context, "flutter_assets/assets/images/app_icon.png")
                }
            } catch (_: Throwable) {
                null
            }

            if (decoded != null) {
                synchronized(bitmapLock) {
                    cachedKey = key
                    cachedBitmap = decoded
                }
            }
            return decoded
        }

        private fun decodeFileSquare(path: String): Bitmap? {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            val opts = BitmapFactory.Options().apply {
                inSampleSize = calculateInSampleSize(bounds.outWidth, bounds.outHeight)
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val raw = BitmapFactory.decodeFile(path, opts) ?: return null
            return cropAndScaleSquare(raw)
        }

        private fun decodeAssetSquare(context: Context, assetName: String): Bitmap? {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            context.assets.open(assetName).use { input ->
                BitmapFactory.decodeStream(input, null, bounds)
            }
            val opts = BitmapFactory.Options().apply {
                inSampleSize = calculateInSampleSize(bounds.outWidth, bounds.outHeight)
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val raw = context.assets.open(assetName).use { input ->
                BitmapFactory.decodeStream(input, null, opts)
            } ?: return null
            return cropAndScaleSquare(raw)
        }

        private fun calculateInSampleSize(width: Int, height: Int): Int {
            var sampleSize = 1
            if (width <= 0 || height <= 0) return sampleSize
            val maxDim = maxOf(width, height)
            while (maxDim / (sampleSize * 2) >= MAX_ARTWORK_PX) {
                sampleSize *= 2
            }
            return sampleSize
        }

        private fun cropAndScaleSquare(source: Bitmap): Bitmap {
            val side = min(source.width, source.height)
            if (side <= 0) return source
            val x = (source.width - side) / 2
            val y = (source.height - side) / 2
            val cropped = if (source.width != source.height) {
                Bitmap.createBitmap(source, x, y, side, side)
            } else {
                source
            }
            val scaled = if (cropped.width > MAX_ARTWORK_PX) {
                Bitmap.createScaledBitmap(cropped, MAX_ARTWORK_PX, MAX_ARTWORK_PX, true)
            } else {
                cropped
            }
            if (cropped !== source && cropped !== scaled) {
                cropped.recycle()
            }
            if (source !== scaled && source !== cropped) {
                source.recycle()
            }
            return scaled
        }
    }
}
