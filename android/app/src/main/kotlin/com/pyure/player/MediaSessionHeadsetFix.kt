package com.pyure.player

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.support.v4.media.MediaDescriptionCompat
import android.support.v4.media.RatingCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.view.KeyEvent
import java.lang.ref.WeakReference

/**
 * Enforces strict pause on Android:
 * - Removing an earbud pauses playback normally.
 * - Picking up, re-inserting, or tapping a Bluetooth / TWS headset button while paused
 *   NEVER starts playback.
 * - Only explicit Play taps from Pyure itself or the Android system notification /
 *   lockscreen controller (`KEYCODE_BYPASS_PLAY` = `KEYCODE_MUTE` or SystemUI `onPlay()`)
 *   are allowed to resume playback.
 */
object MediaSessionHeadsetFix {
    private var patchedServiceRef: WeakReference<Any>? = null

    fun install(context: Context): Boolean {
        return try {
            val serviceClass = Class.forName("com.ryanheise.audioservice.AudioService")
            val instanceField = serviceClass.getDeclaredField("instance").apply {
                isAccessible = true
            }
            val serviceInstance = instanceField.get(null) ?: return false
            if (patchedServiceRef?.get() === serviceInstance) {
                return true
            }

            val sessionField = serviceClass.getDeclaredField("mediaSession").apply {
                isAccessible = true
            }
            val callbackField = serviceClass.getDeclaredField("mediaSessionCallback").apply {
                isAccessible = true
            }

            val mediaSession = sessionField.get(serviceInstance) as? MediaSessionCompat
                ?: return false
            val originalCallback = callbackField.get(serviceInstance) as? MediaSessionCompat.Callback
                ?: return false

            mediaSession.setCallback(
                HeadsetSafeCallback(
                    delegate = originalCallback,
                    mediaSession = mediaSession,
                    appPackageName = context.packageName,
                ),
            )
            patchedServiceRef = WeakReference(serviceInstance)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private class HeadsetSafeCallback(
        private val delegate: MediaSessionCompat.Callback,
        private val mediaSession: MediaSessionCompat,
        private val appPackageName: String,
    ) : MediaSessionCompat.Callback() {

        private fun isCurrentlyPlaying(): Boolean {
            return mediaSession.controller?.playbackState?.state ==
                PlaybackStateCompat.STATE_PLAYING
        }

        private fun currentCallerPackage(): String? {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return null
            return try {
                mediaSession.currentControllerInfo.packageName
            } catch (_: Throwable) {
                null
            }
        }

        private fun isNotificationOrAppCaller(pkg: String?): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return true
            return pkg != null && (
                pkg == appPackageName ||
                    pkg == "com.android.systemui" ||
                    pkg.endsWith(".systemui")
                )
        }

        override fun onMediaButtonEvent(mediaButtonEvent: Intent?): Boolean {
            if (mediaButtonEvent != null) {
                val event = extractKeyEvent(mediaButtonEvent)
                if (event != null) {
                    val isDown = event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0
                    when (event.keyCode) {
                        // `audio_service` maps Android notification Play/Pause buttons
                        // to KEYCODE_MUTE (KEYCODE_BYPASS_PLAY) and KEYCODE_MEDIA_RECORD
                        // (KEYCODE_BYPASS_PAUSE).
                        KeyEvent.KEYCODE_MUTE -> {
                            if (isDown) {
                                delegate.onPlay()
                            }
                            return true
                        }

                        KeyEvent.KEYCODE_MEDIA_RECORD -> {
                            if (isDown) {
                                delegate.onPause()
                            }
                            return true
                        }

                        KeyEvent.KEYCODE_MEDIA_PAUSE,
                        KeyEvent.KEYCODE_MEDIA_STOP,
                        -> {
                            if (isDown) {
                                when (event.keyCode) {
                                    KeyEvent.KEYCODE_MEDIA_PAUSE -> delegate.onPause()
                                    KeyEvent.KEYCODE_MEDIA_STOP -> delegate.onStop()
                                }
                            }
                            return true
                        }

                        // Hardware / Bluetooth AVRCP / TWS wear-sensor events:
                        // allowed to pause while playing, NEVER allowed to resume from pause.
                        KeyEvent.KEYCODE_MEDIA_PLAY,
                        KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE,
                        KeyEvent.KEYCODE_HEADSETHOOK,
                        -> {
                            if (isDown && isCurrentlyPlaying() &&
                                (event.keyCode == KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE ||
                                    event.keyCode == KeyEvent.KEYCODE_HEADSETHOOK)
                            ) {
                                delegate.onPause()
                            }
                            return true
                        }

                        KeyEvent.KEYCODE_MEDIA_NEXT,
                        KeyEvent.KEYCODE_MEDIA_PREVIOUS,
                        -> {
                            if (!isCurrentlyPlaying()) {
                                return true
                            }
                        }
                    }
                }
            }
            return delegate.onMediaButtonEvent(mediaButtonEvent)
        }

        private fun extractKeyEvent(intent: Intent): KeyEvent? {
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_KEY_EVENT, KeyEvent::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_KEY_EVENT)
            }
        }

