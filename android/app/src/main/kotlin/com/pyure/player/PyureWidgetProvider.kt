package com.pyure.player

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.os.Build
import android.os.Bundle
import android.widget.RemoteViews
import java.io.File
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * Minimalist 2×2 Android home screen widget that renders an exact 1:1
 * sharp-square album cover (90° corners, never clipped by Pixel / GrapheneOS
 * Launcher3 rounded widget masks) plus a matching-width progress bar with a
 * clean transparent gap underneath.
 *
 * Resizing/squeezing the widget automatically recomputes the largest safe
 * 1:1 square that stays completely inside the launcher's rounded clip region.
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
        for (widgetId in appWidgetIds) {
            pushWidgetUpdate(
                context = context,
                appWidgetManager = appWidgetManager,
                widgetId = widgetId,
                options = appWidgetManager.getAppWidgetOptions(widgetId),
                artworkPath = artworkPath,
                positionMs = positionMs,
                durationMs = durationMs,
            )
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val artworkPath = prefs.getString(KEY_ARTWORK_PATH, null)
        val positionMs = prefs.getLong(KEY_POSITION_MS, 0L)
        val durationMs = prefs.getLong(KEY_DURATION_MS, 0L)
        pushWidgetUpdate(
            context = context,
            appWidgetManager = appWidgetManager,
            widgetId = appWidgetId,
            options = newOptions,
            artworkPath = artworkPath,
            positionMs = positionMs,
            durationMs = durationMs,
        )
    }

    companion object {
        const val ACTION_OPEN_NOW_PLAYING = "com.pyure.player.action.OPEN_NOW_PLAYING"
        const val EXTRA_OPEN_NOW_PLAYING = "open_now_playing"

        private const val PREFS_NAME = "pyure_home_widget"
        private const val KEY_ARTWORK_PATH = "artwork_path"
        private const val KEY_POSITION_MS = "position_ms"
        private const val KEY_DURATION_MS = "duration_ms"
        private const val MAX_ARTWORK_PX = 1440
        private const val MIN_HD_CANVAS_PX = 840f
        private const val MAX_HD_CANVAS_PX = 1080f
        private const val MAX_CANVAS_AREA_PX = 1_200_000f
        private const val FALLBACK_CANVAS_PX = 480f
        private const val DEFAULT_WIDTH_DP = 160f
        private const val DEFAULT_HEIGHT_DP = 185f
        private const val BAR_GAP_DP = 6f
        private const val BAR_HEIGHT_DP = 4f
        private const val CORNER_SAFETY_DP = 1.5f
        private const val VERTICAL_UP_SHIFT_FRACTION = 0.06f
        private const val MIN_UP_SHIFT_DP = 6f
        private const val MAX_UP_SHIFT_DP = 16f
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

                renderAllWidgets(context, artworkPath, positionMs, durationMs)
            } catch (_: Throwable) {}
        }

        fun updateProgressOnly(
            context: Context,
            positionMs: Long,
            durationMs: Long,
        ) {
            try {
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                prefs.edit()
                    .putLong(KEY_POSITION_MS, positionMs.coerceAtLeast(0L))
                    .putLong(KEY_DURATION_MS, durationMs.coerceAtLeast(0L))
                    .apply()

                val artworkPath = prefs.getString(KEY_ARTWORK_PATH, null)
                renderAllWidgets(context, artworkPath, positionMs, durationMs)
            } catch (_: Throwable) {}
        }

        private fun renderAllWidgets(
            context: Context,
            artworkPath: String?,
            positionMs: Long,
            durationMs: Long,
        ) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                ComponentName(context, PyureWidgetProvider::class.java),
            )
            if (ids.isEmpty()) return
            for (widgetId in ids) {
                pushWidgetUpdate(
                    context = context,
                    appWidgetManager = manager,
                    widgetId = widgetId,
                    options = manager.getAppWidgetOptions(widgetId),
                    artworkPath = artworkPath,
                    positionMs = positionMs,
                    durationMs = durationMs,
                )
            }
        }

        private fun pushWidgetUpdate(
            context: Context,
            appWidgetManager: AppWidgetManager,
            widgetId: Int,
            options: Bundle?,
            artworkPath: String?,
            positionMs: Long,
            durationMs: Long,
        ) {
            try {
                val views = buildViewsForWidget(
                    context = context,
                    options = options,
                    artworkPath = artworkPath,
                    positionMs = positionMs,
                    durationMs = durationMs,
                    maxCanvasOverridePx = null,
                )
                appWidgetManager.updateAppWidget(widgetId, views)
            } catch (_: RuntimeException) {
                val fallbackViews = buildViewsForWidget(
                    context = context,
                    options = options,
                    artworkPath = artworkPath,
                    positionMs = positionMs,
                    durationMs = durationMs,
                    maxCanvasOverridePx = FALLBACK_CANVAS_PX,
                )
                appWidgetManager.updateAppWidget(widgetId, fallbackViews)
            }
        }

        private fun buildViewsForWidget(
            context: Context,
            options: Bundle?,
            artworkPath: String?,
            positionMs: Long,
            durationMs: Long,
            maxCanvasOverridePx: Float?,
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_pyure_2x2)
            val (widthDp, heightDp) = resolveWidgetSizeDp(context, options)
            val cornerRadiusDp = resolveLauncherCornerRadiusDp(context)
            val density = context.resources.displayMetrics.density.coerceAtLeast(1f)
            val fraction = if (durationMs > 0L) {
                (positionMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f)
            } else {
                0f
            }

            val artwork = loadArtworkBitmap(context, artworkPath)
            val canvasBitmap = renderSharpSquareCanvas(
                widthDp = widthDp,
                heightDp = heightDp,
                cornerRadiusDp = cornerRadiusDp,
                density = density,
                artwork = artwork,
                progressFraction = fraction,
                maxCanvasOverridePx = maxCanvasOverridePx,
            )
            views.setImageViewBitmap(R.id.widget_canvas, canvasBitmap)

            val clickIntent = buildClickPendingIntent(context)
            views.setOnClickPendingIntent(R.id.widget_root, clickIntent)
            views.setOnClickPendingIntent(R.id.widget_canvas, clickIntent)
            return views
        }

        private fun resolveWidgetSizeDp(
            context: Context,
            options: Bundle?,
        ): Pair<Float, Float> {
            val isLandscape = context.resources.configuration.orientation ==
                Configuration.ORIENTATION_LANDSCAPE
            val minW = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) ?: 0
            val maxW = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH) ?: 0
            val minH = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT) ?: 0
            val maxH = options?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT) ?: 0

            val rawW = if (isLandscape) maxW else minW
            val rawH = if (isLandscape) minH else maxH

            val w = if (rawW > 0) rawW.toFloat() else DEFAULT_WIDTH_DP
            val h = if (rawH > 0) rawH.toFloat() else DEFAULT_HEIGHT_DP
            return w to h
        }

        private fun resolveLauncherCornerRadiusDp(context: Context): Float {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return 0f
            val density = context.resources.displayMetrics.density.coerceAtLeast(1f)
            val sysRadiusDp = try {
                context.resources.getDimension(
                    android.R.dimen.system_app_widget_background_radius,
                ) / density
            } catch (_: Throwable) {
                26f
            }
            // Guarantee full clearance inside Pixel / GrapheneOS Launcher3 rounded clip arcs.
            return maxOf(sysRadiusDp, 24f).coerceAtMost(32f)
        }

        private fun computeUpShiftDp(heightDp: Float): Float {
            return (heightDp * VERTICAL_UP_SHIFT_FRACTION).coerceIn(
                MIN_UP_SHIFT_DP,
                MAX_UP_SHIFT_DP,
            )
        }

        /**
         * Returns the largest 1:1 square side length (in dp) such that the stacked
         * `[square cover] + [gap] + [progress bar]`, shifted slightly upward to sit
         * cleanly above center, stays completely inside the launcher's rounded-rectangle
         * clip mask without clipping any 90° corner.
         */
        private fun computeSafeSquareSideDp(
            widthDp: Float,
            heightDp: Float,
            cornerRadiusDp: Float,
            gapDp: Float = BAR_GAP_DP,
            barHeightDp: Float = BAR_HEIGHT_DP,
        ): Float {
            val maxS = minOf(widthDp, heightDp - gapDp - barHeightDp).coerceAtLeast(24f)
            if (cornerRadiusDp <= 0f) return maxS

            val shiftDp = computeUpShiftDp(heightDp)
            val safeR = (cornerRadiusDp - CORNER_SAFETY_DP).coerceAtLeast(1f)

            fun clearsCorner(marginX: Float, marginY: Float): Boolean {
                if (marginX >= cornerRadiusDp || marginY >= cornerRadiusDp) return true
                val rx = cornerRadiusDp - marginX
                val ry = cornerRadiusDp - marginY
                return rx * rx + ry * ry <= safeR * safeR
            }

            fun fitsInsideRoundedBox(side: Float): Boolean {
                val totalH = side + gapDp + barHeightDp
                val dx = (widthDp - side) / 2f
                val topDp = ((heightDp - totalH) / 2f - shiftDp).coerceAtLeast(0f)
                val bottomMarginDp = (heightDp - (topDp + totalH)).coerceAtLeast(0f)
                return clearsCorner(dx, topDp) && clearsCorner(dx, bottomMarginDp)
            }

            if (fitsInsideRoundedBox(maxS)) return maxS

            var lo = 24f
            var hi = maxS
            repeat(22) {
                val mid = (lo + hi) / 2f
                if (fitsInsideRoundedBox(mid)) {
                    lo = mid
                } else {
                    hi = mid
                }
            }
            return lo
        }

        /**
         * Returns the highest safe Y offset (in dp) where the top two 90° corners
         * of a horizontally centered square remain completely inside the launcher's
         * rounded-rectangle clip mask.
         */
        private fun computeMinSafeTopDp(
            widthDp: Float,
            sideDp: Float,
            cornerRadiusDp: Float,
        ): Float {
            if (cornerRadiusDp <= 0f) return 0f
            val dx = (widthDp - sideDp) / 2f
            if (dx >= cornerRadiusDp) return 0f
            val safeR = (cornerRadiusDp - CORNER_SAFETY_DP).coerceAtLeast(1f)
            val rx = (cornerRadiusDp - dx).coerceAtLeast(0f)
            if (rx >= safeR) return cornerRadiusDp
            val ry = sqrt((safeR * safeR - rx * rx).coerceAtLeast(0f))
            return (cornerRadiusDp - ry).coerceAtLeast(0f)
        }

        private fun renderSharpSquareCanvas(
            widthDp: Float,
            heightDp: Float,
            cornerRadiusDp: Float,
            density: Float,
            artwork: Bitmap?,
            progressFraction: Float,
            maxCanvasOverridePx: Float? = null,
        ): Bitmap {
            val sideDp = computeSafeSquareSideDp(widthDp, heightDp, cornerRadiusDp)
            val maxDimDp = maxOf(widthDp, heightDp).coerceAtLeast(1f)
            val desiredScale = if (maxCanvasOverridePx != null) {
                maxCanvasOverridePx / maxDimDp
            } else {
                maxOf(density * 1.5f, MIN_HD_CANVAS_PX / maxDimDp)
                    .coerceAtMost(MAX_HD_CANVAS_PX / maxDimDp)
            }
            val areaPx = (widthDp * desiredScale) * (heightDp * desiredScale)
            val scale = if (areaPx > MAX_CANVAS_AREA_PX) {
                desiredScale * sqrt(MAX_CANVAS_AREA_PX / areaPx)
            } else {
                desiredScale
            }
            val bmpW = (widthDp * scale).roundToInt().coerceAtLeast(64)
            val bmpH = (heightDp * scale).roundToInt().coerceAtLeast(64)

            val output = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(output)

            val sidePx = (sideDp * scale).roundToInt().coerceAtLeast(1).toFloat()
            val gapPx = BAR_GAP_DP * scale
            val barPx = maxOf(BAR_HEIGHT_DP * scale, 4f)
            val totalHeightDp = sideDp + BAR_GAP_DP + BAR_HEIGHT_DP
            val centeredTopDp = (heightDp - totalHeightDp) / 2f
            val shiftDp = computeUpShiftDp(heightDp)
            val minTopDp = computeMinSafeTopDp(widthDp, sideDp, cornerRadiusDp)
            val topDp = (centeredTopDp - shiftDp).coerceAtLeast(minTopDp).coerceAtLeast(0f)
            val left = ((bmpW - sidePx) / 2f).roundToInt().toFloat()
            val top = (topDp * scale).roundToInt().toFloat()

            val coverRect = RectF(left, top, left + sidePx, top + sidePx)
            if (artwork != null && !artwork.isRecycled) {
                val targetSide = sidePx.roundToInt().coerceAtLeast(1)
                val crisp = scaleSquareCrisply(artwork, targetSide)
                val imagePaint = Paint(
                    Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG,
                )
                canvas.drawBitmap(crisp, null, coverRect, imagePaint)
                if (crisp !== artwork) {
                    crisp.recycle()
                }
            } else {
                val placeholderPaint = Paint().apply {
                    color = Color.parseColor("#141417")
                    style = Paint.Style.FILL
                }
                canvas.drawRect(coverRect, placeholderPaint)
            }

            val barTop = top + sidePx + gapPx
            val barBottom = barTop + barPx
            val trackPaint = Paint().apply {
                color = Color.parseColor("#303036")
                style = Paint.Style.FILL
                isAntiAlias = false
            }
            canvas.drawRect(left, barTop, left + sidePx, barBottom, trackPaint)

            val clamped = progressFraction.coerceIn(0f, 1f)
            if (clamped > 0f) {
                val fillPaint = Paint().apply {
                    color = Color.parseColor("#E4E4E7")
                    style = Paint.Style.FILL
                    isAntiAlias = false
                }
                canvas.drawRect(
                    left,
                    barTop,
                    left + sidePx * clamped,
                    barBottom,
                    fillPaint,
                )
            }

            return output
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

        private fun scaleSquareCrisply(source: Bitmap, targetSidePx: Int): Bitmap {
            if (targetSidePx <= 0 || source.width == targetSidePx && source.height == targetSidePx) {
                return source
            }
            var current = source
            while (current.width > targetSidePx * 2 && current.height > targetSidePx * 2) {
                val nextW = (current.width / 2).coerceAtLeast(targetSidePx)
                val nextH = (current.height / 2).coerceAtLeast(targetSidePx)
                val next = Bitmap.createScaledBitmap(current, nextW, nextH, true)
                if (current !== source) {
                    current.recycle()
                }
                current = next
            }
            val finalBmp = Bitmap.createScaledBitmap(current, targetSidePx, targetSidePx, true)
            if (current !== source && current !== finalBmp) {
                current.recycle()
            }
            return finalBmp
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
                scaleSquareCrisply(cropped, MAX_ARTWORK_PX)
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
