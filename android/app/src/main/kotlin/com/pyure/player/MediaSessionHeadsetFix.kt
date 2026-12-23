package com.pyure.player

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.support.v4.media.MediaDescriptionCompat
import android.support.v4.media.RatingCompat
import android.support.v4.media.session.MediaSessionCompat
import android.view.KeyEvent
import java.lang.ref.WeakReference

/**
 * Fixes a bug in `audio_service` where explicit Bluetooth AVRCP `KEYCODE_MEDIA_PAUSE`
 * and `KEYCODE_MEDIA_PLAY` events (sent by TWS in-ear wear sensors such as OnePlus Buds Pro 3,
 * AirPods, Galaxy Buds, Sony WF, etc.) are routed into `onClick(MediaButton.media)` (play/pause toggle).
 *
 * Without this wrapper, removing an earbud while already paused sends `KEYCODE_MEDIA_PAUSE`,
 * which `audio_service` turns into a toggle and starts playback unexpectedly.
 */
object MediaSessionHeadsetFix {
    private var patchedServiceRef: WeakReference<Any>? = null

    fun install(): Boolean {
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

            mediaSession.setCallback(HeadsetSafeCallback(originalCallback))
            patchedServiceRef = WeakReference(serviceInstance)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private class HeadsetSafeCallback(
        private val delegate: MediaSessionCompat.Callback,
    ) : MediaSessionCompat.Callback() {

        override fun onMediaButtonEvent(mediaButtonEvent: Intent?): Boolean {
            if (mediaButtonEvent != null) {
                val event = extractKeyEvent(mediaButtonEvent)
                if (event != null) {
                    val isExplicitTransport =
                        event.keyCode == KeyEvent.KEYCODE_MEDIA_PAUSE ||
                        event.keyCode == KeyEvent.KEYCODE_MEDIA_PLAY ||
                        event.keyCode == KeyEvent.KEYCODE_MEDIA_STOP
                    if (isExplicitTransport) {
                        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                            when (event.keyCode) {
                                KeyEvent.KEYCODE_MEDIA_PAUSE -> delegate.onPause()
                                KeyEvent.KEYCODE_MEDIA_PLAY -> delegate.onPlay()
                                KeyEvent.KEYCODE_MEDIA_STOP -> delegate.onStop()
                            }
                        }
                        return true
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

        override fun onPlay() = delegate.onPlay()
        override fun onPlayFromMediaId(mediaId: String?, extras: Bundle?) =
            delegate.onPlayFromMediaId(mediaId, extras)

        override fun onPlayFromSearch(query: String?, extras: Bundle?) =
            delegate.onPlayFromSearch(query, extras)

        override fun onPlayFromUri(uri: Uri?, extras: Bundle?) =
            delegate.onPlayFromUri(uri, extras)

        override fun onSkipToQueueItem(id: Long) = delegate.onSkipToQueueItem(id)
        override fun onPause() = delegate.onPause()
        override fun onSkipToNext() = delegate.onSkipToNext()
        override fun onSkipToPrevious() = delegate.onSkipToPrevious()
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