        override fun onPrepare() = delegate.onPrepare()
        override fun onPrepareFromMediaId(mediaId: String?, extras: Bundle?) =
            delegate.onPrepareFromMediaId(mediaId, extras)

        override fun onPrepareFromSearch(query: String?, extras: Bundle?) =
            delegate.onPrepareFromSearch(query, extras)

        override fun onPrepareFromUri(uri: Uri?, extras: Bundle?) =
            delegate.onPrepareFromUri(uri, extras)

        override fun onPlay() {
            if (isCurrentlyPlaying()) return
            if (isNotificationOrAppCaller(currentCallerPackage())) {
                delegate.onPlay()
            }
        }

        override fun onPlayFromMediaId(mediaId: String?, extras: Bundle?) =
            delegate.onPlayFromMediaId(mediaId, extras)

        override fun onPlayFromSearch(query: String?, extras: Bundle?) =
            delegate.onPlayFromSearch(query, extras)

        override fun onPlayFromUri(uri: Uri?, extras: Bundle?) =
            delegate.onPlayFromUri(uri, extras)

        override fun onSkipToQueueItem(id: Long) = delegate.onSkipToQueueItem(id)
        override fun onPause() = delegate.onPause()
        override fun onSkipToNext() {
            if (isCurrentlyPlaying()) delegate.onSkipToNext()
        }

        override fun onSkipToPrevious() {
            if (isCurrentlyPlaying()) delegate.onSkipToPrevious()
        }

        override fun onFastForward() = delegate.onFastForward()
        override fun onRewind() = delegate.onRewind()
        override fun onStop() = delegate.onStop()
        override fun onSeekTo(pos: Long) = delegate.onSeekTo(pos)
        override fun onSetRating(rating: RatingCompat?) = delegate.onSetRating(rating)
        override fun onSetRating(rating: RatingCompat?, extras: Bundle?) =
            delegate.onSetRating(rating, extras)

        override fun onSetPlaybackSpeed(speed: Float) = delegate.onSetPlaybackSpeed(speed)
        override fun onSetCaptioningEnabled(enabled: Boolean) =
            delegate.onSetCaptioningEnabled(enabled)

        override fun onSetRepeatMode(repeatMode: Int) = delegate.onSetRepeatMode(repeatMode)
        override fun onSetShuffleMode(shuffleMode: Int) = delegate.onSetShuffleMode(shuffleMode)
        override fun onCustomAction(action: String?, extras: Bundle?) =
            delegate.onCustomAction(action, extras)

        override fun onAddQueueItem(description: MediaDescriptionCompat?) =
            delegate.onAddQueueItem(description)

        override fun onAddQueueItem(description: MediaDescriptionCompat?, index: Int) =
            delegate.onAddQueueItem(description, index)

        override fun onRemoveQueueItem(description: MediaDescriptionCompat?) =
            delegate.onRemoveQueueItem(description)
    }
}
